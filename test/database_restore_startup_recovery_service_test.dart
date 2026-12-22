import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/services/database_restore_journal_service.dart';
import 'package:arqamy/core/services/database_restore_preflight_service.dart';
import 'package:arqamy/core/services/database_restore_startup_recovery_service.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _transactionId = '123e4567-e89b-42d3-a456-426614174000';
const _secondTransactionId = '223e4567-e89b-42d3-a456-426614174000';
const _fixedTime = '2026-12-20T12:00:00.000Z';

class _JournalFixture {
  _JournalFixture({
    required this.directory,
    required this.service,
    required this.transaction,
  });

  final Directory directory;
  final DatabaseRestoreJournalService service;
  final DatabaseRestoreJournalTransaction transaction;
}

void main() {
  late Directory temporaryDirectory;
  late String activeDatabasePath;
  late String referenceDatabasePath;
  late AppDatabase referenceDatabase;
  late FullDatabaseBackupService backupService;
  late File candidateBackup;
  var transactionDirectoryCounter = 0;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'arqamy_startup_recovery_test_',
    );
    activeDatabasePath = p.join(temporaryDirectory.path, 'active.sqlite');
    await _createDatabase(File(activeDatabasePath), marker: 'original');

    referenceDatabasePath = p.join(temporaryDirectory.path, 'reference.sqlite');
    await _createDatabase(File(referenceDatabasePath));
    referenceDatabase = await AppDatabase.open(path: referenceDatabasePath);
    backupService = FullDatabaseBackupService(
      database: referenceDatabase,
      sourceDatabasePath: referenceDatabasePath,
    );

    final candidateSource = p.join(
      temporaryDirectory.path,
      'candidate-source.sqlite',
    );
    await _createDatabase(File(candidateSource), marker: 'candidate');
    final candidateDirectory = Directory(
      p.join(temporaryDirectory.path, 'candidate-backups'),
    );
    candidateBackup = await _createBackup(
      File(candidateSource),
      candidateDirectory,
      'selected.sqlite',
    );
  });

  tearDown(() async {
    await referenceDatabase.close();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  DatabaseRestoreStartupRecoveryService createService({
    FullDatabaseBackupService? backup,
    DatabaseRestoreFileOperations? fileOperations,
  }) => DatabaseRestoreStartupRecoveryService(
    activeDatabasePath: activeDatabasePath,
    backupService: backup ?? backupService,
    fileOperations: fileOperations ?? const IoDatabaseRestoreFileOperations(),
  );

  Future<_JournalFixture> createFixture({
    String transactionId = _transactionId,
    DateTime? now,
    String? directoryName,
  }) async {
    final counter = transactionDirectoryCounter++;
    final name =
        directoryName ??
        '.arqamy-restore-${DateTime.parse(_fixedTime).microsecondsSinceEpoch + counter}';
    final directory = Directory(p.join(temporaryDirectory.path, name));
    await directory.create();
    final service = DatabaseRestoreJournalService(
      transactionDirectory: directory,
    );
    final journal = await service.createInitialJournal(
      activeDatabasePath: activeDatabasePath,
      selectedBackupPath: candidateBackup.path,
      stagingDirectoryPath: directory.path,
      stagedCandidatePath: p.join(directory.path, 'selected.sqlite'),
      stagedManifestPath: p.join(directory.path, 'selected.json'),
      transactionId: transactionId,
      now: now ?? DateTime.parse(_fixedTime),
    );
    return _JournalFixture(
      directory: directory,
      service: service,
      transaction: DatabaseRestoreJournalTransaction(
        service: service,
        journal: journal,
      ),
    );
  }

  Future<void> createSafetyBackup(_JournalFixture fixture) async {
    final destination = p.join(
      fixture.directory.path,
      'safety-backup-${fixture.transaction.journal.transactionId}.sqlite',
    );
    final safetyBackup = await _createBackup(
      File(activeDatabasePath),
      fixture.directory,
      p.basename(destination),
    );
    await fixture.transaction.runOperation(
      operation: DatabaseRestoreJournalOperation.createSafetyBackup,
      mutationKind: DatabaseRestoreJournalMutationKind.create,
      sourcePath: activeDatabasePath,
      destinationPath: destination,
      action: () async {
        final verification = await backupService.verifyBackup(safetyBackup);
        if (!verification.isValid) {
          throw StateError(
            verification.failureReason ?? 'Safety backup verification failed.',
          );
        }
        await fixture.transaction.recordSafetyBackupVerified(
          evidence: DatabaseRestoreJournalOperationEvidence(
            sourceExists: await File(activeDatabasePath).exists(),
            destinationExists: await safetyBackup.exists(),
            contentsMatch: true,
            destinationManifestExists:
                await FullDatabaseBackupService.manifestFileFor(
                  safetyBackup,
                ).exists(),
            partialBackupExists: await File('$destination.partial').exists(),
            partialManifestExists: await File(
              '${FullDatabaseBackupService.manifestFileFor(safetyBackup).path}.partial',
            ).exists(),
            safetyBackupVerified: true,
          ),
        );
      },
    );
  }

  Future<void> stageCandidate(_JournalFixture fixture) async {
    final stagedCandidate = p.join(fixture.directory.path, 'selected.sqlite');
    final stagedManifest = p.join(fixture.directory.path, 'selected.json');
    await fixture.transaction.runOperation(
      operation: DatabaseRestoreJournalOperation.stageCandidateFile,
      mutationKind: DatabaseRestoreJournalMutationKind.copy,
      sourcePath: candidateBackup.path,
      destinationPath: stagedCandidate,
      action: () async {
        await candidateBackup.copy(stagedCandidate);
      },
    );
    await fixture.transaction.runOperation(
      operation: DatabaseRestoreJournalOperation.stageManifestFile,
      mutationKind: DatabaseRestoreJournalMutationKind.copy,
      sourcePath: FullDatabaseBackupService.manifestFileFor(
        candidateBackup,
      ).path,
      destinationPath: stagedManifest,
      action: () async {
        await FullDatabaseBackupService.manifestFileFor(
          candidateBackup,
        ).copy(stagedManifest);
      },
    );
  }

  Future<String> preserveOriginal(
    _JournalFixture fixture, {
    bool preserveSidecar = false,
  }) async {
    final rollbackPath = p.join(
      fixture.directory.path,
      'active.sqlite.rollback-123',
    );
    if (preserveSidecar) {
      final originalSidecar = File('$activeDatabasePath-journal');
      await originalSidecar.writeAsString('preserved-sidecar', flush: true);
      final preservedSidecar = '$rollbackPath-journal';
      await fixture.transaction.runOperation(
        operation: DatabaseRestoreJournalOperation.preserveJournalSidecar,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: originalSidecar.path,
        destinationPath: preservedSidecar,
        action: () async {
          await originalSidecar.rename(preservedSidecar);
        },
      );
    }
    await fixture.transaction.runOperation(
      operation: DatabaseRestoreJournalOperation.preserveOriginalDatabase,
      mutationKind: DatabaseRestoreJournalMutationKind.rename,
      sourcePath: activeDatabasePath,
      destinationPath: rollbackPath,
      action: () async {
        await File(activeDatabasePath).rename(rollbackPath);
      },
    );
    return rollbackPath;
  }

  Future<void> leavePendingInstall(_JournalFixture fixture) async {
    final stagedCandidate = p.join(fixture.directory.path, 'selected.sqlite');
    fixture.transaction.journal = await fixture.service.recordPendingOperation(
      fixture.transaction.journal,
      DatabaseRestoreJournalPendingOperation(
        operation: DatabaseRestoreJournalOperation.installCandidate,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: stagedCandidate,
        destinationPath: activeDatabasePath,
      ),
      now: DateTime.parse(_fixedTime),
    );
  }

  Future<void> installCandidate(_JournalFixture fixture) async {
    final stagedCandidate = p.join(fixture.directory.path, 'selected.sqlite');
    await fixture.transaction.runOperation(
      operation: DatabaseRestoreJournalOperation.installCandidate,
      mutationKind: DatabaseRestoreJournalMutationKind.rename,
      sourcePath: stagedCandidate,
      destinationPath: activeDatabasePath,
      action: () async {
        await File(stagedCandidate).rename(activeDatabasePath);
      },
    );
  }

  Future<void> finishThroughPublication(_JournalFixture fixture) async {
    await createSafetyBackup(fixture);
    await stageCandidate(fixture);
    await preserveOriginal(fixture);
    await installCandidate(fixture);
    await fixture.transaction.transition(
      DatabaseRestoreJournalPhase.candidateValidated,
    );
    await fixture.transaction.runOperation(
      operation: DatabaseRestoreJournalOperation.publishRecoverySession,
      mutationKind: DatabaseRestoreJournalMutationKind.publish,
      sourcePath: activeDatabasePath,
      destinationPath: activeDatabasePath,
      action: () async {},
    );
  }

  Future<_JournalFixture> createCompletedFixture({
    String transactionId = _transactionId,
    String? directoryName,
    DateTime? now,
  }) async {
    final fixture = await createFixture(
      transactionId: transactionId,
      directoryName: directoryName,
      now: now,
    );
    await finishThroughPublication(fixture);
    await fixture.transaction.transition(DatabaseRestoreJournalPhase.completed);
    return fixture;
  }

  Future<_JournalFixture> createSessionPublishedFixture({
    String transactionId = _transactionId,
    String? directoryName,
    DateTime? now,
  }) async {
    final fixture = await createFixture(
      transactionId: transactionId,
      directoryName: directoryName,
      now: now,
    );
    await finishThroughPublication(fixture);
    return fixture;
  }

  /// Creates a non-terminal fixture with a pending candidate installation and
  /// no published session. The original database remains preserved on disk.
  Future<_JournalFixture> createUnresolvedFixture({
    String transactionId = _transactionId,
    String? directoryName,
    bool preserve = true,
  }) async {
    final fixture = await createFixture(
      transactionId: transactionId,
      directoryName: directoryName,
    );
    await stageCandidate(fixture);
    if (preserve) {
      await preserveOriginal(fixture);
      await leavePendingInstall(fixture);
    } else {
      // A pending staging operation is valid in the initial `prepared` phase
      // and does not move the active database, so several such fixtures can
      // coexist for conflict tests.
      fixture.transaction.journal = await fixture.service
          .recordPendingOperation(
            fixture.transaction.journal,
            DatabaseRestoreJournalPendingOperation(
              operation: DatabaseRestoreJournalOperation.stageCandidateFile,
              mutationKind: DatabaseRestoreJournalMutationKind.copy,
              sourcePath: candidateBackup.path,
              destinationPath: p.join(
                fixture.directory.path,
                'selected.sqlite',
              ),
            ),
          );
    }
    return fixture;
  }

  Future<_JournalFixture> createAbortedFixture({
    String transactionId = _transactionId,
    String? directoryName,
  }) async {
    final fixture = await createFixture(
      transactionId: transactionId,
      directoryName: directoryName,
    );
    await fixture.transaction.transition(DatabaseRestoreJournalPhase.aborted);
    return fixture;
  }

  /// Rewrites every published revision's `updatedAt` without changing its
  /// filename or any other content. Recovery must not treat this as ordering.
  Future<void> rewriteUpdatedAt(Directory directory, DateTime timestamp) async {
    for (final file in directory.listSync().whereType<File>()) {
      if (p.extension(file.path) != '.json' ||
          !p.basename(file.path).startsWith('database-restore-journal-')) {
        continue;
      }
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) continue;
      decoded['updatedAt'] = timestamp.toUtc().toIso8601String();
      await file.writeAsString(jsonEncode(decoded), flush: true);
    }
  }

  Future<String> readMarker() async {
    final database = await AppDatabase.open(path: activeDatabasePath);
    try {
      final rows = await database
          .customSelect('SELECT value FROM restore_marker')
          .get();
      return rows.single.read<String>('value');
    } finally {
      await database.close();
    }
  }

  int publishedRevisionCount(Directory directory) => directory
      .listSync()
      .where(
        (entity) =>
            p.basename(entity.path).startsWith('database-restore-journal-') &&
            p.extension(entity.path) == '.json',
      )
      .length;

  Future<void> expectStartupError(
    Future<Object?> operation,
    DatabaseRestoreJournalErrorCode code,
  ) async {
    await expectLater(
      operation,
      throwsA(
        isA<DatabaseRestoreJournalException>().having(
          (error) => error.code,
          'code',
          code,
        ),
      ),
    );
  }

  test('reports when no restore artifacts exist', () async {
    final result = await createService().recover();

    expect(result.discovery.isEmpty, isTrue);
    expect(result.transactions, isEmpty);
    expect(result.didRecoverFiles, isFalse);
  });

  test('accepts valid completed history without changing files', () async {
    final fixture = await createCompletedFixture();
    final revisionsBefore = publishedRevisionCount(fixture.directory);
    final activeBytesBefore = await File(activeDatabasePath).readAsBytes();

    final result = await createService().recover();

    expect(result.transactions, hasLength(1));
    expect(
      result.transactions.single.outcome,
      DatabaseRestoreStartupRecoveryOutcome.noAction,
    );
    expect(
      result.transactions.single.phaseAfter,
      DatabaseRestoreJournalPhase.completed,
    );
    expect(result.didRecoverFiles, isFalse);
    expect(publishedRevisionCount(fixture.directory), revisionsBefore);
    expect(await File(activeDatabasePath).readAsBytes(), activeBytesBefore);
  });

  test('accepts a valid aborted history without changing files', () async {
    final fixture = await createFixture();
    await fixture.transaction.transition(DatabaseRestoreJournalPhase.aborted);
    final revisionsBefore = publishedRevisionCount(fixture.directory);

    final result = await createService().recover();

    expect(
      result.transactions.single.outcome,
      DatabaseRestoreStartupRecoveryOutcome.noAction,
    );
    expect(publishedRevisionCount(fixture.directory), revisionsBefore);
    expect(await readMarker(), 'original');
  });

  test('reconciles an interrupted install and restores the original database '
      'with its recorded sidecar', () async {
    final fixture = await createFixture();
    await stageCandidate(fixture);
    final rollbackPath = await preserveOriginal(fixture, preserveSidecar: true);
    await leavePendingInstall(fixture);
    final revisionsBefore = publishedRevisionCount(fixture.directory);
    final preRecoveryJournal = await fixture.service.loadLatestPublishedJournal(
      transactionId: _transactionId,
      expectedActiveDatabasePath: activeDatabasePath,
      expectedTransactionDirectory: fixture.directory.path,
    );
    expect(preRecoveryJournal!.originalRollbackDatabasePath, rollbackPath);
    expect(preRecoveryJournal.originalSidecars, isNotEmpty);

    final result = await createService().recover();

    expect(
      result.transactions.single.outcome,
      DatabaseRestoreStartupRecoveryOutcome.restoredOriginalDatabase,
    );
    expect(
      result.transactions.single.phaseAfter,
      DatabaseRestoreJournalPhase.originalRestored,
    );
    expect(result.didRecoverFiles, isTrue);
    expect(
      await File('$activeDatabasePath-journal').readAsString(),
      'preserved-sidecar',
    );
    expect(await readMarker(), 'original');
    expect(await File(rollbackPath).exists(), isTrue);
    expect(await File('$rollbackPath-journal').exists(), isTrue);
    expect(
      await File(p.join(fixture.directory.path, 'selected.sqlite')).exists(),
      isTrue,
    );
    expect(
      publishedRevisionCount(fixture.directory),
      greaterThan(revisionsBefore),
    );

    final journal = await fixture.service.loadLatestPublishedJournal(
      transactionId: _transactionId,
      expectedActiveDatabasePath: activeDatabasePath,
      expectedTransactionDirectory: fixture.directory.path,
    );
    expect(journal!.pendingOperation, isNull);
    expect(journal.unresolvedOperations, isEmpty);
    expect(
      journal.reconciledOperations.map((item) => item.operation.operation),
      contains(DatabaseRestoreJournalOperation.installCandidate),
    );
  });

  test('restores a verified safety backup after the installed candidate fails '
      'validation', () async {
    final fixture = await createFixture();
    await createSafetyBackup(fixture);
    await stageCandidate(fixture);
    final rollbackPath = await preserveOriginal(fixture);
    await File(rollbackPath).delete();
    await installCandidate(fixture);
    final safetyPath = p.join(
      fixture.directory.path,
      'safety-backup-$_transactionId.sqlite',
    );
    await File(activeDatabasePath).writeAsString('corrupt', flush: true);

    final result = await createService().recover();

    expect(
      result.transactions.single.outcome,
      DatabaseRestoreStartupRecoveryOutcome.restoredSafetyBackup,
    );
    expect(
      result.transactions.single.phaseAfter,
      DatabaseRestoreJournalPhase.safetyRestored,
    );
    expect(await readMarker(), 'original');
    expect(await File(safetyPath).exists(), isTrue);
    expect(await File(p.setExtension(safetyPath, '.json')).exists(), isTrue);
    expect(
      fixture.directory
          .listSync()
          .where(
            (entity) =>
                p.basename(entity.path).startsWith('failed-original-recovery'),
          )
          .isNotEmpty,
      isTrue,
    );
  });

  test('rejects malformed published JSON', () async {
    final fixture = await createFixture();
    final malformed = p.join(
      fixture.directory.path,
      'database-restore-journal-$_transactionId-r000000000002-'
      '${'a' * 32}.json',
    );
    await File(malformed).writeAsString('{bad', flush: true);

    await expectStartupError(
      createService().recover(),
      DatabaseRestoreJournalErrorCode.corruptPublishedRevision,
    );
  });

  test('rejects an unfinished journal claim', () async {
    final fixture = await createFixture();
    await File(
      p.join(
        fixture.directory.path,
        'database-restore-journal-$_transactionId-r000000000002.claim',
      ),
    ).writeAsString('', flush: true);

    await expectStartupError(
      createService().recover(),
      DatabaseRestoreJournalErrorCode.incompletePublication,
    );
  });

  test('rejects an unknown or malformed staging directory name', () async {
    final directory = Directory(
      p.join(temporaryDirectory.path, '.arqamy-restore-not-a-timestamp'),
    );
    await directory.create();

    await expectStartupError(
      createService().recover(),
      DatabaseRestoreJournalErrorCode.suspiciousArtifacts,
    );
  });

  test('rejects a journal that references a foreign active database', () async {
    final directory = Directory(
      p.join(temporaryDirectory.path, '.arqamy-restore-300000000000'),
    );
    await directory.create();
    final service = DatabaseRestoreJournalService(
      transactionDirectory: directory,
    );
    await service.createInitialJournal(
      activeDatabasePath: p.join(temporaryDirectory.path, 'foreign.sqlite'),
      selectedBackupPath: candidateBackup.path,
      stagingDirectoryPath: directory.path,
      stagedCandidatePath: p.join(directory.path, 'selected.sqlite'),
      transactionId: _transactionId,
      now: DateTime.parse(_fixedTime),
    );

    await expectStartupError(
      createService().recover(),
      DatabaseRestoreJournalErrorCode.invalidPaths,
    );
  });

  test(
    'rejects two active restore transactions for the same database',
    () async {
      await createFixture();
      await createFixture(transactionId: _secondTransactionId);

      await expectStartupError(
        createService().recover(),
        DatabaseRestoreJournalErrorCode.conflictingRevisions,
      );
    },
  );

  test(
    'discovers transaction directories without prior transaction IDs',
    () async {
      final fixture = await createFixture();
      final directory = Directory(temporaryDirectory.path);
      final discovery = await DatabaseRestoreJournalService(
        transactionDirectory: directory,
      ).discoverGlobalTransactions(directory: directory);

      expect(discovery.transactions, hasLength(1));
      expect(discovery.transactions.single.transactionId, _transactionId);
      expect(
        discovery.transactions.single.directory.path,
        fixture.directory.path,
      );
      expect(discovery.isEmpty, isFalse);
    },
  );

  test('rejects a corrupt earlier published revision', () async {
    final fixture = await createFixture();
    await fixture.transaction.transition(DatabaseRestoreJournalPhase.aborted);
    final revisions = await fixture.service.listPublishedRevisions(
      transactionId: _transactionId,
    );
    await revisions.publishedRevisions.first.file.writeAsString(
      '{broken',
      flush: true,
    );

    await expectStartupError(
      createService().recover(),
      DatabaseRestoreJournalErrorCode.corruptPublishedRevision,
    );
  });

  test('rejects conflicting published revisions', () async {
    final fixture = await createFixture();
    await fixture.transaction.transition(DatabaseRestoreJournalPhase.aborted);
    final revisions = await fixture.service.listPublishedRevisions(
      transactionId: _transactionId,
    );
    final latest = revisions.publishedRevisions.last;
    final conflicting = p.join(
      fixture.directory.path,
      'database-restore-journal-$_transactionId-r'
      '${latest.revision.toString().padLeft(12, '0')}-${'b' * 32}.json',
    );
    await latest.file.copy(conflicting);

    await expectStartupError(
      createService().recover(),
      DatabaseRestoreJournalErrorCode.conflictingRevisions,
    );
  });

  test('rejects a malformed journal filename', () async {
    final fixture = await createFixture();
    await File(
      p.join(
        fixture.directory.path,
        'database-restore-journal-not-a-uuid-'
        'r000000000002-${'a' * 32}.json',
      ),
    ).writeAsString('{}', flush: true);

    await expectStartupError(
      createService().recover(),
      DatabaseRestoreJournalErrorCode.suspiciousArtifacts,
    );
  });

  test('rejects an unfinished temporary journal publication', () async {
    final fixture = await createFixture();
    await File(
      p.join(
        fixture.directory.path,
        'database-restore-journal-$_transactionId-'
        'r000000000002-${'a' * 32}.tmp',
      ),
    ).writeAsString('{}', flush: true);

    await expectStartupError(
      createService().recover(),
      DatabaseRestoreJournalErrorCode.incompletePublication,
    );
  });

  test('rejects a transaction directory with no journal artifacts', () async {
    final directory = Directory(
      p.join(temporaryDirectory.path, '.arqamy-restore-400000000000'),
    );
    await directory.create();

    await expectStartupError(
      createService().recover(),
      DatabaseRestoreJournalErrorCode.incompletePublication,
    );
  });

  test('does not follow a symbolic-link journal artifact', () async {
    final fixture = await createFixture();
    final revisions = await fixture.service.listPublishedRevisions(
      transactionId: _transactionId,
    );
    final service = DatabaseRestoreStartupRecoveryService(
      activeDatabasePath: activeDatabasePath,
      backupService: backupService,
      journalFileOperations: _SymbolicLinkJournalOperations(
        revisions.publishedRevisions.single.file.path,
      ),
    );

    await expectStartupError(
      service.recover(),
      DatabaseRestoreJournalErrorCode.suspiciousArtifacts,
    );
  });

  test('rejects traversal in the configured active database path', () async {
    final service = DatabaseRestoreStartupRecoveryService(
      activeDatabasePath: p.join(
        temporaryDirectory.path,
        'nested',
        '..',
        'active.sqlite',
      ),
      backupService: backupService,
    );

    await expectStartupError(
      service.recover(),
      DatabaseRestoreJournalErrorCode.invalidPaths,
    );
  });

  test(
    'reconciles an unresolved operation before restoring the original',
    () async {
      final fixture = await createFixture();
      await stageCandidate(fixture);
      await preserveOriginal(fixture);
      await leavePendingInstall(fixture);
      await fixture.transaction.retainPendingOperationForInspection();

      final result = await createService().recover();

      expect(
        result.transactions.single.outcome,
        DatabaseRestoreStartupRecoveryOutcome.restoredOriginalDatabase,
      );
      final journal = await fixture.service.loadLatestPublishedJournal(
        transactionId: _transactionId,
        expectedActiveDatabasePath: activeDatabasePath,
        expectedTransactionDirectory: fixture.directory.path,
      );
      expect(journal!.unresolvedOperations, isEmpty);
      expect(
        journal.reconciledOperations.map((item) => item.operation.operation),
        contains(DatabaseRestoreJournalOperation.installCandidate),
      );
    },
  );

  test(
    'quarantines an invalid installed candidate before restoring original',
    () async {
      final fixture = await createFixture();
      await stageCandidate(fixture);
      await preserveOriginal(fixture);
      await installCandidate(fixture);
      await File(activeDatabasePath).writeAsString('corrupt', flush: true);

      final result = await createService().recover();

      expect(
        result.transactions.single.outcome,
        DatabaseRestoreStartupRecoveryOutcome.restoredOriginalDatabase,
      );
      expect(
        fixture.directory
            .listSync()
            .where(
              (entity) =>
                  p.basename(entity.path).startsWith('failed-candidate'),
            )
            .isNotEmpty,
        isTrue,
      );
      expect(await readMarker(), 'original');
    },
  );

  test(
    'fails closed when journal persistence fails during reconciliation',
    () async {
      final fixture = await createFixture();
      await stageCandidate(fixture);
      final rollbackPath = await preserveOriginal(fixture);
      await leavePendingInstall(fixture);
      final service = DatabaseRestoreStartupRecoveryService(
        activeDatabasePath: activeDatabasePath,
        backupService: backupService,
        journalFileOperations: const _FailingJournalWriteOperations(),
      );

      await expectLater(service.recover(), throwsA(isA<FileSystemException>()));
      expect(await File(rollbackPath).exists(), isTrue);
      expect(await File(activeDatabasePath).exists(), isFalse);
    },
  );

  test(
    'fails closed before recovery when another transaction failed',
    () async {
      final fixture = await createFixture();
      await stageCandidate(fixture);
      final rollbackPath = await preserveOriginal(fixture);
      await leavePendingInstall(fixture);
      final failedFixture = await createFixture(
        transactionId: _secondTransactionId,
      );
      await failedFixture.transaction.transition(
        DatabaseRestoreJournalPhase.failed,
      );

      await expectLater(createService().recover(), throwsA(isA<StateError>()));
      expect(await File(rollbackPath).exists(), isTrue);
      expect(await File(activeDatabasePath).exists(), isFalse);
    },
  );

  test('fails closed when the safety backup checksum is invalid', () async {
    final fixture = await createFixture();
    await createSafetyBackup(fixture);
    await stageCandidate(fixture);
    final rollbackPath = await preserveOriginal(fixture);
    await File(rollbackPath).delete();
    await installCandidate(fixture);
    final safetyPath = p.join(
      fixture.directory.path,
      'safety-backup-$_transactionId.sqlite',
    );
    await File(safetyPath).writeAsString('corrupt', flush: true);
    await File(activeDatabasePath).writeAsString('corrupt', flush: true);

    await expectLater(createService().recover(), throwsA(isA<StateError>()));
    expect(await File(activeDatabasePath).readAsString(), 'corrupt');
  });

  test(
    'accepts multiple valid completed histories without ordering them',
    () async {
      final first = await createCompletedFixture(
        transactionId: _transactionId,
        directoryName: '.arqamy-restore-900000000000',
      );
      // Building the second history replaces the active database with the first
      // candidate; both journals remain complete and terminal.
      final second = await createCompletedFixture(
        transactionId: _secondTransactionId,
        directoryName: '.arqamy-restore-100000000000',
      );
      final bytesBefore = await File(activeDatabasePath).readAsBytes();
      final firstRevisions = publishedRevisionCount(first.directory);
      final secondRevisions = publishedRevisionCount(second.directory);

      final result = await createService().recover();

      expect(result.transactions, hasLength(2));
      expect(result.transactions.map((item) => item.outcome).toSet(), {
        DatabaseRestoreStartupRecoveryOutcome.noAction,
      });
      expect(result.didRecoverFiles, isFalse);
      expect(publishedRevisionCount(first.directory), firstRevisions);
      expect(publishedRevisionCount(second.directory), secondRevisions);
      expect(await File(activeDatabasePath).readAsBytes(), bytesBefore);
    },
  );

  test(
    'reversed journal timestamps do not influence terminal validation',
    () async {
      final first = await createCompletedFixture(
        transactionId: _transactionId,
        directoryName: '.arqamy-restore-500000000000',
      );
      final second = await createCompletedFixture(
        transactionId: _secondTransactionId,
        directoryName: '.arqamy-restore-400000000000',
      );
      // The later transaction ID carries strictly earlier wall-clock times.
      await rewriteUpdatedAt(
        second.directory,
        DateTime.parse('2020-01-01T00:00:00.000Z'),
      );
      await rewriteUpdatedAt(
        first.directory,
        DateTime.parse('2030-01-01T00:00:00.000Z'),
      );

      final result = await createService().recover();

      expect(result.transactions, hasLength(2));
      expect(result.transactions.map((item) => item.outcome).toSet(), {
        DatabaseRestoreStartupRecoveryOutcome.noAction,
      });
      expect(result.didRecoverFiles, isFalse);
    },
  );

  test(
    'fails closed when a completed history coexists with an unresolved one',
    () async {
      await createCompletedFixture(
        transactionId: _transactionId,
        directoryName: '.arqamy-restore-600000000000',
      );
      await createUnresolvedFixture(
        transactionId: _secondTransactionId,
        directoryName: '.arqamy-restore-610000000000',
        preserve: false,
      );

      await expectStartupError(
        createService().recover(),
        DatabaseRestoreJournalErrorCode.conflictingRevisions,
      );
    },
  );

  test(
    'fails closed when a published history coexists with an unresolved one',
    () async {
      await createSessionPublishedFixture(
        transactionId: _transactionId,
        directoryName: '.arqamy-restore-620000000000',
      );
      await createUnresolvedFixture(
        transactionId: _secondTransactionId,
        directoryName: '.arqamy-restore-630000000000',
        preserve: false,
      );

      await expectStartupError(
        createService().recover(),
        DatabaseRestoreJournalErrorCode.conflictingRevisions,
      );
    },
  );

  test(
    'fails closed when an aborted history coexists with an unresolved one',
    () async {
      await createAbortedFixture(
        transactionId: _transactionId,
        directoryName: '.arqamy-restore-640000000000',
      );
      await createUnresolvedFixture(
        transactionId: _secondTransactionId,
        directoryName: '.arqamy-restore-650000000000',
        preserve: false,
      );

      await expectStartupError(
        createService().recover(),
        DatabaseRestoreJournalErrorCode.conflictingRevisions,
      );
    },
  );

  test('fails closed with two unresolved transactions', () async {
    await createUnresolvedFixture(
      transactionId: _transactionId,
      directoryName: '.arqamy-restore-660000000000',
    );
    await createUnresolvedFixture(
      transactionId: _secondTransactionId,
      directoryName: '.arqamy-restore-670000000000',
      preserve: false,
    );

    await expectStartupError(
      createService().recover(),
      DatabaseRestoreJournalErrorCode.conflictingRevisions,
    );
  });

  test(
    'transaction IDs and directory suffixes do not order recovery',
    () async {
      // Lexical ID order and numeric suffix order point in opposite directions.
      await createUnresolvedFixture(
        transactionId: 'aaaaaaa0-0000-4000-8000-000000000000',
        directoryName: '.arqamy-restore-999000000000',
        preserve: false,
      );
      await createUnresolvedFixture(
        transactionId: 'fffffff0-0000-4000-8000-000000000000',
        directoryName: '.arqamy-restore-111000000000',
        preserve: false,
      );

      await expectStartupError(
        createService().recover(),
        DatabaseRestoreJournalErrorCode.conflictingRevisions,
      );
      expect(await File(activeDatabasePath).exists(), isTrue);
    },
  );

  test(
    'identical staged candidates do not establish transaction ownership',
    () async {
      final first = await createUnresolvedFixture(
        transactionId: _transactionId,
        directoryName: '.arqamy-restore-710000000000',
      );
      final second = await createUnresolvedFixture(
        transactionId: _secondTransactionId,
        directoryName: '.arqamy-restore-720000000000',
        preserve: false,
      );
      final firstCandidate = await File(
        p.join(first.directory.path, 'selected.sqlite'),
      ).readAsBytes();
      final secondCandidate = await File(
        p.join(second.directory.path, 'selected.sqlite'),
      ).readAsBytes();
      expect(firstCandidate, secondCandidate);

      await expectStartupError(
        createService().recover(),
        DatabaseRestoreJournalErrorCode.conflictingRevisions,
      );
    },
  );

  test(
    'fails closed when a terminal history has an invalid active database',
    () async {
      final fixture = await createCompletedFixture();
      final revisionCount = publishedRevisionCount(fixture.directory);
      await File(activeDatabasePath).writeAsString('corrupt', flush: true);

      await expectLater(createService().recover(), throwsA(isA<StateError>()));
      expect(await File(activeDatabasePath).readAsString(), 'corrupt');
      expect(publishedRevisionCount(fixture.directory), revisionCount);
    },
  );

  test('fails closed when a terminal history has no active database', () async {
    await createCompletedFixture();
    await File(activeDatabasePath).delete();

    await expectLater(
      createService().recover(),
      throwsA(isA<FileSystemException>()),
    );
  });

  test(
    'tolerates a missing historical safety backup for terminal histories',
    () async {
      final fixture = await createCompletedFixture();
      final safetyPath = p.join(
        fixture.directory.path,
        'safety-backup-$_transactionId.sqlite',
      );
      await File(safetyPath).delete();
      final revisionsBefore = publishedRevisionCount(fixture.directory);
      final bytesBefore = await File(activeDatabasePath).readAsBytes();

      final result = await createService().recover();

      expect(
        result.transactions.single.outcome,
        DatabaseRestoreStartupRecoveryOutcome.noAction,
      );
      expect(publishedRevisionCount(fixture.directory), revisionsBefore);
      expect(await File(activeDatabasePath).readAsBytes(), bytesBefore);
    },
  );

  test(
    'fails closed when an aborted journal still has an open operation',
    () async {
      final fixture = await createFixture();
      fixture.transaction.journal = await fixture.service
          .recordPendingOperation(
            fixture.transaction.journal,
            DatabaseRestoreJournalPendingOperation(
              operation: DatabaseRestoreJournalOperation.stageCandidateFile,
              mutationKind: DatabaseRestoreJournalMutationKind.copy,
              sourcePath: candidateBackup.path,
              destinationPath: p.join(
                fixture.directory.path,
                'selected.sqlite',
              ),
            ),
          );
      await fixture.transaction.retainPendingOperationForInspection();
      await fixture.transaction.transition(DatabaseRestoreJournalPhase.aborted);
      final revisionsBefore = publishedRevisionCount(fixture.directory);

      await expectLater(createService().recover(), throwsA(isA<StateError>()));
      expect(publishedRevisionCount(fixture.directory), revisionsBefore);
      expect(await readMarker(), 'original');
    },
  );

  test(
    'fails closed on an ambiguous WAL plus rollback-journal bundle',
    () async {
      await createCompletedFixture();
      await File('$activeDatabasePath-journal').writeAsString('journal-bytes');
      await File('$activeDatabasePath-wal').writeAsString('wal-bytes');

      await expectLater(createService().recover(), throwsA(isA<StateError>()));
      expect(
        await File('$activeDatabasePath-journal').readAsString(),
        'journal-bytes',
      );
      expect(await File('$activeDatabasePath-wal').readAsString(), 'wal-bytes');
    },
  );

  test(
    'disposable validation does not modify preserved sidecar bytes',
    () async {
      final rollbackFixture = await createCompletedFixture(
        transactionId: _transactionId,
        directoryName: '.arqamy-restore-730000000000',
      );
      final rollbackSidecar = File(
        '${rollbackFixture.directory.path}/active-journal',
      );
      await rollbackSidecar.writeAsString(
        'preserved-rollback-bytes',
        flush: true,
      );
      final rollbackBytes = await rollbackSidecar.readAsBytes();
      final rollbackDatabaseBytes = await File(
        activeDatabasePath,
      ).readAsBytes();

      await createService().recover();

      expect(await rollbackSidecar.readAsBytes(), rollbackBytes);
      expect(
        await File(activeDatabasePath).readAsBytes(),
        rollbackDatabaseBytes,
      );

      final walFixture = await createCompletedFixture(
        transactionId: _secondTransactionId,
        directoryName: '.arqamy-restore-740000000000',
      );
      final walSidecar = File('${walFixture.directory.path}/active-wal');
      await walSidecar.writeAsString('preserved-wal-bytes', flush: true);
      final walBytes = await walSidecar.readAsBytes();
      final walDatabaseBytes = await File(activeDatabasePath).readAsBytes();

      await createService().recover();

      expect(await walSidecar.readAsBytes(), walBytes);
      expect(await File(activeDatabasePath).readAsBytes(), walDatabaseBytes);
    },
  );

  test(
    'recovery is idempotent when retried after restoring the original',
    () async {
      final fixture = await createUnresolvedFixture();
      final first = await createService().recover();
      expect(
        first.transactions.single.outcome,
        DatabaseRestoreStartupRecoveryOutcome.restoredOriginalDatabase,
      );
      final revisionsAfterFirst = publishedRevisionCount(fixture.directory);
      final bytesAfterFirst = await File(activeDatabasePath).readAsBytes();

      final second = await createService().recover();

      expect(
        second.transactions.single.outcome,
        DatabaseRestoreStartupRecoveryOutcome.validatedExistingDatabase,
      );
      expect(second.didRecoverFiles, isFalse);
      expect(publishedRevisionCount(fixture.directory), revisionsAfterFirst);
      expect(await File(activeDatabasePath).readAsBytes(), bytesAfterFirst);
    },
  );

  test(
    'fails closed when aborted history contains inconsistent completed-operation evidence',
    () async {
      final fixture = await createFixture();
      final staged = p.join(fixture.directory.path, 'selected.sqlite');
      await fixture.transaction.runOperation(
        operation: DatabaseRestoreJournalOperation.stageCandidateFile,
        mutationKind: DatabaseRestoreJournalMutationKind.copy,
        sourcePath: candidateBackup.path,
        destinationPath: staged,
        action: () async {
          await candidateBackup.copy(staged);
        },
      );
      await fixture.transaction.transition(DatabaseRestoreJournalPhase.aborted);
      // Tamper after terminalization: recorded completed evidence is now inconsistent.
      await File(staged).delete();
      final revisionsBefore = publishedRevisionCount(fixture.directory);
      final activeBytesBefore = await File(activeDatabasePath).readAsBytes();

      await expectLater(createService().recover(), throwsA(isA<StateError>()));

      expect(await File(activeDatabasePath).readAsBytes(), activeBytesBefore);
      expect(publishedRevisionCount(fixture.directory), revisionsBefore);
      final journal = await fixture.service.loadLatestPublishedJournal(
        transactionId: _transactionId,
        expectedActiveDatabasePath: activeDatabasePath,
        expectedTransactionDirectory: fixture.directory.path,
      );
      expect(journal, isNotNull);
      expect(journal!.phase, DatabaseRestoreJournalPhase.aborted);
      expect(journal.revision, greaterThanOrEqualTo(2));
      expect(
        journal.completedOperations.any(
          (op) =>
              op.operation ==
              DatabaseRestoreJournalOperation.stageCandidateFile,
        ),
        isTrue,
      );
    },
  );

  test('original database with WAL is not marked restored before the complete '
      'bundle validates', () async {
    final sourceDb = File(p.join(temporaryDirectory.path, 'wal-source.sqlite'));
    await _createDatabase(sourceDb, marker: 'original-wal');
    final walDb = await AppDatabase.open(path: sourceDb.path);
    await walDb.customStatement('PRAGMA journal_mode=WAL');
    await walDb.customStatement(
      "INSERT INTO restore_marker (value) VALUES ('wal-frame')",
    );
    await walDb.customSelect('SELECT count(*) AS c FROM restore_marker').get();
    await walDb.close();
    final walBytes = await File('${sourceDb.path}-wal').exists()
        ? await File('${sourceDb.path}-wal').readAsBytes()
        : const <int>[1, 2, 3];
    final sourceBytes = await sourceDb.readAsBytes();

    final fixture = await createFixture();
    await stageCandidate(fixture);
    final rollbackPath = p.join(
      fixture.directory.path,
      'active.sqlite.rollback-123',
    );
    final preservedWal = '$rollbackPath-wal';

    // Preserve WAL sidecar while still in prepared/preservingOriginal-valid phase.
    await File('$activeDatabasePath-wal').writeAsBytes(walBytes, flush: true);
    await fixture.transaction.runOperation(
      operation: DatabaseRestoreJournalOperation.preserveWalSidecar,
      mutationKind: DatabaseRestoreJournalMutationKind.rename,
      sourcePath: '$activeDatabasePath-wal',
      destinationPath: preservedWal,
      action: () async {
        await File('$activeDatabasePath-wal').rename(preservedWal);
      },
    );

    // Preserve original main DB bytes.
    await File(activeDatabasePath).writeAsBytes(sourceBytes, flush: true);
    await fixture.transaction.runOperation(
      operation: DatabaseRestoreJournalOperation.preserveOriginalDatabase,
      mutationKind: DatabaseRestoreJournalMutationKind.rename,
      sourcePath: activeDatabasePath,
      destinationPath: rollbackPath,
      action: () async {
        await File(activeDatabasePath).rename(rollbackPath);
      },
    );

    await File(
      activeDatabasePath,
    ).writeAsString('corrupt-candidate', flush: true);
    await leavePendingInstall(fixture);

    // Corrupt preserved WAL so the restored bundle fails validation.
    const badWalBytes = <int>[9, 9, 9, 9, 9];
    await File(preservedWal).writeAsBytes(badWalBytes, flush: true);
    final revisionsBefore = publishedRevisionCount(fixture.directory);

    await expectLater(createService().recover(), throwsA(isA<Object>()));

    final journal = await fixture.service.loadLatestPublishedJournal(
      transactionId: _transactionId,
      expectedActiveDatabasePath: activeDatabasePath,
      expectedTransactionDirectory: fixture.directory.path,
    );
    expect(journal, isNotNull);
    expect(
      journal!.completedRestorationOperations,
      isNot(contains(DatabaseRestoreJournalOperation.restoreOriginalDatabase)),
      reason: 'main DB must not be marked restored before bundle validates',
    );
    expect(
      journal.completedOperations.any(
        (op) =>
            op.operation ==
            DatabaseRestoreJournalOperation.restoreOriginalDatabase,
      ),
      isFalse,
    );
    expect(
      journal.completedOperations.any(
        (op) =>
            op.operation == DatabaseRestoreJournalOperation.restoreWalSidecar,
      ),
      isFalse,
    );
    expect(await File(preservedWal).readAsBytes(), badWalBytes);
    expect(await File(rollbackPath).readAsBytes(), sourceBytes);
    expect(
      publishedRevisionCount(fixture.directory),
      greaterThanOrEqualTo(revisionsBefore),
    );
  });

  test(
    'interrupted main/sidecar restoration can be retried safely and idempotently',
    () async {
      final sourceDb = File(
        p.join(temporaryDirectory.path, 'wal-interrupt-source.sqlite'),
      );
      await _createDatabase(sourceDb, marker: 'original-wal');
      final walDb = await AppDatabase.open(path: sourceDb.path);
      await walDb.customStatement('PRAGMA journal_mode=WAL');
      await walDb.customStatement('PRAGMA wal_autocheckpoint=0');
      await walDb.customStatement(
        'CREATE TABLE IF NOT EXISTS wal_marker (value TEXT NOT NULL)',
      );
      await walDb.customStatement(
        "INSERT INTO wal_marker (value) VALUES ('wal-frame')",
      );
      await walDb.customSelect('SELECT count(*) AS c FROM wal_marker').get();
      final walFile = File('${sourceDb.path}-wal');
      final walBytes = await walFile.exists()
          ? await walFile.readAsBytes()
          : const <int>[];
      await walDb.close();
      final sourceBytes = await sourceDb.readAsBytes();
      expect(walBytes, isNotEmpty, reason: 'test requires real WAL bytes');

      final fixture = await createFixture();
      await stageCandidate(fixture);
      final rollbackPath = p.join(
        fixture.directory.path,
        'active.sqlite.rollback-123',
      );
      final preservedWal = '$rollbackPath-wal';

      // Preserve WAL sidecar while still in prepared/preservingOriginal-valid phase.
      await File('$activeDatabasePath-wal').writeAsBytes(walBytes, flush: true);
      await fixture.transaction.runOperation(
        operation: DatabaseRestoreJournalOperation.preserveWalSidecar,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: '$activeDatabasePath-wal',
        destinationPath: preservedWal,
        action: () async {
          await File('$activeDatabasePath-wal').rename(preservedWal);
        },
      );

      // Preserve original main DB bytes.
      await File(activeDatabasePath).writeAsBytes(sourceBytes, flush: true);
      await fixture.transaction.runOperation(
        operation: DatabaseRestoreJournalOperation.preserveOriginalDatabase,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: activeDatabasePath,
        destinationPath: rollbackPath,
        action: () async {
          await File(activeDatabasePath).rename(rollbackPath);
        },
      );

      await leavePendingInstall(fixture);

      final failingService = DatabaseRestoreStartupRecoveryService(
        activeDatabasePath: activeDatabasePath,
        backupService: backupService,
        fileOperations: _FailOnCopyToActiveOperations(activeDatabasePath),
      );
      await expectLater(
        failingService.recover(),
        throwsA(isA<FileSystemException>()),
      );

      final midJournal = await fixture.service.loadLatestPublishedJournal(
        transactionId: _transactionId,
        expectedActiveDatabasePath: activeDatabasePath,
        expectedTransactionDirectory: fixture.directory.path,
      );
      expect(midJournal, isNotNull);
      expect(
        midJournal!.completedRestorationOperations,
        isNot(
          contains(DatabaseRestoreJournalOperation.restoreOriginalDatabase),
        ),
      );
      expect(
        midJournal.completedRestorationOperations,
        isNot(contains(DatabaseRestoreJournalOperation.restoreWalSidecar)),
      );
      // Main DB must not have been finalized as restored by the interrupted run.
      expect(await File(activeDatabasePath).exists(), isFalse);
      // Preserved original artifacts remain intact for retry.
      expect(await File(rollbackPath).readAsBytes(), sourceBytes);
      expect(await File(preservedWal).readAsBytes(), walBytes);

      final result = await createService().recover();
      expect(
        result.transactions.single.outcome,
        DatabaseRestoreStartupRecoveryOutcome.restoredOriginalDatabase,
      );
      final journalAfterRecovery = await fixture.service
          .loadLatestPublishedJournal(
            transactionId: _transactionId,
            expectedActiveDatabasePath: activeDatabasePath,
            expectedTransactionDirectory: fixture.directory.path,
          );
      expect(journalAfterRecovery, isNotNull);
      expect(
        journalAfterRecovery!.completedRestorationOperations,
        contains(DatabaseRestoreJournalOperation.restoreOriginalDatabase),
      );
      expect(
        journalAfterRecovery.completedRestorationOperations,
        contains(DatabaseRestoreJournalOperation.restoreWalSidecar),
      );
      expect(await File(activeDatabasePath).readAsBytes(), sourceBytes);
      final restoredWalPath = '$activeDatabasePath-wal';
      if (await File(restoredWalPath).exists()) {
        expect(await File(restoredWalPath).readAsBytes(), walBytes);
      }
      final restoredDb = await AppDatabase.open(path: activeDatabasePath);
      try {
        final markers = await restoredDb
            .customSelect('SELECT value FROM restore_marker')
            .get();
        expect(
          markers.map((row) => row.read<String>('value')),
          contains('original-wal'),
        );
      } finally {
        await restoredDb.close();
      }

      final revisionsAfterRecovery = publishedRevisionCount(fixture.directory);
      final bytesAfterRecovery = await File(activeDatabasePath).readAsBytes();

      final result2 = await createService().recover();
      expect(
        result2.transactions.single.outcome,
        DatabaseRestoreStartupRecoveryOutcome.validatedExistingDatabase,
      );
      expect(publishedRevisionCount(fixture.directory), revisionsAfterRecovery);
      expect(await File(activeDatabasePath).readAsBytes(), bytesAfterRecovery);
      final journalAfterSecond = await fixture.service
          .loadLatestPublishedJournal(
            transactionId: _transactionId,
            expectedActiveDatabasePath: activeDatabasePath,
            expectedTransactionDirectory: fixture.directory.path,
          );
      expect(journalAfterSecond, isNotNull);
      expect(journalAfterSecond!.phase, journalAfterRecovery.phase);
      expect(journalAfterSecond.revision, journalAfterRecovery.revision);
      expect(
        journalAfterSecond.completedRestorationOperations,
        journalAfterRecovery.completedRestorationOperations,
      );
    },
  );

  test(
    'does not record restoration completion before validation succeeds',
    () async {
      final fixture = await createUnresolvedFixture();
      final service = DatabaseRestoreStartupRecoveryService(
        activeDatabasePath: activeDatabasePath,
        backupService: backupService,
        fileOperations: _CorruptingActiveCopyOperations(activeDatabasePath),
      );

      await expectLater(service.recover(), throwsA(isA<StateError>()));

      final journal = await fixture.service.loadLatestPublishedJournal(
        transactionId: _transactionId,
        expectedActiveDatabasePath: activeDatabasePath,
        expectedTransactionDirectory: fixture.directory.path,
      );
      expect(
        journal!.completedOperations.map((item) => item.operation),
        isNot(
          contains(DatabaseRestoreJournalOperation.restoreOriginalDatabase),
        ),
      );
      expect(
        journal.completedRestorationOperations,
        isNot(
          contains(DatabaseRestoreJournalOperation.restoreOriginalDatabase),
        ),
      );
      expect(
        journal.pendingOperation != null ||
            journal.unresolvedOperations.isNotEmpty,
        isTrue,
      );
    },
  );
}

