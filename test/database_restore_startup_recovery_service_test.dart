import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/services/database_restore_journal_service.dart';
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

    final referencePath = p.join(temporaryDirectory.path, 'reference.sqlite');
    await _createDatabase(File(referencePath));
    referenceDatabase = await AppDatabase.open(path: referencePath);
    backupService = FullDatabaseBackupService(
      database: referenceDatabase,
      sourceDatabasePath: referencePath,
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

  DatabaseRestoreStartupRecoveryService createService() =>
      DatabaseRestoreStartupRecoveryService(
        activeDatabasePath: activeDatabasePath,
        backupService: backupService,
      );

  Future<_JournalFixture> createFixture({
    String transactionId = _transactionId,
  }) async {
    final counter = transactionDirectoryCounter++;
    final directory = Directory(
      p.join(
        temporaryDirectory.path,
        '.arqamy-restore-${DateTime.parse(_fixedTime).microsecondsSinceEpoch + counter}',
      ),
    );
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
      now: DateTime.parse(_fixedTime),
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

  Future<_JournalFixture> createCompletedFixture() async {
    final fixture = await createFixture();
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
    await fixture.transaction.transition(DatabaseRestoreJournalPhase.completed);
    return fixture;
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
