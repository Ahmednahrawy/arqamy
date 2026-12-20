import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/core/services/database_restore_file_replacement_service.dart';
import 'package:arqamy/core/services/database_restore_journal_service.dart';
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

  Future<Directory> findTransactionDirectory() async {
    final directories = await temporaryDirectory
        .list(followLinks: false)
        .where(
          (entity) =>
              entity is Directory &&
              p.basename(entity.path).startsWith('.arqamy-restore-'),
        )
        .cast<Directory>()
        .toList();
    return directories.single;
  }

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
      expect(p.dirname(result.safetyBackupPath), result.stagingDirectoryPath);
      expect(
        p.isWithin(result.stagingDirectoryPath, result.rollbackDatabasePath),
        isTrue,
      );
      expect(
        (await activeBackupService.verifyBackup(
          File(result.safetyBackupPath),
        )).isValid,
        isTrue,
      );
      expect(await File(result.stagedManifestPath).exists(), isTrue);
      expect(await candidate.exists(), isTrue);
      expect(result.preservedSidecarPaths, isEmpty);

      final journal = await _loadPersistedJournal(result);
      expect(journal.phase, DatabaseRestoreJournalPhase.candidateInstalled);
      expect(journal.safetyBackupPath, result.safetyBackupPath);
      final history = await _readJournalHistory(result);
      expect(history.first['revision'], 1);
      expect(history.first['phase'], DatabaseRestoreJournalPhase.prepared.name);
      for (final operation in [
        DatabaseRestoreJournalOperation.createSafetyBackup,
        DatabaseRestoreJournalOperation.stageCandidateFile,
        DatabaseRestoreJournalOperation.stageManifestFile,
        DatabaseRestoreJournalOperation.preserveOriginalDatabase,
        DatabaseRestoreJournalOperation.installCandidate,
      ]) {
        _expectOperationIntentAndCompletion(history, operation);
      }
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
      expect(
        preparation.journal.phase,
        DatabaseRestoreJournalPhase.originalRestored,
      );
      _expectOperationIntentAndCompletion(
        await _readJournalHistory(preparation),
        DatabaseRestoreJournalOperation.restoreOriginalDatabase,
      );
      expect(host.state, DatabaseSessionState.recovering);
      final result = await DatabaseRestoreRecoveryService(
        sessionHost: host,
        backupService: backupService,
      ).completeRestore(preparation);

      expect(result.outcome, DatabaseRestoreOutcome.rolledBack);
      expect(
        (await _loadPersistedJournal(preparation)).phase,
        DatabaseRestoreJournalPhase.completed,
      );
      expect(host.state, DatabaseSessionState.ready);
      final marker = await host.session.database
          .customSelect('SELECT value FROM restore_marker')
          .getSingle();
      expect(marker.read<String>('value'), 'original');

      final safetyBackups = await Directory(preparation.stagingDirectoryPath)
          .list()
          .where((entry) {
            return entry is File &&
                p.basename(entry.path).startsWith('safety-backup-');
          })
          .toList();
      expect(safetyBackups, hasLength(2));
      expect(
        await Directory('${temporaryDirectory.path}/safety-backups').exists(),
        isFalse,
      );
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

  test('preserves all SQLite sidecars with the rollback database', () async {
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
    expect(
      (await _loadPersistedJournal(preparation)).originalSidecars,
      hasLength(3),
    );
    final history = await _readJournalHistory(preparation);
    for (final entry in sidecarBytes.entries) {
      final preservedPath = '${preparation.rollbackDatabasePath}${entry.key}';
      expect(preparation.preservedSidecarPaths, contains(preservedPath));
      expect(await File(preservedPath).readAsBytes(), entry.value);
      expect(await File('$activeDatabasePath${entry.key}').exists(), isFalse);
      _expectOperationIntentAndCompletion(history, switch (entry.key) {
        '-journal' => DatabaseRestoreJournalOperation.preserveJournalSidecar,
        '-wal' => DatabaseRestoreJournalOperation.preserveWalSidecar,
        '-shm' => DatabaseRestoreJournalOperation.preserveShmSidecar,
        _ => throw StateError('Unexpected sidecar suffix'),
      });
    }
  });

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
      expect(preparation.journal.phase, DatabaseRestoreJournalPhase.aborted);
      _expectOperationIntentAndCompletion(
        await _readJournalHistory(preparation),
        DatabaseRestoreJournalOperation.undoOriginalSidecarPreservation,
      );
    },
  );

  test(
    'keeps rollback phase while recorded sidecars remain unrestored',
    () async {
      final backupService = host.session.backupService;
      final operations = _FailCandidateAndShmRestoreOperations(
        host: host,
        activeDatabasePath: activeDatabasePath,
        sidecarBytes: const {'-journal': [], '-wal': [], '-shm': []},
      );
      final preparation =
          await DatabaseRestoreFileReplacementService(
            sessionHost: host,
            fileOperations: operations,
          ).prepareAndReplace(
            candidate: candidate,
            now: DateTime(2026, 12, 15, 19),
          );

      expect(preparation.candidateInstalled, isFalse);
      expect(
        preparation.journal.phase,
        DatabaseRestoreJournalPhase.rollingBack,
      );
      expect(
        preparation.journal.pendingOperation?.operation,
        DatabaseRestoreJournalOperation.restoreShmSidecar,
      );
      final pendingJournal = await _loadPersistedJournal(preparation);
      expect(pendingJournal.phase, DatabaseRestoreJournalPhase.rollingBack);
      expect(
        pendingJournal.pendingOperation?.operation,
        DatabaseRestoreJournalOperation.restoreShmSidecar,
      );

      final result = await DatabaseRestoreRecoveryService(
        sessionHost: host,
        backupService: backupService,
        fileOperations: operations,
      ).completeRestore(preparation);

      expect(result.outcome, DatabaseRestoreOutcome.rolledBack);
      final completedJournal = await _loadPersistedJournal(preparation);
      expect(completedJournal.phase, DatabaseRestoreJournalPhase.completed);
      final history = await _readJournalHistory(preparation);
      for (final operation in [
        DatabaseRestoreJournalOperation.restoreOriginalDatabase,
        DatabaseRestoreJournalOperation.restoreJournalSidecar,
        DatabaseRestoreJournalOperation.restoreWalSidecar,
        DatabaseRestoreJournalOperation.restoreShmSidecar,
      ]) {
        _expectOperationIntentAndCompletion(history, operation);
      }
    },
  );

  test('journal write failure prevents candidate staging', () async {
    await expectLater(
      DatabaseRestoreFileReplacementService(
        sessionHost: host,
        journalFileOperations: _FailStageCandidateJournalWrite(),
      ).prepareAndReplace(candidate: candidate),
      throwsA(isA<DatabaseRestorePreparationException>()),
    );

    final transactionDirectory = await findTransactionDirectory();
    final journal = await _loadLatestFromDirectory(transactionDirectory);
    expect(journal.pendingOperation, isNull);
    expect(File(journal.stagedCandidatePath).existsSync(), isFalse);
    expect(host.state, DatabaseSessionState.ready);
  });

  test('filesystem failure retains the staged candidate intent', () async {
    await expectLater(
      DatabaseRestoreFileReplacementService(
        sessionHost: host,
        fileOperations: _FailCandidateCopyOperations(candidate.path),
      ).prepareAndReplace(candidate: candidate),
      throwsA(isA<DatabaseRestorePreparationException>()),
    );

    final transactionDirectory = await findTransactionDirectory();
    final journal = await _loadLatestFromDirectory(transactionDirectory);
    expect(
      journal.pendingOperation?.operation,
      DatabaseRestoreJournalOperation.stageCandidateFile,
    );
    expect(
      File(journal.pendingOperation!.destinationPath).existsSync(),
      isFalse,
    );
    expect(host.state, DatabaseSessionState.ready);
  });

  test(
    'journal write failure after staging leaves the intent recoverable',
    () async {
      final journalOperations = _FailJournalCompletionWrite(
        DatabaseRestoreJournalOperation.stageCandidateFile,
      );
      await expectLater(
        DatabaseRestoreFileReplacementService(
          sessionHost: host,
          journalFileOperations: journalOperations,
        ).prepareAndReplace(candidate: candidate),
        throwsA(isA<DatabaseRestorePreparationException>()),
      );

      expect(journalOperations.failed, isTrue);
      final transactionDirectory = await findTransactionDirectory();
      final journal = await _loadLatestFromDirectory(transactionDirectory);
      expect(
        journal.pendingOperation?.operation,
        DatabaseRestoreJournalOperation.stageCandidateFile,
      );
      expect(
        await File(journal.pendingOperation!.destinationPath).exists(),
        isTrue,
      );
      expect(host.state, DatabaseSessionState.ready);
    },
  );

  test(
    'defers rollback to recovery when candidate install completion write fails',
    () async {
      final journalOperations = _FailJournalCompletionWrite(
        DatabaseRestoreJournalOperation.installCandidate,
      );
      final preparation =
          await DatabaseRestoreFileReplacementService(
            sessionHost: host,
            journalFileOperations: journalOperations,
          ).prepareAndReplace(
            candidate: candidate,
            now: DateTime(2026, 12, 15, 20),
          );

      expect(journalOperations.failed, isTrue);
      expect(preparation.candidateInstalled, isFalse);
      expect(
        preparation.journal.phase,
        DatabaseRestoreJournalPhase.candidateInstalled,
      );
      expect(
        preparation.replacementFailureReason,
        contains('quarantine before rollback'),
      );
      expect(await File(activeDatabasePath).exists(), isTrue);
      expect(await File(preparation.rollbackDatabasePath).exists(), isTrue);
      expect(host.state, DatabaseSessionState.recovering);
    },
  );

  test(
    'refuses to overwrite a mismatched active sidecar during rollback',
    () async {
      final sidecarBytes = <String, List<int>>{'-journal': [1, 2, 3]};
      final operations = _FailInstallAndCreateConflictingSidecarOperations(
        host: host,
        activeDatabasePath: activeDatabasePath,
        sidecarBytes: sidecarBytes,
      );
      final preparation =
          await DatabaseRestoreFileReplacementService(
            sessionHost: host,
            fileOperations: operations,
          ).prepareAndReplace(
            candidate: candidate,
            now: DateTime(2026, 12, 15, 21),
          );

      expect(preparation.candidateInstalled, isFalse);
      expect(
        await File('$activeDatabasePath-journal').readAsBytes(),
        [99, 98, 97],
      );
      expect(
        await File('${preparation.rollbackDatabasePath}-journal').readAsBytes(),
        [1, 2, 3],
      );
      expect(
        preparation.replacementFailureReason,
        contains('Rollback also failed'),
      );
    },
  );
}