class _SymbolicLinkJournalOperations
    extends IoDatabaseRestoreJournalFileOperations {
  const _SymbolicLinkJournalOperations(this.linkPath);

  final String linkPath;

  @override
  Future<FileSystemEntityType> type(String path) async =>
      p.equals(path, linkPath) ? FileSystemEntityType.link : super.type(path);
}

class _FailingJournalWriteOperations
    extends IoDatabaseRestoreJournalFileOperations {
  const _FailingJournalWriteOperations();

  @override
  Future<void> writeAndFlush(String path, String contents) async {
    throw FileSystemException('Journal persistence failed.', path);
  }
}

/// Makes filesystem evidence appear complete while the restored active file is
/// deliberately corrupt, so post-restore validation must reject completion.

/// Fails when copying the main DB to the active path (simulates interruption
/// after sidecar physical copy but before main DB restoration is finalized).
class _FailOnCopyToActiveOperations extends IoDatabaseRestoreFileOperations {
  const _FailOnCopyToActiveOperations(this.activePath);

  final String activePath;

  @override
  Future<void> copyFile(String sourcePath, String destinationPath) async {
    if (p.equals(destinationPath, activePath)) {
      throw const FileSystemException('Injected copy failure.', null);
    }
    await super.copyFile(sourcePath, destinationPath);
  }
}

