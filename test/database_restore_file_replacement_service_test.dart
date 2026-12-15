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

  test(
    'preserves all SQLite sidecars with the rollback database',
    () async {
      final sidecarBytes = <String, List<int>>{
        '-journal': [1, 2, 3],
        '-wal': [4, 5, 6],
        '-shm': [7, 8, 9],
      };
      final preparation =
          await DatabaseRestoreFileReplacementService(
            sessionHost: host,
            fileOperations: _InjectSidecarsOperations(
              host: host,
              activeDatabasePath: activeDatabasePath,
              sidecarBytes: sidecarBytes,
            ),
          ).prepareAndReplace(
            candidate: candidate,
            safetyBackupDirectory: Directory(
              '${temporaryDirectory.path}/safety-backups',
            ),
            now: DateTime(2026, 12, 15, 17),
          );

      expect(preparation.candidateInstalled, isTrue);
      expect(preparation.preservedSidecarPaths, hasLength(3));
      for (final entry in sidecarBytes.entries) {
        final preservedPath = '${preparation.rollbackDatabasePath}${entry.key}';
        expect(preparation.preservedSidecarPaths, contains(preservedPath));
        expect(await File(preservedPath).readAsBytes(), entry.value);
        expect(await File('$activeDatabasePath${entry.key}').exists(), isFalse);
      }
    },
  );

  test(
    'retains every original sidecar when sidecar movement fails partway',
    () async {
      final sidecarBytes = <String, List<int>>{
        '-journal': [11, 12],
        '-wal': [13, 14],
        '-shm': [15, 16],
      };

      final preparation =
          await DatabaseRestoreFileReplacementService(
            sessionHost: host,
            fileOperations: _FailSidecarMoveOperations(
              host: host,
              activeDatabasePath: activeDatabasePath,
              sidecarBytes: sidecarBytes,
            ),
          ).prepareAndReplace(
            candidate: candidate,
            safetyBackupDirectory: Directory(
              '${temporaryDirectory.path}/safety-backups',
            ),
            now: DateTime(2026, 12, 15, 18),
          );

      expect(preparation.candidateInstalled, isFalse);
      expect(preparation.replacementFailureReason, contains('sidecar move'));
      for (final entry in sidecarBytes.entries) {
        final activeSidecar = File('$activeDatabasePath${entry.key}');
        expect(await activeSidecar.exists(), isTrue);
        expect(await activeSidecar.readAsBytes(), entry.value);
      }
      expect(await File(activeDatabasePath).exists(), isTrue);
      expect(host.state, DatabaseSessionState.recovering);
    },
  );

}

class _InjectSidecarsOperations extends IoDatabaseRestoreFileOperations {
  _InjectSidecarsOperations({
    required this.host,
    required this.activeDatabasePath,
    required this.sidecarBytes,
  });

  final DatabaseSessionHost host;
  final String activeDatabasePath;
  final Map<String, List<int>> sidecarBytes;
  bool _injected = false;

  @override
  Future<bool> exists(String path) async {
    if (!_injected &&
        host.state == DatabaseSessionState.recovering &&
        path == '$activeDatabasePath-journal') {
      _injected = true;
      for (final entry in sidecarBytes.entries) {
        await File('$activeDatabasePath${entry.key}').writeAsBytes(
          entry.value,
          flush: true,
        );
      }
    }
    return super.exists(path);
  }
}

class _FailSidecarMoveOperations extends _InjectSidecarsOperations {
  _FailSidecarMoveOperations({
    required super.host,
    required super.activeDatabasePath,
    required super.sidecarBytes,
  });

  @override
  Future<void> renameFile(String sourcePath, String destinationPath) async {
    if (sourcePath == '$activeDatabasePath-wal' &&
        destinationPath.contains('.rollback-')) {
      throw const FileSystemException('Simulated sidecar move failure');
    }
    await super.renameFile(sourcePath, destinationPath);
  }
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