Future<DatabaseRestoreJournal> _loadPersistedJournal(
  DatabaseRestorePreparationResult preparation,
) async {
  final service = DatabaseRestoreJournalService(
    transactionDirectory: Directory(preparation.stagingDirectoryPath),
  );
  final journal = await service.loadLatestPublishedJournal(
    transactionId: preparation.journal.transactionId,
    expectedActiveDatabasePath: preparation.activeDatabasePath,
    expectedTransactionDirectory: preparation.stagingDirectoryPath,
  );
  return journal!;
}

Future<List<Map<String, dynamic>>> _readJournalHistory(
  DatabaseRestorePreparationResult preparation,
) async {
  final service = DatabaseRestoreJournalService(
    transactionDirectory: Directory(preparation.stagingDirectoryPath),
  );
  final discovery = await service.listPublishedRevisions(
    transactionId: preparation.journal.transactionId,
  );
  final history = <Map<String, dynamic>>[];
  for (final revision in discovery.publishedRevisions) {
    history.add(
      jsonDecode(await revision.file.readAsString()) as Map<String, dynamic>,
    );
  }
  return history;
}

Future<DatabaseRestoreJournal> _loadLatestFromDirectory(
  Directory transactionDirectory,
) async {
  final service = DatabaseRestoreJournalService(
    transactionDirectory: transactionDirectory,
  );
  final files = await transactionDirectory
      .list(followLinks: false)
      .where(
        (entity) =>
            entity is File &&
            p.basename(entity.path).startsWith('database-restore-journal-') &&
            p.basename(entity.path).endsWith('.json'),
      )
      .cast<File>()
      .toList();
  final first =
      jsonDecode(await files.first.readAsString()) as Map<String, dynamic>;
  final journal = await service.loadLatestPublishedJournal(
    transactionId: first['transactionId'] as String,
    expectedActiveDatabasePath: first['activeDatabasePath'] as String,
    expectedTransactionDirectory: transactionDirectory.path,
  );
  return journal!;
}

