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

void main() {
  late Directory temporaryDirectory;
  late String activeDatabasePath;
  late DatabaseSessionHost host;
  late File candidate;
  late Directory candidateDirectory;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'arqamy_restore_recovery_test_',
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
      await candidateDatabase.customStatement(
        'CREATE TABLE candidate_marker (value TEXT NOT NULL)',
      );
      await candidateDatabase.customStatement(
        "INSERT INTO candidate_marker (value) VALUES ('candidate')",
      );
      final candidateBackupService = FullDatabaseBackupService(
        database: candidateDatabase,
        sourceDatabasePath:
            '${temporaryDirectory.path}/candidate-source.sqlite',
      );
      candidate = await candidateBackupService.createBackup(
        destinationDirectory: candidateDirectory,
        now: DateTime(2026, 12, 15, 15),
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

  Future<void> addOriginalMarker() async {
    await host.session.database.customStatement(
      'CREATE TABLE restore_marker (value TEXT NOT NULL)',
    );
    await host.session.database.customStatement(
      "INSERT INTO restore_marker (value) VALUES ('original')",
    );
  }

  Future<DatabaseRestorePreparationResult> prepareRestore() {
    return DatabaseRestoreFileReplacementService(
      sessionHost: host,
    ).prepareAndReplace(
      candidate: candidate,
      safetyBackupDirectory: Directory(
        '${temporaryDirectory.path}/safety-backups',
      ),
      now: DateTime(2026, 12, 15, 16),
    );
  }

  Future<String> readOriginalMarker() async {
    final row = await host.session.database
        .customSelect('SELECT value FROM restore_marker')
        .getSingle();
    return row.read<String>('value');
  }

  test(
    'publishes the candidate only after validation and initialization',
    () async {
      final previousGeneration = host.generation;
      final backupService = host.session.backupService;
      final preparation = await prepareRestore();

      expect(host.state, DatabaseSessionState.recovering);
      expect(() => host.session, throwsStateError);
      await expectLater(host.coordinator.run(() async {}), throwsStateError);

      final result = await DatabaseRestoreRecoveryService(
        sessionHost: host,
        backupService: backupService,
      ).completeRestore(preparation);

      expect(result.outcome, DatabaseRestoreOutcome.restored);
      final journal = await _loadPersistedJournal(preparation);
      expect(journal.phase, DatabaseRestoreJournalPhase.completed);
      final history = await _readJournalHistory(preparation);
      expect(
        history.any(
          (revision) =>
              revision['phase'] ==
              DatabaseRestoreJournalPhase.candidateValidated.name,
        ),
        isTrue,
      );
      expect(
        history.any(
          (revision) =>
              revision['phase'] ==
              DatabaseRestoreJournalPhase.sessionPublished.name,
        ),
        isTrue,
      );
      _expectOperationIntentAndCompletion(
        history,
        DatabaseRestoreJournalOperation.publishRecoverySession,
      );
      expect(host.state, DatabaseSessionState.ready);
      expect(host.generation, previousGeneration + 1);
      expect(host.session.database, isNotNull);
      final candidateMarker = await host.session.database
          .customSelect('SELECT value FROM candidate_marker')
          .getSingle();
      expect(candidateMarker.read<String>('value'), 'candidate');
      await host.session.invoiceProvider.loadInvoices();
    },
  );

  test('recovers the original database when candidate opening fails', () async {
    await host.close();
    var attempts = 0;
    Future<AppDatabase> opener(String path) async {
      attempts++;
      if (attempts == 2) {
        throw StateError('Candidate database cannot be opened');
      }
      return AppDatabase.open(path: path);
    }

    host = await DatabaseSessionHost.open(
      databasePath: activeDatabasePath,
      databaseOpener: opener,
    );
    await addOriginalMarker();

    final backupService = host.session.backupService;
    final preparation = await prepareRestore();
    final result = await DatabaseRestoreRecoveryService(
      sessionHost: host,
      backupService: backupService,
    ).completeRestore(preparation);

    expect(result.outcome, DatabaseRestoreOutcome.rolledBack);
    expect(
      result.failureReason,
      contains('Candidate database cannot be opened'),
    );
    expect(host.state, DatabaseSessionState.ready);
    final journal = await _loadPersistedJournal(preparation);
    expect(journal.phase, DatabaseRestoreJournalPhase.completed);
    _expectOperationIntentAndCompletion(
      await _readJournalHistory(preparation),
      DatabaseRestoreJournalOperation.restoreOriginalDatabase,
    );
    expect(host.generation, 1);
    expect(await readOriginalMarker(), 'original');
    expect(await File(preparation.rollbackDatabasePath).exists(), isTrue);
  });

  test(
    'recovers the original database when candidate initialization fails',
    () async {
      await host.close();
      var initializationAttempts = 0;
      Future<void> initializer(AppDatabase database) async {
        initializationAttempts++;
        await database.ensureInitialCurrency();
        if (initializationAttempts == 2) {
          throw StateError('Candidate session initialization failed');
        }
      }

      host = await DatabaseSessionHost.open(
        databasePath: activeDatabasePath,
        sessionInitializer: initializer,
      );
      await addOriginalMarker();

      final backupService = host.session.backupService;
      final preparation = await prepareRestore();
      final result = await DatabaseRestoreRecoveryService(
        sessionHost: host,
        backupService: backupService,
      ).completeRestore(preparation);

      expect(result.outcome, DatabaseRestoreOutcome.rolledBack);
      expect(
        result.failureReason,
        contains('Candidate session initialization failed'),
      );
      expect(host.state, DatabaseSessionState.ready);
      expect(await readOriginalMarker(), 'original');
    },
  );

  test(
    'uses the safety backup when original database cannot be opened',
    () async {
      await host.close();
      var attempts = 0;
      Future<AppDatabase> opener(String path) async {
        attempts++;
        if (attempts == 2 || attempts == 3) {
          throw StateError('Simulated open failure $attempts');
        }
        return AppDatabase.open(path: path);
      }

      host = await DatabaseSessionHost.open(
        databasePath: activeDatabasePath,
        databaseOpener: opener,
      );
      await addOriginalMarker();

      final backupService = host.session.backupService;
      final preparation = await prepareRestore();
      final result = await DatabaseRestoreRecoveryService(
        sessionHost: host,
        backupService: backupService,
      ).completeRestore(preparation);

      expect(result.outcome, DatabaseRestoreOutcome.recoveredFromSafetyBackup);
      expect(result.failureReason, contains('Simulated open failure 2'));
      expect(
        result.rollbackFailureReason,
        contains('Simulated open failure 3'),
      );
      expect(host.state, DatabaseSessionState.ready);
      _expectOperationIntentAndCompletion(
        await _readJournalHistory(preparation),
        DatabaseRestoreJournalOperation.restoreSafetyBackup,
      );
      expect(
        (await _loadPersistedJournal(preparation)).phase,
        DatabaseRestoreJournalPhase.completed,
      );
      expect(host.generation, 1);
      expect(await readOriginalMarker(), 'original');
      expect(await File(preparation.rollbackDatabasePath).exists(), isTrue);
      expect(await File(preparation.safetyBackupPath).exists(), isTrue);
    },
  );

  test(
    'keeps host failed and preserves artifacts when all opens fail',
    () async {
      await host.close();
      var attempts = 0;
      Future<AppDatabase> opener(String path) async {
        attempts++;
        if (attempts >= 2) {
          throw StateError('Simulated permanent open failure $attempts');
        }
        return AppDatabase.open(path: path);
      }

      host = await DatabaseSessionHost.open(
        databasePath: activeDatabasePath,
        databaseOpener: opener,
      );
      await addOriginalMarker();

      final backupService = host.session.backupService;
      final preparation = await prepareRestore();
      final result = await DatabaseRestoreRecoveryService(
        sessionHost: host,
        backupService: backupService,
      ).completeRestore(preparation);

      expect(result.outcome, DatabaseRestoreOutcome.recoveryFailed);
      expect(result.failureReason, contains('permanent open failure'));
      expect(result.rollbackFailureReason, contains('permanent open failure'));
      expect(
        result.safetyBackupFailureReason,
        contains('permanent open failure'),
      );
      expect(host.state, DatabaseSessionState.failed);
      expect(
        (await _loadPersistedJournal(preparation)).phase,
        isNot(DatabaseRestoreJournalPhase.completed),
      );
      expect(() => host.session, throwsStateError);
      expect(await File(preparation.candidatePath).exists(), isTrue);
      expect(await File(preparation.rollbackDatabasePath).exists(), isTrue);
      expect(await File(preparation.safetyBackupPath).exists(), isTrue);
      expect(
        await Directory(preparation.stagingDirectoryPath).exists(),
        isTrue,
      );
    },
  );

  test(
    'recovers from the safety backup when the preserved rollback copy is invalid',
    () async {
      await addOriginalMarker();
      final backupService = host.session.backupService;
      final preparation = await prepareRestore();

      // Simulate a failed installed candidate and a corrupted retained rollback
      // artifact. The verified safety backup must remain usable.
      await File(
        preparation.activeDatabasePath,
      ).writeAsString('not a SQLite database', flush: true);
      await File(
        preparation.rollbackDatabasePath,
      ).writeAsString('not a SQLite database', flush: true);

      final result = await DatabaseRestoreRecoveryService(
        sessionHost: host,
        backupService: backupService,
      ).completeRestore(preparation);

      expect(result.outcome, DatabaseRestoreOutcome.recoveredFromSafetyBackup);
      expect(host.state, DatabaseSessionState.ready);
      expect(await readOriginalMarker(), 'original');
      expect(await File(preparation.rollbackDatabasePath).exists(), isTrue);
      expect(await File(preparation.safetyBackupPath).exists(), isTrue);
      expect(await candidate.exists(), isTrue);
    },
  );

  test(
    'keeps recovery blocked when both rollback and safety backup are invalid',
    () async {
      await addOriginalMarker();
      final backupService = host.session.backupService;
      final preparation = await prepareRestore();

      await File(
        preparation.activeDatabasePath,
      ).writeAsString('corrupt installed candidate', flush: true);
      await File(
        preparation.rollbackDatabasePath,
      ).writeAsString('corrupt rollback database', flush: true);
      await File(
        preparation.safetyBackupPath,
      ).writeAsString('corrupt safety database', flush: true);

      final result = await DatabaseRestoreRecoveryService(
        sessionHost: host,
        backupService: backupService,
      ).completeRestore(preparation);

      expect(result.outcome, DatabaseRestoreOutcome.recoveryFailed);
      expect(result.rollbackFailureReason, isNotNull);
      expect(result.safetyBackupFailureReason, isNotNull);
      expect(host.state, DatabaseSessionState.failed);
      expect(() => host.session, throwsStateError);
      expect(await File(preparation.candidatePath).exists(), isTrue);
      expect(await File(preparation.rollbackDatabasePath).exists(), isTrue);
      expect(await File(preparation.safetyBackupPath).exists(), isTrue);
      expect(
        await Directory(preparation.stagingDirectoryPath).exists(),
        isTrue,
      );
    },
  );

  test(
    'quarantines failed candidate sidecars before restoring the original',
    () async {
      await addOriginalMarker();
      final backupService = host.session.backupService;
      final preparation = await prepareRestore();
      final candidateSidecars = <String, List<int>>{
        '-journal': [21, 22],
        '-wal': [23, 24],
        '-shm': [25, 26],
      };

      // Simulate stale sidecars left beside a failed installed candidate.
      for (final entry in candidateSidecars.entries) {
        await File(
          '${preparation.activeDatabasePath}${entry.key}',
        ).writeAsBytes(entry.value, flush: true);
      }
      await File(
        preparation.activeDatabasePath,
      ).writeAsString('corrupt candidate database', flush: true);

      final result = await DatabaseRestoreRecoveryService(
        sessionHost: host,
        backupService: backupService,
      ).completeRestore(preparation);

      expect(result.outcome, DatabaseRestoreOutcome.rolledBack);
      expect(host.state, DatabaseSessionState.ready);
      expect(await readOriginalMarker(), 'original');

      final quarantinedBase = File(
        '${preparation.stagingDirectoryPath}/failed-candidate.sqlite',
      );
      expect(await quarantinedBase.exists(), isTrue);
      final journalHistory = await _readJournalHistory(preparation);
      for (final entry in candidateSidecars.entries) {
        final quarantinedSidecar = File('${quarantinedBase.path}${entry.key}');
        expect(await quarantinedSidecar.exists(), isTrue);
        expect(await quarantinedSidecar.readAsBytes(), entry.value);
        expect(
          await File('${preparation.activeDatabasePath}${entry.key}').exists(),
          isFalse,
        );
        final snapshotOperation = switch (entry.key) {
          '-journal' =>
            DatabaseRestoreJournalOperation.snapshotCandidateJournalSidecar,
          '-wal' => DatabaseRestoreJournalOperation.snapshotCandidateWalSidecar,
          '-shm' => DatabaseRestoreJournalOperation.snapshotCandidateShmSidecar,
          _ => throw StateError('Unexpected sidecar suffix'),
        };
        final restoreOperation = switch (entry.key) {
          '-journal' =>
            DatabaseRestoreJournalOperation.restoreCandidateJournalSidecar,
          '-wal' => DatabaseRestoreJournalOperation.restoreCandidateWalSidecar,
          '-shm' => DatabaseRestoreJournalOperation.restoreCandidateShmSidecar,
          _ => throw StateError('Unexpected sidecar suffix'),
        };
        _expectOperationIntentAndCompletion(journalHistory, snapshotOperation);
        _expectOperationIntentAndCompletion(journalHistory, restoreOperation);
      }
    },
  );

  test('recovery rejects calls when the host is not recovering', () async {
    final backupService = host.session.backupService;
    final preparation = DatabaseRestorePreparationResult(
      candidatePath: candidate.path,
      activeDatabasePath: activeDatabasePath,
      safetyBackupPath: candidate.path,
      rollbackDatabasePath: '$activeDatabasePath.rollback',
      stagingDirectoryPath: temporaryDirectory.path,
      stagedManifestPath: FullDatabaseBackupService.manifestFileFor(
        candidate,
      ).path,
      preservedSidecarPaths: const [],
      journal: DatabaseRestoreJournal(
        formatVersion: 4,
        transactionId: '00000000-0000-4000-8000-000000000001',
        activeDatabasePath: activeDatabasePath,
        selectedBackupPath: candidate.path,
        safetyBackupPath: candidate.path,
        safetyBackupVerified: true,
        originalRollbackDatabasePath: '$activeDatabasePath.rollback',
        transactionDirectoryPath: temporaryDirectory.path,
        stagingDirectoryPath: temporaryDirectory.path,
        stagedCandidatePath: candidate.path,
        stagedManifestPath: FullDatabaseBackupService.manifestFileFor(
          candidate,
        ).path,
        originalSidecars: const [],
        phase: DatabaseRestoreJournalPhase.candidateInstalled,
        pendingOperation: null,
        completedRestorationOperations: const [],
        completedOperations: const [],
        candidateSidecars: const [],
        unresolvedOperations: const [],
        reconciledOperations: const [],
        revision: 1,
        updatedAt: DateTime.utc(2026),
      ),
    );

    await expectLater(
      DatabaseRestoreRecoveryService(
        sessionHost: host,
        backupService: backupService,
      ).completeRestore(preparation),
      throwsStateError,
    );
    expect(host.state, DatabaseSessionState.ready);
  });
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
