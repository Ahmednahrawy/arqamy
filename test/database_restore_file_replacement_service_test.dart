import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/core/services/database_restore_file_replacement_service.dart';
import 'package:arqamy/core/services/database_restore_preflight_service.dart';
import 'package:arqamy/core/services/database_restore_recovery_service.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temporaryDirectory;
  late String activeDatabasePath;
  late DatabaseSessionHost host;
  late File candidate;
  late Directory candidateDirectory;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'arqamy_restore_replacement_test_',
    );
    activeDatabasePath = '${temporaryDirectory.path}/active.sqlite';
    candidateDirectory = Directory(
      '${temporaryDirectory.path}/candidate-backups',
    );

    host = await DatabaseSessionHost.open(databasePath: activeDatabasePath);

    final candidateDatabase = await AppDatabase.open(
      path: '${temporaryDirectory.path}/candidate-source.sqlite',
    );
    try {
      await candidateDatabase.ensureInitialCurrency();
      final candidateBackupService = FullDatabaseBackupService(
        database: candidateDatabase,
        sourceDatabasePath:
            '${temporaryDirectory.path}/candidate-source.sqlite',
      );
      candidate = await candidateBackupService.createBackup(
        destinationDirectory: candidateDirectory,
        now: DateTime(2026, 12, 15, 12),
      );
    } finally {
      await candidateDatabase.close();
    }
  });

  tearDown(() async {
    if (host.state == DatabaseSessionState.ready) {
      await host.close();
    }
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test(
    'creates safety backup, stages candidate, and replaces active file',
    () async {
      await host.session.database.customStatement(
        'CREATE TABLE restore_marker (value TEXT NOT NULL)',
      );
      await host.session.database.customStatement(
        "INSERT INTO restore_marker (value) VALUES ('original')",
      );
      final candidateBytes = await candidate.readAsBytes();
      final activeBackupService = host.session.backupService;

      final result =
          await DatabaseRestoreFileReplacementService(
            sessionHost: host,
          ).prepareAndReplace(
            candidate: candidate,
            safetyBackupDirectory: Directory(
              '${temporaryDirectory.path}/safety-backups',
            ),
            now: DateTime(2026, 12, 15, 13),
          );

      expect(host.state, DatabaseSessionState.recovering);
      expect(() => host.session, throwsStateError);
      expect(result.activeDatabasePath, activeDatabasePath);
      expect(
        p.canonicalize(result.candidatePath),
        p.canonicalize(candidate.path),
      );
      expect(await File(activeDatabasePath).readAsBytes(), candidateBytes);
      final rollbackDatabase = await AppDatabase.open(
        path: result.rollbackDatabasePath,
      );
      try {
        final marker = await rollbackDatabase
            .customSelect('SELECT value FROM restore_marker')
            .getSingle();
        expect(marker.read<String>('value'), 'original');
      } finally {
        await rollbackDatabase.close();
      }
      expect(await File(result.safetyBackupPath).exists(), isTrue);
      expect(
        (await activeBackupService.verifyBackup(
          File(result.safetyBackupPath),
        )).isValid,
        isTrue,
      );
      expect(await File(result.stagedManifestPath).exists(), isTrue);
      expect(await candidate.exists(), isTrue);
      expect(result.preservedSidecarPaths, isEmpty);
    },
  );

  test('rejects an invalid candidate without entering recovery', () async {
    final missing = File('${temporaryDirectory.path}/missing.sqlite');

    await expectLater(
      DatabaseRestoreFileReplacementService(
        sessionHost: host,
      ).prepareAndReplace(candidate: missing),
      throwsA(isA<DatabaseRestorePreparationException>()),
    );

    expect(host.state, DatabaseSessionState.ready);
    expect(await File(activeDatabasePath).exists(), isTrue);
    expect(host.session.database, isNotNull);
  });

  test(
    'restores the original file if installing the staged candidate fails',
    () async {
      await host.session.database.customStatement(
        'CREATE TABLE restore_marker (value TEXT NOT NULL)',
      );
      await host.session.database.customStatement(
        "INSERT INTO restore_marker (value) VALUES ('original')",
      );
      final backupService = host.session.backupService;

      final preparation =
          await DatabaseRestoreFileReplacementService(
            sessionHost: host,
            fileOperations: _FailCandidateInstallOperations(activeDatabasePath),
          ).prepareAndReplace(
            candidate: candidate,
            safetyBackupDirectory: Directory(
              '${temporaryDirectory.path}/safety-backups',
            ),
            now: DateTime(2026, 12, 15, 14),
          );

      expect(preparation.candidateInstalled, isFalse);
      expect(preparation.replacementFailureReason, isNotNull);
      expect(host.state, DatabaseSessionState.recovering);
      final result = await DatabaseRestoreRecoveryService(
        sessionHost: host,
        backupService: backupService,
      ).completeRestore(preparation);

      expect(result.outcome, DatabaseRestoreOutcome.rolledBack);
      expect(host.state, DatabaseSessionState.ready);
      final marker = await host.session.database
          .customSelect('SELECT value FROM restore_marker')
          .getSingle();
      expect(marker.read<String>('value'), 'original');

      final safetyBackups = await Directory(
        '${temporaryDirectory.path}/safety-backups',
      ).list().where((entry) => entry is File).toList();
      expect(safetyBackups, hasLength(2));
      expect(await candidate.exists(), isTrue);
      // The backup service remains usable for file/manifest verification even
      // though its database connection has been closed.
      expect(
        (await backupService.verifyBackup(
          safetyBackups.whereType<File>().firstWhere(
            (file) => file.path.endsWith('.sqlite'),
          ),
        )).isValid,
        isTrue,
      );
    },
  );
}

class _FailCandidateInstallOperations extends IoDatabaseRestoreFileOperations {
  _FailCandidateInstallOperations(this.activeDatabasePath);

  final String activeDatabasePath;

  @override
  Future<void> renameFile(String sourcePath, String destinationPath) async {
    if (destinationPath == activeDatabasePath &&
        sourcePath.contains('.arqamy-restore-')) {
      throw const FileSystemException(
        'Simulated candidate installation failure',
      );
    }
    await super.renameFile(sourcePath, destinationPath);
  }
}