void _expectOperationIntentAndCompletion(
  List<Map<String, dynamic>> history,
  DatabaseRestoreJournalOperation operation,
) {
  final intentIndex = history.lastIndexWhere((revision) {
    final pending = revision['pendingOperation'];
    return pending is Map<String, dynamic> &&
        pending['operation'] == operation.name;
  });
  expect(intentIndex, greaterThanOrEqualTo(0), reason: operation.name);
  expect(intentIndex + 1, lessThan(history.length), reason: operation.name);
  final intent = history[intentIndex];
  final completion = history[intentIndex + 1];
  expect(completion['revision'], (intent['revision'] as int) + 1);
  expect(completion['pendingOperation'], isNull);
}

class _FailStageCandidateJournalWrite
    extends IoDatabaseRestoreJournalFileOperations {
  @override
  Future<void> writeAndFlush(String path, String contents) async {
    final decoded = jsonDecode(contents) as Map<String, dynamic>;
    final pending = decoded['pendingOperation'];
    if (pending is Map<String, dynamic> &&
        pending['operation'] ==
            DatabaseRestoreJournalOperation.stageCandidateFile.name) {
      throw const FileSystemException('Simulated journal write failure');
    }
    await super.writeAndFlush(path, contents);
  }
}

class _FailJournalCompletionWrite
    extends IoDatabaseRestoreJournalFileOperations {
  _FailJournalCompletionWrite(this.operation);

  final DatabaseRestoreJournalOperation operation;
  bool failed = false;

  @override
  Future<void> writeAndFlush(String path, String contents) async {
    final decoded = jsonDecode(contents) as Map<String, dynamic>;
    final pending = decoded['pendingOperation'];
    final completed = decoded['completedOperations'] as List<dynamic>?;
    final isCompletion =
        pending == null &&
        completed != null &&
        completed.isNotEmpty &&
        completed.last['operation'] == operation.name;
    if (!failed && isCompletion) {
      failed = true;
      throw FileSystemException('Simulated journal completion failure', path);
    }
    await super.writeAndFlush(path, contents);
  }
}