class _CorruptingActiveCopyOperations extends IoDatabaseRestoreFileOperations {
  const _CorruptingActiveCopyOperations(this.activePath);

  final String activePath;

  @override
  Future<void> copyFile(String sourcePath, String destinationPath) async {
    if (p.equals(destinationPath, activePath)) {
      await File(destinationPath).writeAsString('corrupt', flush: true);
      return;
    }
    await super.copyFile(sourcePath, destinationPath);
  }

  @override
  Future<bool> filesMatch(String firstPath, String secondPath) async {
    if (p.equals(firstPath, activePath) || p.equals(secondPath, activePath)) {
      return true;
    }
    return super.filesMatch(firstPath, secondPath);
  }
}

Future<void> _createDatabase(File file, {String? marker}) async {
  final database = await AppDatabase.open(path: file.path);
  try {
    await database.ensureInitialCurrency();
    if (marker != null) {
      await database.customStatement(
        'CREATE TABLE restore_marker (value TEXT NOT NULL)',
      );
      await database.customStatement(
        'INSERT INTO restore_marker (value) VALUES (?)',
        [marker],
      );
    }
  } finally {
    await database.close();
  }
}

Future<File> _createBackup(
  File databaseFile,
  Directory destinationDirectory,
  String name,
) async {
  final database = await AppDatabase.open(path: databaseFile.path);
  try {
    final service = FullDatabaseBackupService(
      database: database,
      sourceDatabasePath: databaseFile.path,
    );
    return await service.createBackup(
      destinationDirectory: destinationDirectory,
      destinationFile: File(p.join(destinationDirectory.path, name)),
      now: DateTime.parse(_fixedTime),
    );
  } finally {
    await database.close();
  }
}
