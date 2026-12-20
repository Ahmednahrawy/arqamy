import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/services/database_restore_journal_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _transactionId = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  late Directory temporaryDirectory;
  late Directory transactionDirectory;
  late DatabaseRestoreJournalService service;
  late String activeDatabasePath;
  late String selectedBackupPath;
  late String stagingDirectoryPath;
  late String stagedCandidatePath;
  late String stagedManifestPath;
  const journalPrefix = 'database-restore-journal-$_transactionId-';

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'arqamy_restore_journal_test_',
    );
    transactionDirectory = Directory(
      p.join(temporaryDirectory.path, 'transaction'),
    );
    activeDatabasePath = p.join(temporaryDirectory.path, 'active.sqlite');
    selectedBackupPath = p.join(
      temporaryDirectory.path,
      'external-backups',
      'selected.sqlite',
    );
    stagingDirectoryPath = p.join(
      transactionDirectory.path,
      '.arqamy-restore-test',
    );
    stagedCandidatePath = p.join(stagingDirectoryPath, 'selected.sqlite');
    stagedManifestPath = p.join(stagingDirectoryPath, 'selected.json');
    service = DatabaseRestoreJournalService(
      transactionDirectory: transactionDirectory,
    );
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  Future<DatabaseRestoreJournal> createInitial({
    String? transactionId,
    String? selectedBackup,
    DatabaseRestoreJournalFileOperations? fileOperations,
  }) async {
    if (fileOperations != null) {
      service = DatabaseRestoreJournalService(
        transactionDirectory: transactionDirectory,
        fileOperations: fileOperations,
      );
    }
    return service.createInitialJournal(
      activeDatabasePath: activeDatabasePath,
      selectedBackupPath: selectedBackup ?? selectedBackupPath,
      transactionId: transactionId ?? _transactionId,
      stagingDirectoryPath: stagingDirectoryPath,
      stagedCandidatePath: stagedCandidatePath,
      stagedManifestPath: stagedManifestPath,
      now: DateTime.utc(2027, 1, 2),
    );
  }

  Future<DatabaseRestoreJournal?> loadLatest({
    String? transactionId,
    String? expectedActivePath,
    String? expectedTransactionDirectory,
  }) => service.loadLatestPublishedJournal(
    transactionId: transactionId ?? _transactionId,
    expectedActiveDatabasePath: expectedActivePath ?? activeDatabasePath,
    expectedTransactionDirectory:
        expectedTransactionDirectory ?? transactionDirectory.path,
  );

  Future<void> expectJournalError(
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

  String publishedPath(int revision, String nonce) => p.join(
    transactionDirectory.path,
    'database-restore-journal-$_transactionId-r'
    '${revision.toString().padLeft(12, '0')}-$nonce.json',
  );

  Future<File> journalFile(int revision) async {
    final matches = await transactionDirectory
        .list(followLinks: false)
        .where(
          (entity) => p
              .basename(entity.path)
              .startsWith(
                'database-restore-journal-$_transactionId-r'
                '${revision.toString().padLeft(12, '0')}-',
              ),
        )
        .toList();
    return File(matches.single.path);
  }

  Future<DatabaseRestoreJournal> journalInRollback({
    List<String> recordedSidecars = const [],
  }) async {
    var journal = await createInitial();
    for (final suffix in recordedSidecars) {
      final pending = await service.recordPendingOperation(
        journal,
        DatabaseRestoreJournalPendingOperation(
          operation: switch (suffix) {
            '-journal' =>
              DatabaseRestoreJournalOperation.preserveJournalSidecar,
            '-wal' => DatabaseRestoreJournalOperation.preserveWalSidecar,
            '-shm' => DatabaseRestoreJournalOperation.preserveShmSidecar,
            _ => throw ArgumentError.value(suffix, 'suffix'),
          },
          mutationKind: DatabaseRestoreJournalMutationKind.rename,
          sourcePath: '$activeDatabasePath$suffix',
          destinationPath: p.join(
            transactionDirectory.path,
            'preserved${suffix.replaceAll('-', '_')}',
          ),
        ),
      );
      journal = await service.completePendingOperation(pending);
    }

    final rollbackPath = p.join(transactionDirectory.path, 'rollback.sqlite');
    final pendingDatabasePreservation = await service.recordPendingOperation(
      journal,
      DatabaseRestoreJournalPendingOperation(
        operation: DatabaseRestoreJournalOperation.preserveOriginalDatabase,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: activeDatabasePath,
        destinationPath: rollbackPath,
      ),
    );
    journal = await service.completePendingOperation(
      pendingDatabasePreservation,
    );
    return service.transitionPhase(
      journal,
      DatabaseRestoreJournalPhase.rollingBack,
    );
  }

  Future<DatabaseRestoreJournal> restoreOriginalDatabase(
    DatabaseRestoreJournal journal,
  ) async {
    final pending = await service.recordPendingOperation(
      journal,
      DatabaseRestoreJournalPendingOperation(
        operation: DatabaseRestoreJournalOperation.restoreOriginalDatabase,
        mutationKind: DatabaseRestoreJournalMutationKind.copy,
        sourcePath: journal.originalRollbackDatabasePath!,
        destinationPath: activeDatabasePath,
      ),
    );
    return service.completePendingOperation(pending);
  }

  Future<DatabaseRestoreJournal> restoreSidecar(
    DatabaseRestoreJournal journal,
    String suffix,
  ) async {
    final sidecar = journal.originalSidecars.singleWhere(
      (item) => item.originalPath == '$activeDatabasePath$suffix',
    );
    final operation = switch (suffix) {
      '-journal' => DatabaseRestoreJournalOperation.restoreJournalSidecar,
      '-wal' => DatabaseRestoreJournalOperation.restoreWalSidecar,
      '-shm' => DatabaseRestoreJournalOperation.restoreShmSidecar,
      _ => throw ArgumentError.value(suffix, 'suffix'),
    };
    final pending = await service.recordPendingOperation(
      journal,
      DatabaseRestoreJournalPendingOperation(
        operation: operation,
        mutationKind: DatabaseRestoreJournalMutationKind.copy,
        sourcePath: sidecar.preservedPath,
        destinationPath: sidecar.originalPath,
      ),
    );
    return service.completePendingOperation(pending);
  }

  test('creates and persists an initial journal revision', () async {
    final journal = await createInitial();
    final discovery = await service.listPublishedRevisions(
      transactionId: _transactionId,
    );

    expect(journal.revision, 1);
    expect(journal.phase, DatabaseRestoreJournalPhase.prepared);
    expect(discovery.publishedRevisions, hasLength(1));
    expect(discovery.publishedRevisions.single.file.existsSync(), isTrue);
    expect(
      p.basename(discovery.publishedRevisions.single.file.path),
      matches(RegExp(r'-r000000000001-[0-9a-f]{32}\.json$')),
    );
  });

  test('loads the persisted journal', () async {
    final initial = await createInitial();
    final loaded = await loadLatest();

    expect(loaded?.toJson(), initial.toJson());
  });

  test('migrates version-one journals without restoration history', () async {
    final initial = await createInitial();
    final versionOne = initial.toJson()
      ..['formatVersion'] = 1
      ..remove('completedRestorationOperations');

    final migrated = DatabaseRestoreJournal.fromJson(versionOne);
    expect(migrated.formatVersion, 4);
    expect(migrated.completedRestorationOperations, isEmpty);
  });

  test('rejects a persisted v1 journal in originalRestored state', () async {
    final initial = await createInitial();
    final legacy = initial.toJson()
      ..['formatVersion'] = 1
      ..['phase'] = DatabaseRestoreJournalPhase.originalRestored.name
      ..remove('completedRestorationOperations');
    await (await journalFile(
      initial.revision,
    )).writeAsString(jsonEncode(legacy), flush: true);

    await expectJournalError(
      loadLatest(),
      DatabaseRestoreJournalErrorCode.malformedJournal,
    );
  });

  test('distinguishes no published journal from a persisted one', () async {
    expect(await loadLatest(), isNull);
    final discovery = await service.listPublishedRevisions(
      transactionId: _transactionId,
    );
    expect(discovery.publishedRevisions, isEmpty);
    expect(discovery.incompleteTemporaryFiles, isEmpty);
    expect(discovery.claimFiles, isEmpty);
    expect(discovery.suspiciousArtifacts, isEmpty);
  });

  test(
    'persists complete increasing revisions and selects the newest',
    () async {
      final initial = await createInitial();
      final preserving = await service.transitionPhase(
        initial,
        DatabaseRestoreJournalPhase.preservingOriginal,
      );
      final preserved = await service.transitionPhase(
        preserving,
        DatabaseRestoreJournalPhase.originalPreserved,
      );
      final loaded = await loadLatest();

      expect(preserving.revision, 2);
      expect(preserved.revision, 3);
      expect(loaded?.revision, 3);
      expect(loaded?.phase, DatabaseRestoreJournalPhase.originalPreserved);
      expect(
        (await service.listPublishedRevisions(
          transactionId: _transactionId,
        )).publishedRevisions.map((item) => item.revision),
        [1, 2, 3],
      );
    },
  );

  test('rejects malformed JSON in the newest published revision', () async {
    await createInitial();
    await File(
      publishedPath(2, 'f' * 32),
    ).writeAsString('{invalid', flush: true);

    await expectJournalError(
      loadLatest(),
      DatabaseRestoreJournalErrorCode.corruptPublishedRevision,
    );
  });

  test('rejects a published journal with a missing required field', () async {
    final journal = await createInitial();
    final map = journal.toJson()..remove('safetyBackupPath');
    await (await journalFile(1)).writeAsString(jsonEncode(map), flush: true);

    await expectJournalError(
      loadLatest(),
      DatabaseRestoreJournalErrorCode.missingRequiredField,
    );
  });

  test('rejects an unsupported format version', () async {
    final journal = await createInitial();
    final map = journal.toJson()..['formatVersion'] = 99;
    await (await journalFile(1)).writeAsString(jsonEncode(map), flush: true);

    await expectJournalError(
      loadLatest(),
      DatabaseRestoreJournalErrorCode.unsupportedFormatVersion,
    );
  });

  test('rejects an invalid transaction ID', () async {
    await expectJournalError(
      createInitial(transactionId: '../invalid'),
      DatabaseRestoreJournalErrorCode.invalidTransactionId,
    );
  });

  test('rejects invalid phase and pending-operation values', () async {
    final journal = await createInitial();
    final invalidPhase = journal.toJson()..['phase'] = 'unknown';
    await (await journalFile(
      1,
    )).writeAsString(jsonEncode(invalidPhase), flush: true);
    await expectJournalError(
      loadLatest(),
      DatabaseRestoreJournalErrorCode.invalidPhase,
    );

    final invalidOperation = journal.toJson()
      ..['pendingOperation'] = {
        'operation': 'unknown',
        'sourcePath': activeDatabasePath,
        'destinationPath': stagedCandidatePath,
      };
    await (await journalFile(
      1,
    )).writeAsString(jsonEncode(invalidOperation), flush: true);
    await expectJournalError(
      loadLatest(),
      DatabaseRestoreJournalErrorCode.invalidOperation,
    );
  });

  test('rejects malformed field types', () async {
    final journal = await createInitial();
    final map = journal.toJson()..['revision'] = 'one';
    await (await journalFile(1)).writeAsString(jsonEncode(map), flush: true);

    await expectJournalError(
      loadLatest(),
      DatabaseRestoreJournalErrorCode.malformedJournal,
    );
  });

  test('rejects path traversal in generated transaction artifacts', () async {
    final journal = await createInitial();
    final traversing = journal.copyWith(
      stagedCandidatePath: p.join(stagingDirectoryPath, '..', 'outside.sqlite'),
    );

    await expectJournalError(
      service.validateJournal(
        traversing,
        expectedActiveDatabasePath: activeDatabasePath,
        expectedTransactionDirectory: transactionDirectory.path,
      ),
      DatabaseRestoreJournalErrorCode.invalidPaths,
    );
  });

  test(
    'rejects generated artifact paths outside the transaction directory',
    () async {
      final journal = await createInitial();
      final invalid = journal.copyWith(
        safetyBackupPath: p.join(temporaryDirectory.path, 'safety.sqlite'),
      );

      await expectJournalError(
        service.validateJournal(
          invalid,
          expectedActiveDatabasePath: activeDatabasePath,
          expectedTransactionDirectory: transactionDirectory.path,
        ),
        DatabaseRestoreJournalErrorCode.invalidPaths,
      );
    },
  );

  test(
    'accepts a selected backup path outside the transaction directory',
    () async {
      final journal = await createInitial();

      await service.validateJournal(
        journal,
        expectedActiveDatabasePath: activeDatabasePath,
        expectedTransactionDirectory: transactionDirectory.path,
      );
      expect(journal.selectedBackupPath, selectedBackupPath);
    },
  );

  test(
    'rejects conflicting published files with the same revision number',
    () async {
      final journal = await createInitial();
      await File(
        publishedPath(1, 'e' * 32),
      ).writeAsString(jsonEncode(journal.toJson()), flush: true);

      await expectJournalError(
        loadLatest(),
        DatabaseRestoreJournalErrorCode.conflictingRevisions,
      );
    },
  );

  test('classifies a malformed revision number as suspicious', () async {
    await createInitial();
    final artifact = File(
      p.join(
        transactionDirectory.path,
        '${journalPrefix}r00000000000x-${'a' * 32}.json',
      ),
    );
    await artifact.writeAsString('damaged', flush: true);

    final discovery = await service.listPublishedRevisions(
      transactionId: _transactionId,
    );
    expect(discovery.suspiciousArtifacts, contains(artifact.path));
    await expectJournalError(
      loadLatest(),
      DatabaseRestoreJournalErrorCode.suspiciousArtifacts,
    );
  });

  test('classifies a malformed nonce as suspicious', () async {
    await createInitial();
    final artifact = File(
      p.join(
        transactionDirectory.path,
        '${journalPrefix}r000000000002-not-a-nonce.json',
      ),
    );
    await artifact.writeAsString('damaged', flush: true);

    final discovery = await service.listPublishedRevisions(
      transactionId: _transactionId,
    );
    expect(discovery.suspiciousArtifacts, contains(artifact.path));
    await expectJournalError(
      loadLatest(),
      DatabaseRestoreJournalErrorCode.suspiciousArtifacts,
    );
  });

  test('classifies an unexpected journal extension as suspicious', () async {
    await createInitial();
    final artifact = File(
      p.join(
        transactionDirectory.path,
        '${journalPrefix}r000000000002-${'b' * 32}.bak',
      ),
    );
    await artifact.writeAsString('damaged', flush: true);

    final discovery = await service.listPublishedRevisions(
      transactionId: _transactionId,
    );
    expect(discovery.suspiciousArtifacts, contains(artifact.path));
    await expectJournalError(
      loadLatest(),
      DatabaseRestoreJournalErrorCode.suspiciousArtifacts,
    );
  });

  test(
    'does not fall back past malformed published-looking artifacts',
    () async {
      await createInitial();
      final malformed = File(
        p.join(
          transactionDirectory.path,
          '${journalPrefix}r000000000002-${'c' * 31}.json',
        ),
      );
      await malformed.writeAsString('damaged', flush: true);

      await expectJournalError(
        loadLatest(),
        DatabaseRestoreJournalErrorCode.suspiciousArtifacts,
      );
      final discovery = await service.listPublishedRevisions(
        transactionId: _transactionId,
      );
      expect(discovery.publishedRevisions, hasLength(1));
      expect(discovery.suspiciousArtifacts, contains(malformed.path));
    },
  );

  test(
    'does not fall back when the newest published revision is corrupt',
    () async {
      final initial = await createInitial();
      final next = await service.transitionPhase(
        initial,
        DatabaseRestoreJournalPhase.preservingOriginal,
      );
      await (await journalFile(
        next.revision,
      )).writeAsString('{bad', flush: true);

      await expectJournalError(
        loadLatest(),
        DatabaseRestoreJournalErrorCode.corruptPublishedRevision,
      );
    },
  );

  test(
    'ignores and reports incomplete temporary files during discovery',
    () async {
      await createInitial();
      final incomplete = File(
        p.join(
          transactionDirectory.path,
          'database-restore-journal-$_transactionId-r000000000002-'
          '${'a' * 32}.tmp',
        ),
      );
      await incomplete.writeAsString('partial', flush: true);

      final discovery = await service.listPublishedRevisions(
        transactionId: _transactionId,
      );

      expect(discovery.publishedRevisions, hasLength(1));
      expect(discovery.incompleteTemporaryFiles, contains(incomplete.path));
      expect((await loadLatest())?.revision, 1);
    },
  );

  test('classifies valid temporary and claim files separately', () async {
    await transactionDirectory.create(recursive: true);
    final temporary = File(
      p.join(
        transactionDirectory.path,
        '${journalPrefix}r000000000001-${'d' * 32}.tmp',
      ),
    );
    final claim = File(
      p.join(transactionDirectory.path, '${journalPrefix}r000000000002.claim'),
    );
    await temporary.writeAsString('partial', flush: true);
    await claim.create(exclusive: true);

    final discovery = await service.listPublishedRevisions(
      transactionId: _transactionId,
    );
    expect(discovery.publishedRevisions, isEmpty);
    expect(discovery.incompleteTemporaryFiles, [temporary.path]);
    expect(discovery.claimFiles, [claim.path]);
    expect(discovery.suspiciousArtifacts, isEmpty);
    await expectJournalError(
      loadLatest(),
      DatabaseRestoreJournalErrorCode.incompletePublication,
    );
  });

  test('does not follow a symbolic-link journal artifact', () async {
    await createInitial();
    final journalPath = (await service.listPublishedRevisions(
      transactionId: _transactionId,
    )).publishedRevisions.single.file.path;
    service = DatabaseRestoreJournalService(
      transactionDirectory: transactionDirectory,
      fileOperations: _SymbolicLinkOperations(journalPath),
    );

    final discovery = await service.listPublishedRevisions(
      transactionId: _transactionId,
    );
    expect(discovery.suspiciousArtifacts, [journalPath]);
    await expectJournalError(
      loadLatest(),
      DatabaseRestoreJournalErrorCode.suspiciousArtifacts,
    );
  });

  test(
    'propagates a write failure and reports its partial temporary file',
    () async {
      final operations = _FailingWriteOperations();
      service = DatabaseRestoreJournalService(
        transactionDirectory: transactionDirectory,
        fileOperations: operations,
      );

      await expectLater(createInitial(), throwsA(isA<FileSystemException>()));
      final discovery = await service.listPublishedRevisions(
        transactionId: _transactionId,
      );

      expect(discovery.publishedRevisions, isEmpty);
      expect(discovery.incompleteTemporaryFiles, hasLength(1));
    },
  );

  test('preserves the prior revision when publication rename fails', () async {
    final operations = _FailingRenameOperations();
    final initial = await createInitial(fileOperations: operations);
    operations.failNextRename = true;

    await expectLater(
      service.transitionPhase(
        initial,
        DatabaseRestoreJournalPhase.preservingOriginal,
      ),
      throwsA(isA<FileSystemException>()),
    );

    expect((await loadLatest())?.revision, 1);
    final discovery = await service.listPublishedRevisions(
      transactionId: _transactionId,
    );
    expect(discovery.publishedRevisions, hasLength(1));
    expect(discovery.incompleteTemporaryFiles, hasLength(1));
  });

  test('propagates filesystem read failures', () async {
    final operations = _FailingReadOperations();
    await createInitial(fileOperations: operations);
    operations.failReads = true;

    await expectLater(loadLatest(), throwsA(isA<FileSystemException>()));
  });

  test(
    'rejects invalid phase transitions without persisting a revision',
    () async {
      final initial = await createInitial();

      await expectJournalError(
        service.transitionPhase(
          initial,
          DatabaseRestoreJournalPhase.candidateValidated,
        ),
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
      );
      expect((await loadLatest())?.revision, 1);
    },
  );

  test('persists pending operation intent and completion separately', () async {
    final initial = await createInitial();
    final rollbackPath = p.join(transactionDirectory.path, 'rollback.sqlite');
    final pending = await service.recordPendingOperation(
      initial,
      DatabaseRestoreJournalPendingOperation(
        operation: DatabaseRestoreJournalOperation.preserveOriginalDatabase,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: activeDatabasePath,
        destinationPath: rollbackPath,
      ),
    );

    expect(pending.revision, 2);
    expect(pending.phase, DatabaseRestoreJournalPhase.preservingOriginal);
    expect(pending.pendingOperation, isNotNull);
    expect((await loadLatest())?.pendingOperation, isNotNull);

    final completed = await service.completePendingOperation(pending);
    expect(completed.revision, 3);
    expect(completed.phase, DatabaseRestoreJournalPhase.originalPreserved);
    expect(completed.pendingOperation, isNull);
    expect(completed.originalRollbackDatabasePath, rollbackPath);
    expect((await loadLatest())?.pendingOperation, isNull);
  });

  test('retains pending intent when an operation is marked failed', () async {
    final initial = await createInitial();
    final pending = await service.recordPendingOperation(
      initial,
      DatabaseRestoreJournalPendingOperation(
        operation: DatabaseRestoreJournalOperation.stageCandidateFile,
        sourcePath: selectedBackupPath,
        destinationPath: stagedCandidatePath,
      ),
    );
    final failed = await service.transitionPhase(
      pending,
      DatabaseRestoreJournalPhase.failed,
    );

    expect(failed.phase, DatabaseRestoreJournalPhase.failed);
    expect(failed.pendingOperation, isNotNull);
    expect((await loadLatest())?.pendingOperation, isNotNull);
    await expectJournalError(
      service.completePendingOperation(failed),
      DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
    );
  });

  test(
    'restores the original database before transitioning out of rollback',
    () async {
      final journal = await journalInRollback();
      final pendingRevision = await service.recordPendingOperation(
        journal,
        DatabaseRestoreJournalPendingOperation(
          operation: DatabaseRestoreJournalOperation.restoreOriginalDatabase,
          mutationKind: DatabaseRestoreJournalMutationKind.copy,
          sourcePath: journal.originalRollbackDatabasePath!,
          destinationPath: activeDatabasePath,
        ),
      );
      expect(pendingRevision.revision, journal.revision + 1);
      expect(pendingRevision.phase, DatabaseRestoreJournalPhase.rollingBack);
      expect(
        pendingRevision.pendingOperation?.operation,
        DatabaseRestoreJournalOperation.restoreOriginalDatabase,
      );

      final completedRevision = await service.completePendingOperation(
        pendingRevision,
      );
      expect(completedRevision.revision, pendingRevision.revision + 1);
      expect(completedRevision.phase, DatabaseRestoreJournalPhase.rollingBack);
      expect(completedRevision.pendingOperation, isNull);
      expect(completedRevision.completedRestorationOperations, [
        DatabaseRestoreJournalOperation.restoreOriginalDatabase,
      ]);

      final restored = await service.transitionPhase(
        completedRevision,
        DatabaseRestoreJournalPhase.originalRestored,
      );
      expect(restored.phase, DatabaseRestoreJournalPhase.originalRestored);
      expect(
        (await loadLatest())?.phase,
        DatabaseRestoreJournalPhase.originalRestored,
      );
    },
  );

  test(
    'records intent and completion revisions for database and all sidecars',
    () async {
      var journal = await journalInRollback(
        recordedSidecars: ['-journal', '-wal', '-shm'],
      );
      final operations = <String, DatabaseRestoreJournalOperation>{
        '-journal': DatabaseRestoreJournalOperation.restoreJournalSidecar,
        '-wal': DatabaseRestoreJournalOperation.restoreWalSidecar,
        '-shm': DatabaseRestoreJournalOperation.restoreShmSidecar,
      };

      Future<DatabaseRestoreJournal> checkIntentAndCompletion(
        DatabaseRestoreJournal current,
        DatabaseRestoreJournalOperation operation,
        String sourcePath,
        String destinationPath,
      ) async {
        final pending = await service.recordPendingOperation(
          current,
          DatabaseRestoreJournalPendingOperation(
            operation: operation,
            mutationKind: DatabaseRestoreJournalMutationKind.copy,
            sourcePath: sourcePath,
            destinationPath: destinationPath,
          ),
        );
        expect(pending.revision, current.revision + 1);
        expect(pending.pendingOperation?.operation, operation);
        expect(pending.phase, DatabaseRestoreJournalPhase.rollingBack);

        final completed = await service.completePendingOperation(pending);
        expect(completed.revision, pending.revision + 1);
        expect(completed.pendingOperation, isNull);
        expect(completed.phase, DatabaseRestoreJournalPhase.rollingBack);
        expect(completed.completedRestorationOperations, contains(operation));
        return completed;
      }

      journal = await checkIntentAndCompletion(
        journal,
        DatabaseRestoreJournalOperation.restoreOriginalDatabase,
        journal.originalRollbackDatabasePath!,
        activeDatabasePath,
      );
      for (final suffix in ['-journal', '-wal', '-shm']) {
        final sidecar = journal.originalSidecars.singleWhere(
          (item) => item.originalPath == '$activeDatabasePath$suffix',
        );
        journal = await checkIntentAndCompletion(
          journal,
          operations[suffix]!,
          sidecar.preservedPath,
          sidecar.originalPath,
        );
      }

      final finalRevision = await service.transitionPhase(
        journal,
        DatabaseRestoreJournalPhase.originalRestored,
      );
      expect(finalRevision.revision, journal.revision + 1);
      expect(finalRevision.phase, DatabaseRestoreJournalPhase.originalRestored);
    },
  );

  test('only requires sidecars recorded in the journal', () async {
    var journal = await journalInRollback(recordedSidecars: ['-wal']);
    journal = await restoreOriginalDatabase(journal);
    journal = await restoreSidecar(journal, '-wal');

    expect(journal.completedRestorationOperations, [
      DatabaseRestoreJournalOperation.restoreOriginalDatabase,
      DatabaseRestoreJournalOperation.restoreWalSidecar,
    ]);
    final restored = await service.transitionPhase(
      journal,
      DatabaseRestoreJournalPhase.originalRestored,
    );
    expect(restored.phase, DatabaseRestoreJournalPhase.originalRestored);
  });

  test(
    'rejects originalRestored while database or recorded sidecars remain',
    () async {
      var journal = await journalInRollback(recordedSidecars: ['-journal']);
      await expectJournalError(
        service.transitionPhase(
          journal,
          DatabaseRestoreJournalPhase.originalRestored,
        ),
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
      );

      journal = await restoreOriginalDatabase(journal);
      await expectJournalError(
        service.transitionPhase(
          journal,
          DatabaseRestoreJournalPhase.originalRestored,
        ),
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
      );
    },
  );

  test('records each original SQLite sidecar movement', () async {
    var journal = await createInitial();
    final sidecars = <String, (DatabaseRestoreJournalOperation, String)>{
      '-journal': (
        DatabaseRestoreJournalOperation.preserveJournalSidecar,
        'journal',
      ),
      '-wal': (DatabaseRestoreJournalOperation.preserveWalSidecar, 'wal'),
      '-shm': (DatabaseRestoreJournalOperation.preserveShmSidecar, 'shm'),
    };

    for (final entry in sidecars.entries) {
      final source = '$activeDatabasePath${entry.key}';
      final destination = p.join(transactionDirectory.path, entry.value.$2);
      journal = await service.recordPendingOperation(
        journal,
        DatabaseRestoreJournalPendingOperation(
          operation: entry.value.$1,
          mutationKind: DatabaseRestoreJournalMutationKind.rename,
          sourcePath: source,
          destinationPath: destination,
        ),
      );
      journal = await service.completePendingOperation(journal);
    }

    expect(journal.originalSidecars, hasLength(3));
    expect(journal.originalSidecars.map((item) => item.preservedPath), [
      p.join(transactionDirectory.path, 'journal'),
      p.join(transactionDirectory.path, 'wal'),
      p.join(transactionDirectory.path, 'shm'),
    ]);
  });

  test(
    'rejects a load using a different expected active database path',
    () async {
      await createInitial();

      await expectJournalError(
        loadLatest(
          expectedActivePath: p.join(temporaryDirectory.path, 'other'),
        ),
        DatabaseRestoreJournalErrorCode.invalidPaths,
      );
    },
  );

  test('compares Windows paths without case sensitivity', () async {
    final journal = await createInitial();

    await service.validateJournal(
      journal,
      expectedActiveDatabasePath: activeDatabasePath.toUpperCase(),
      expectedTransactionDirectory: transactionDirectory.path.toUpperCase(),
    );
  }, skip: !Platform.isWindows);

  Future<DatabaseRestoreJournal> completionReadyJournal() async {
    var journal = await createInitial();
    final safetyBackupPath = p.join(transactionDirectory.path, 'safety.sqlite');
    final safetyPending = await service.recordPendingOperation(
      journal,
      DatabaseRestoreJournalPendingOperation(
        operationId: 'safety-backup',
        operation: DatabaseRestoreJournalOperation.createSafetyBackup,
        mutationKind: DatabaseRestoreJournalMutationKind.create,
        sourcePath: activeDatabasePath,
        destinationPath: safetyBackupPath,
      ),
    );
    journal = await service.recordSafetyBackupVerified(
      safetyPending,
      evidence: const DatabaseRestoreJournalOperationEvidence(
        sourceExists: true,
        destinationExists: true,
        destinationManifestExists: true,
        safetyBackupVerified: true,
      ),
    );
    journal = await service.completePendingOperation(journal);
    journal = await service.transitionPhase(
      journal,
      DatabaseRestoreJournalPhase.aborted,
    );
    final publishPending = await service.recordPendingOperation(
      journal,
      DatabaseRestoreJournalPendingOperation(
        operationId: 'publish-session',
        operation: DatabaseRestoreJournalOperation.publishRecoverySession,
        mutationKind: DatabaseRestoreJournalMutationKind.publish,
        sourcePath: activeDatabasePath,
        destinationPath: activeDatabasePath,
      ),
    );
    return service.completePendingOperation(publishPending);
  }

  test('rejects terminal transitions while an operation is pending', () async {
    final ready = await completionReadyJournal();
    final pending = ready.copyWith(
      phase: DatabaseRestoreJournalPhase.aborted,
      pendingOperation: DatabaseRestoreJournalPendingOperation(
        operationId: 'pending-publish',
        operation: DatabaseRestoreJournalOperation.publishRecoverySession,
        mutationKind: DatabaseRestoreJournalMutationKind.publish,
        sourcePath: activeDatabasePath,
        destinationPath: activeDatabasePath,
      ),
    );

    await expectJournalError(
      service.transitionPhase(
        pending,
        DatabaseRestoreJournalPhase.sessionPublished,
      ),
      DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
    );
  });

  test('rejects terminal transitions with unresolved operations', () async {
    final ready = await completionReadyJournal();
    final unresolved = ready.copyWith(
      phase: DatabaseRestoreJournalPhase.aborted,
      unresolvedOperations: [
        DatabaseRestoreJournalPendingOperation(
          operationId: 'uncertain-publish',
          operation: DatabaseRestoreJournalOperation.publishRecoverySession,
          mutationKind: DatabaseRestoreJournalMutationKind.publish,
          sourcePath: activeDatabasePath,
          destinationPath: activeDatabasePath,
        ),
      ],
    );

    await expectJournalError(
      service.transitionPhase(
        unresolved,
        DatabaseRestoreJournalPhase.sessionPublished,
      ),
      DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
    );
  });

  test(
    'rejects terminal transitions without a verified safety backup',
    () async {
      final ready = await completionReadyJournal();
      final journal = ready.copyWith(
        phase: DatabaseRestoreJournalPhase.originalRestored,
        safetyBackupPath: null,
        safetyBackupVerified: false,
        completedOperations: ready.completedOperations
            .where(
              (operation) =>
                  operation.operation !=
                  DatabaseRestoreJournalOperation.createSafetyBackup,
            )
            .toList(),
      );

      await expectJournalError(
        service.transitionPhase(
          journal,
          DatabaseRestoreJournalPhase.sessionPublished,
        ),
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
      );
    },
  );

  test(
    'rejects terminal transitions with unreconciled candidate sidecars',
    () async {
      final journal = (await completionReadyJournal()).copyWith(
        phase: DatabaseRestoreJournalPhase.originalRestored,
        candidateSidecars: [
          DatabaseRestoreJournalSidecar(
            originalPath: '$activeDatabasePath-journal',
            preservedPath: p.join(
              transactionDirectory.path,
              'unreconciled-candidate-journal',
            ),
          ),
        ],
      );

      await expectJournalError(
        service.transitionPhase(
          journal,
          DatabaseRestoreJournalPhase.sessionPublished,
        ),
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
      );
    },
  );

  test(
    'rejects terminal transitions with unreconciled original sidecars',
    () async {
      final journal = (await completionReadyJournal()).copyWith(
        phase: DatabaseRestoreJournalPhase.originalRestored,
        originalRollbackDatabasePath: p.join(
          transactionDirectory.path,
          'rollback.sqlite',
        ),
        originalSidecars: [
          DatabaseRestoreJournalSidecar(
            originalPath: '$activeDatabasePath-journal',
            preservedPath: p.join(
              transactionDirectory.path,
              'unreconciled-original-journal',
            ),
          ),
        ],
        completedRestorationOperations: const [
          DatabaseRestoreJournalOperation.restoreOriginalDatabase,
        ],
      );

      await expectJournalError(
        service.transitionPhase(
          journal,
          DatabaseRestoreJournalPhase.sessionPublished,
        ),
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
      );
    },
  );

  test(
    'classifies evidence and persists uncertain operations for reconciliation',
    () async {
      const operationId = 'op-copy-evidence';
      final operation = DatabaseRestoreJournalPendingOperation(
        operationId: operationId,
        operation: DatabaseRestoreJournalOperation.stageCandidateFile,
        mutationKind: DatabaseRestoreJournalMutationKind.copy,
        sourcePath: selectedBackupPath,
        destinationPath: stagedCandidatePath,
      );
      const completedEvidence = DatabaseRestoreJournalOperationEvidence(
        sourceExists: true,
        destinationExists: true,
        contentsMatch: true,
      );
      const notStartedEvidence = DatabaseRestoreJournalOperationEvidence(
        sourceExists: true,
        destinationExists: false,
      );
      const uncertainEvidence = DatabaseRestoreJournalOperationEvidence(
        sourceExists: false,
        destinationExists: true,
      );

      expect(
        service.classifyOperationEvidence(operation, completedEvidence),
        DatabaseRestoreJournalOperationResolution.completed,
      );
      expect(
        service.classifyOperationEvidence(operation, notStartedEvidence),
        DatabaseRestoreJournalOperationResolution.notStarted,
      );
      expect(
        service.classifyOperationEvidence(operation, uncertainEvidence),
        isNull,
      );

      final pending = await service.recordPendingOperation(
        await createInitial(),
        operation,
      );
      final retained = await service.inspectPendingOperation(
        pending,
        evidence: uncertainEvidence,
      );
      expect(retained.pendingOperation, isNull);
      expect(retained.unresolvedOperations.single.operationId, operationId);
      expect((await loadLatest())!.unresolvedOperations, hasLength(1));

      await expectJournalError(
        service.inspectPendingOperation(retained, evidence: completedEvidence),
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
      );

      final reconciled = await service.reconcileUnresolvedOperation(
        retained,
        operationId: operationId,
        resolution: DatabaseRestoreJournalOperationResolution.completed,
        evidence: completedEvidence,
      );
      expect(reconciled.unresolvedOperations, isEmpty);
      expect(
        reconciled.completedOperations.map((item) => item.operationId),
        contains(operationId),
      );
      final persisted = (await loadLatest())!;
      expect(persisted.unresolvedOperations, isEmpty);
      expect(
        persisted.completedOperations.map((item) => item.operationId),
        contains(operationId),
      );

      await expectJournalError(
        service.recordPendingOperation(
          reconciled,
          DatabaseRestoreJournalPendingOperation(
            operationId: operationId,
            operation: DatabaseRestoreJournalOperation.stageManifestFile,
            mutationKind: DatabaseRestoreJournalMutationKind.copy,
            sourcePath: selectedBackupPath,
            destinationPath: stagedManifestPath,
          ),
        ),
        DatabaseRestoreJournalErrorCode.invalidOperation,
      );
    },
  );

  test(
    'reconciles proven non-started operations without completing them',
    () async {
      const operationId = 'op-not-started';
      final operation = DatabaseRestoreJournalPendingOperation(
        operationId: operationId,
        operation: DatabaseRestoreJournalOperation.stageCandidateFile,
        mutationKind: DatabaseRestoreJournalMutationKind.copy,
        sourcePath: selectedBackupPath,
        destinationPath: stagedCandidatePath,
      );
      const evidence = DatabaseRestoreJournalOperationEvidence(
        sourceExists: true,
        destinationExists: false,
      );

      final pending = await service.recordPendingOperation(
        await createInitial(),
        operation,
      );
      final reconciled = await service.inspectPendingOperation(
        pending,
        evidence: evidence,
      );

      expect(reconciled.unresolvedOperations, isEmpty);
      expect(reconciled.completedOperations, isEmpty);
      expect(
        reconciled.reconciledOperations.single.resolution,
        DatabaseRestoreJournalOperationResolution.notStarted,
      );
      final persisted = (await loadLatest())!;
      expect(persisted.unresolvedOperations, isEmpty);
      expect(
        persisted.reconciledOperations.single.operation.operationId,
        operationId,
      );
    },
  );

  test(
    'records safety-backup verification only with complete evidence',
    () async {
      final safetyBackupPath = p.join(
        transactionDirectory.path,
        'safety.sqlite',
      );
      final pending = await service.recordPendingOperation(
        await createInitial(),
        DatabaseRestoreJournalPendingOperation(
          operationId: 'safety-evidence',
          operation: DatabaseRestoreJournalOperation.createSafetyBackup,
          mutationKind: DatabaseRestoreJournalMutationKind.create,
          sourcePath: activeDatabasePath,
          destinationPath: safetyBackupPath,
        ),
      );

      expect((await loadLatest())!.safetyBackupVerified, isFalse);

      await expectJournalError(
        service.recordSafetyBackupVerified(
          pending,
          evidence: const DatabaseRestoreJournalOperationEvidence(
            sourceExists: true,
            destinationExists: true,
            destinationManifestExists: true,
            partialBackupExists: true,
            safetyBackupVerified: true,
          ),
        ),
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
      );
      expect((await loadLatest())!.safetyBackupVerified, isFalse);

      final verified = await service.recordSafetyBackupVerified(
        pending,
        evidence: const DatabaseRestoreJournalOperationEvidence(
          sourceExists: true,
          destinationExists: true,
          destinationManifestExists: true,
          safetyBackupVerified: true,
        ),
      );
      final persisted = (await loadLatest())!;
      expect(verified.safetyBackupVerified, isTrue);
      expect(persisted.safetyBackupPath, safetyBackupPath);
      expect(persisted.safetyBackupVerified, isTrue);
      expect(
        persisted.pendingOperation?.operation,
        DatabaseRestoreJournalOperation.createSafetyBackup,
      );
    },
  );

  test('rejects direct originalRestored to completed transition', () async {
    final ready = await completionReadyJournal();
    final originalRestored = ready.copyWith(
      phase: DatabaseRestoreJournalPhase.originalRestored,
      originalRollbackDatabasePath: p.join(
        transactionDirectory.path,
        'rollback.sqlite',
      ),
      completedRestorationOperations: const [
        DatabaseRestoreJournalOperation.restoreOriginalDatabase,
      ],
    );

    await expectJournalError(
      service.transitionPhase(
        originalRestored,
        DatabaseRestoreJournalPhase.completed,
      ),
      DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
    );
  });

  test(
    'rejects sessionPublished journal with unresolved operations on validate',
    () async {
      final ready = await completionReadyJournal();
      final corrupted = ready.copyWith(
        phase: DatabaseRestoreJournalPhase.sessionPublished,
        unresolvedOperations: [
          DatabaseRestoreJournalPendingOperation(
            operationId: 'dangling-op',
            operation: DatabaseRestoreJournalOperation.stageCandidateFile,
            mutationKind: DatabaseRestoreJournalMutationKind.copy,
            sourcePath: selectedBackupPath,
            destinationPath: stagedCandidatePath,
          ),
        ],
      );

      await expectJournalError(
        service.validateJournal(
          corrupted,
          expectedActiveDatabasePath: activeDatabasePath,
          expectedTransactionDirectory: transactionDirectory.path,
        ),
        DatabaseRestoreJournalErrorCode.malformedJournal,
      );
    },
  );

  test(
    'rejects completing aborted transaction with unreconciled original sidecars',
    () async {
      final ready = await completionReadyJournal();
      final journal = ready.copyWith(
        phase: DatabaseRestoreJournalPhase.aborted,
        originalSidecars: [
          DatabaseRestoreJournalSidecar(
            originalPath: '$activeDatabasePath-wal',
            preservedPath: p.join(transactionDirectory.path, 'preserved_wal'),
          ),
        ],
      );

      await expectJournalError(
        service.transitionPhase(
          journal,
          DatabaseRestoreJournalPhase.sessionPublished,
        ),
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
      );
    },
  );

  test(
    'rejects reconciling an operation that is already reconciled',
    () async {
      const operationId = 'op-already-reconciled';
      final pending = await service.recordPendingOperation(
        await createInitial(),
        DatabaseRestoreJournalPendingOperation(
          operationId: operationId,
          operation: DatabaseRestoreJournalOperation.stageCandidateFile,
          mutationKind: DatabaseRestoreJournalMutationKind.copy,
          sourcePath: selectedBackupPath,
          destinationPath: stagedCandidatePath,
        ),
      );
      const evidence = DatabaseRestoreJournalOperationEvidence(
        sourceExists: true,
        destinationExists: false,
      );
      final reconciled = await service.inspectPendingOperation(
        pending,
        evidence: evidence,
      );

      await expectJournalError(
        service.reconcileUnresolvedOperation(
          reconciled,
          operationId: operationId,
          resolution: DatabaseRestoreJournalOperationResolution.notStarted,
          evidence: evidence,
        ),
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
      );
    },
  );

  test(
    'rejects safety-backup verification when manifest is missing or partial',
    () async {
      final safetyBackupPath = p.join(
        transactionDirectory.path,
        'safety.sqlite',
      );
      final pending = await service.recordPendingOperation(
        await createInitial(),
        DatabaseRestoreJournalPendingOperation(
          operationId: 'safety-missing-manifest',
          operation: DatabaseRestoreJournalOperation.createSafetyBackup,
          mutationKind: DatabaseRestoreJournalMutationKind.create,
          sourcePath: activeDatabasePath,
          destinationPath: safetyBackupPath,
        ),
      );

      await expectJournalError(
        service.recordSafetyBackupVerified(
          pending,
          evidence: const DatabaseRestoreJournalOperationEvidence(
            sourceExists: true,
            destinationExists: true,
            destinationManifestExists: false,
            safetyBackupVerified: true,
          ),
        ),
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
      );

      await expectJournalError(
        service.recordSafetyBackupVerified(
          pending,
          evidence: const DatabaseRestoreJournalOperationEvidence(
            sourceExists: true,
            destinationExists: true,
            destinationManifestExists: true,
            partialManifestExists: true,
            safetyBackupVerified: true,
          ),
        ),
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
      );
    },
  );
}