class _FailCandidateCopyOperations extends IoDatabaseRestoreFileOperations {
  _FailCandidateCopyOperations(this.sourcePath);

  final String sourcePath;

  @override
  Future<void> copyFile(String sourcePath, String destinationPath) async {
    if (p.basename(destinationPath) == p.basename(this.sourcePath) &&
        p.basename(p.dirname(destinationPath)).startsWith('.arqamy-restore-')) {
      throw const FileSystemException('Simulated candidate copy failure');
    }
    await super.copyFile(sourcePath, destinationPath);
  }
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
        await File(
          '$activeDatabasePath${entry.key}',
        ).writeAsBytes(entry.value, flush: true);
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
        sourcePath.contains('.arqamy-restore-') &&
        !sourcePath.contains('.rollback-')) {
      throw const FileSystemException(
        'Simulated candidate installation failure',
      );
    }
    await super.renameFile(sourcePath, destinationPath);
  }
}

class _FailCandidateAndShmRestoreOperations extends _InjectSidecarsOperations {
  _FailCandidateAndShmRestoreOperations({
    required super.host,
    required super.activeDatabasePath,
    required super.sidecarBytes,
  });

  bool _candidateInstallFailed = false;
  bool _shmRestoreFailed = false;

  @override
  Future<void> renameFile(String sourcePath, String destinationPath) async {
    if (!_candidateInstallFailed &&
        destinationPath == activeDatabasePath &&
        sourcePath.contains('.arqamy-restore-') &&
        !sourcePath.contains('.rollback-')) {
      _candidateInstallFailed = true;
      throw const FileSystemException('Simulated candidate install failure');
    }
    if (!_shmRestoreFailed &&
        sourcePath.endsWith('-shm') &&
        sourcePath.contains('.rollback-') &&
        destinationPath == '$activeDatabasePath-shm') {
      _shmRestoreFailed = true;
      throw const FileSystemException('Simulated shm restoration failure');
    }
    await super.renameFile(sourcePath, destinationPath);
  }
}

class _FailInstallAndCreateConflictingSidecarOperations
    extends _InjectSidecarsOperations {
  _FailInstallAndCreateConflictingSidecarOperations({
    required super.host,
    required super.activeDatabasePath,
    required super.sidecarBytes,
  });

  bool _installFailed = false;

  @override
  Future<void> renameFile(String sourcePath, String destinationPath) async {
    if (!_installFailed &&
        destinationPath == activeDatabasePath &&
        sourcePath.contains('.arqamy-restore-') &&
        !sourcePath.contains('.rollback-')) {
      _installFailed = true;
      await File(
        '$activeDatabasePath-journal',
      ).writeAsBytes([99, 98, 97], flush: true);
      throw const FileSystemException('Simulated candidate install failure');
    }
    await super.renameFile(sourcePath, destinationPath);
  }
}