class _FailingWriteOperations extends IoDatabaseRestoreJournalFileOperations {
  @override
  Future<void> writeAndFlush(String path, String contents) async {
    await File(path).create(exclusive: true);
    await File(path).writeAsString('{partial', flush: true);
    throw const FileSystemException('Simulated journal write failure');
  }
}

class _FailingRenameOperations extends IoDatabaseRestoreJournalFileOperations {
  bool failNextRename = false;

  @override
  Future<void> renameFile(String sourcePath, String destinationPath) async {
    if (failNextRename) {
      failNextRename = false;
      throw const FileSystemException('Simulated journal publication failure');
    }
    await super.renameFile(sourcePath, destinationPath);
  }
}

class _FailingReadOperations extends IoDatabaseRestoreJournalFileOperations {
  bool failReads = false;

  @override
  Future<String> readAsString(String path) {
    if (failReads) {
      throw const FileSystemException('Simulated journal read failure');
    }
    return super.readAsString(path);
  }
}

class _SymbolicLinkOperations extends IoDatabaseRestoreJournalFileOperations {
  _SymbolicLinkOperations(this.linkPath);

  final String linkPath;

  @override
  Future<FileSystemEntityType> type(String path) {
    if (p.equals(path, linkPath)) {
      return Future.value(FileSystemEntityType.link);
    }
    return super.type(path);
  }
}
