import 'dart:io';

import 'package:arqamy/core/services/database_restore_journal_service.dart';
import 'package:arqamy/core/services/database_restore_preflight_service.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// What startup recovery did for one discovered restore transaction.
enum DatabaseRestoreStartupRecoveryOutcome {
  noArtifacts,
  noAction,
  validatedExistingDatabase,
  restoredOriginalDatabase,
  restoredSafetyBackup,
}

/// Per-transaction outcome of a startup recovery pass.
@immutable
class DatabaseRestoreStartupTransactionResult {
  const DatabaseRestoreStartupTransactionResult({
    required this.transactionId,
    required this.phaseBefore,
    required this.phaseAfter,
    required this.outcome,
  });

  final String transactionId;
  final DatabaseRestoreJournalPhase phaseBefore;
  final DatabaseRestoreJournalPhase phaseAfter;
  final DatabaseRestoreStartupRecoveryOutcome outcome;
}

/// Result of a global startup recovery pass.
@immutable
class DatabaseRestoreStartupRecoveryResult {
  DatabaseRestoreStartupRecoveryResult({
    required this.discovery,
    required List<DatabaseRestoreStartupTransactionResult> transactions,
  }) : transactions = List.unmodifiable(transactions);

  final DatabaseRestoreJournalGlobalDiscovery discovery;
  final List<DatabaseRestoreStartupTransactionResult> transactions;

  bool get didRecoverFiles => transactions.any(
    (transaction) =>
        transaction.outcome ==
            DatabaseRestoreStartupRecoveryOutcome.restoredOriginalDatabase ||
        transaction.outcome ==
            DatabaseRestoreStartupRecoveryOutcome.restoredSafetyBackup,
  );
}

/// Recovers interrupted database restore transactions after a restart.
///
/// The service discovers every transaction around the active database, validates
/// each complete journal history, and then applies a deterministic ownership
/// policy. Wall-clock timestamps, UUIDs, directory suffixes, transaction-local
/// revisions, file modification times, and content hashes are never used to
/// order transactions. A checksum is only an artifact-consistency check.
///
/// Startup recovery never opens, builds, or publishes an operational database
/// session.
class DatabaseRestoreStartupRecoveryService {
  DatabaseRestoreStartupRecoveryService({
    required String activeDatabasePath,
    required FullDatabaseBackupService backupService,
    Directory? databaseDirectory,
    DatabaseRestoreFileOperations fileOperations =
        const IoDatabaseRestoreFileOperations(),
    DatabaseRestoreJournalFileOperations journalFileOperations =
        const IoDatabaseRestoreJournalFileOperations(),
  }) : _requestedActiveDatabasePath = activeDatabasePath,
       _requestedDatabaseDirectoryPath =
           databaseDirectory?.path ?? p.dirname(activeDatabasePath),
       _activeDatabasePath = p.normalize(p.absolute(activeDatabasePath)),
       _backupService = backupService,
       _databaseDirectory = Directory(
         p.normalize(
           p.absolute(databaseDirectory?.path ?? p.dirname(activeDatabasePath)),
         ),
       ),
       _fileOperations = fileOperations,
       _journalFileOperations = journalFileOperations;

  final String _requestedActiveDatabasePath;
  final String _requestedDatabaseDirectoryPath;
  final String _activeDatabasePath;
  final FullDatabaseBackupService _backupService;
  final Directory _databaseDirectory;
  final DatabaseRestoreFileOperations _fileOperations;
  final DatabaseRestoreJournalFileOperations _journalFileOperations;

  Future<DatabaseRestoreStartupRecoveryResult> recover() async {
    _requireAbsolutePath(_requestedActiveDatabasePath);
    _requireAbsolutePath(_requestedDatabaseDirectoryPath);
    await _assertNoSymlinkComponents(_activeDatabasePath);

    final discoveryService = DatabaseRestoreJournalService(
      transactionDirectory: _databaseDirectory,
      fileOperations: _journalFileOperations,
    );
    final discovery = await discoveryService.discoverGlobalTransactions(
      directory: _databaseDirectory,
    );
    _throwOnDiscoveryFailure(discovery);
    if (discovery.transactions.isEmpty) {
      return DatabaseRestoreStartupRecoveryResult(
        discovery: discovery,
        transactions: const [],
      );
    }

    final loaded = <_LoadedTransaction>[];
    for (final transaction in discovery.transactions) {
      final journalService = DatabaseRestoreJournalService(
        transactionDirectory: transaction.directory,
        fileOperations: _journalFileOperations,
      );
      if (transaction.discovery.incompleteTemporaryFiles.isNotEmpty ||
          transaction.discovery.claimFiles.isNotEmpty) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.incompletePublication,
          'An interrupted journal publication cannot be recovered safely.',
        );
      }
      final history = await journalService.loadPublishedJournalHistory(
        transactionId: transaction.transactionId,
        expectedActiveDatabasePath: _activeDatabasePath,
        expectedTransactionDirectory: transaction.directory.path,
      );
      if (history.isEmpty) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.incompletePublication,
          'A restore transaction directory has no published journal revision.',
        );
      }
      loaded.add(
        _LoadedTransaction(
          transaction: transaction,
          service: journalService,
          history: history,
        ),
      );
    }

    final failed = loaded.where(
      (item) => item.journal.phase == DatabaseRestoreJournalPhase.failed,
    );
    if (failed.isNotEmpty) {
      throw StateError(
        'Restore transaction ${failed.first.journal.transactionId} is already '
        'marked failed and requires operator intervention.',
      );
    }

    final unresolved = loaded
        .where((item) => !_isTerminalPhase(item.journal))
        .toList();
    if (unresolved.isNotEmpty && loaded.length > 1) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.conflictingRevisions,
        'An unresolved restore transaction coexists with another transaction '
        'for the active database; causal order cannot be established.',
      );
    }

    // A phase name is never sufficient by itself. Terminal journals must still
    // have closed operation histories and filesystem evidence that matches the
    // state they claim.
    for (final item in loaded) {
      await _validateTerminalHistory(item);
    }

    if (unresolved.isEmpty) {
      await _requireValidActiveDatabaseState(
        loaded.map((item) => item.journal).toList(),
      );
      final terminalResults = <DatabaseRestoreStartupTransactionResult>[];
      for (final item in loaded) {
        terminalResults.add(
          DatabaseRestoreStartupTransactionResult(
            transactionId: item.journal.transactionId,
            phaseBefore: item.journal.phase,
            phaseAfter: item.journal.phase,
            outcome: DatabaseRestoreStartupRecoveryOutcome.noAction,
          ),
        );
      }
      return DatabaseRestoreStartupRecoveryResult(
        discovery: discovery,
        transactions: terminalResults,
      );
    }

    final result = await _recoverUnresolvedTransaction(unresolved.single);
    return DatabaseRestoreStartupRecoveryResult(
      discovery: discovery,
      transactions: [result],
    );
  }

  Future<void> _validateTerminalHistory(_LoadedTransaction item) async {
    final journal = item.journal;
    if (journal.phase == DatabaseRestoreJournalPhase.completed ||
        journal.phase == DatabaseRestoreJournalPhase.sessionPublished) {
      _requireNoOpenOperations(journal);
      await item.service.validateJournal(
        journal,
        expectedActiveDatabasePath: _activeDatabasePath,
        expectedTransactionDirectory: item.transaction.directory.path,
      );
      return;
    }
    if (journal.phase == DatabaseRestoreJournalPhase.aborted) {
      _requireNoOpenOperations(journal);
      await item.service.validateJournal(
        journal,
        expectedActiveDatabasePath: _activeDatabasePath,
        expectedTransactionDirectory: item.transaction.directory.path,
      );
      await _validateAbortEvidence(item);
    }
  }

  Future<void> _validateAbortEvidence(_LoadedTransaction item) async {
    final journal = item.journal;
    await _assertNoSymlinkComponents(journal.activeDatabasePath);
    if (!await _fileOperations.exists(journal.activeDatabasePath)) {
      throw FileSystemException(
        'A terminal aborted restore has no active database to validate.',
        journal.activeDatabasePath,
      );
    }
    final retainedPaths = <String>[
      if (journal.originalRollbackDatabasePath != null)
        journal.originalRollbackDatabasePath!,
      ...journal.originalSidecars.map((item) => item.preservedPath),
      ...journal.candidateSidecars.map((item) => item.preservedPath),
    ];
    for (final path in retainedPaths) {
      if (!await _fileOperations.exists(path)) continue;
      await _assertNoSymlinkComponents(path);
    }
    await _validateOperationHistoryEvidence(item);
  }

  /// Ensures recorded aborted-history operations still match filesystem evidence.
  /// This never mutates files or journal state.
  Future<void> _validateOperationHistoryEvidence(
    _LoadedTransaction item,
  ) async {
    final journal = item.journal;
    if (journal.pendingOperation != null ||
        journal.unresolvedOperations.isNotEmpty) {
      throw StateError(
        'A terminal restore journal still contains pending or unresolved '
        'operations.',
      );
    }

    for (final operation in journal.completedOperations) {
      await _assertOperationEvidenceConsistent(
        item,
        operation,
        DatabaseRestoreJournalOperationResolution.completed,
      );
    }
    for (final reconciled in journal.reconciledOperations) {
      await _assertOperationEvidenceConsistent(
        item,
        reconciled.operation,
        reconciled.resolution,
      );
    }
  }

  Future<void> _assertOperationEvidenceConsistent(
    _LoadedTransaction item,
    DatabaseRestoreJournalPendingOperation operation,
    DatabaseRestoreJournalOperationResolution expected,
  ) async {
    if (operation.operation ==
        DatabaseRestoreJournalOperation.publishRecoverySession) {
      // Publication is never proven by filesystem evidence. A terminal aborted
      // history must not claim completed publication through this path.
      if (expected == DatabaseRestoreJournalOperationResolution.completed) {
        throw StateError(
          'Session publication cannot be validated from filesystem evidence.',
        );
      }
      return;
    }

    final evidence = await _buildEvidenceForValidation(item.journal, operation);
    final resolution = item.service.classifyOperationEvidence(
      operation,
      evidence,
    );
    if (resolution != expected) {
      throw StateError(
        'Recorded restore operation ${operation.operation.name} is not '
        'consistent with filesystem evidence (expected $expected, found '
        '${resolution?.name ?? 'ambiguous'}).',
      );
    }
  }

  Future<DatabaseRestoreJournalOperationEvidence> _buildEvidenceForValidation(
    DatabaseRestoreJournal journal,
    DatabaseRestoreJournalPendingOperation operation,
  ) async {
    final evidence = await _buildEvidence(operation);
    if (operation.operation !=
        DatabaseRestoreJournalOperation.createSafetyBackup) {
      return evidence;
    }
    // Safety-backup completion evidence includes a verification fact. When the
    // journal already records a verified backup at the same destination, only
    // treat it as verified if the backup/manifests are present and the checksum
    // still validates on a disposable copy (no original mutation).
    if (!evidence.destinationExists ||
        !evidence.destinationManifestExists ||
        evidence.partialBackupExists ||
        evidence.partialManifestExists) {
      return evidence;
    }
    final recordedVerified =
        journal.safetyBackupVerified &&
        journal.safetyBackupPath != null &&
        _samePath(journal.safetyBackupPath!, operation.destinationPath);
    if (!recordedVerified) return evidence;
    final backup = File(operation.destinationPath);
    final verification = await _backupService.verifyBackup(backup);
    if (!verification.isValid) return evidence;
    return DatabaseRestoreJournalOperationEvidence(
      sourceExists: evidence.sourceExists,
      destinationExists: evidence.destinationExists,
      contentsMatch: evidence.contentsMatch,
      destinationManifestExists: evidence.destinationManifestExists,
      partialBackupExists: evidence.partialBackupExists,
      partialManifestExists: evidence.partialManifestExists,
      safetyBackupVerified: true,
      publicationConfirmed: evidence.publicationConfirmed,
    );
  }

  Future<DatabaseRestoreStartupTransactionResult> _recoverUnresolvedTransaction(
    _LoadedTransaction item,
  ) async {
    final journal = item.journal;
    final phaseBefore = journal.phase;
    final transaction = DatabaseRestoreJournalTransaction(
      service: item.service,
      journal: journal,
    );
    await _reconcileAllOperations(item, transaction);
    _requireNoOpenOperations(transaction.journal);

    final currentValidation = await _inspectActiveDatabaseState([
      transaction.journal,
    ]);
    if (currentValidation?.isValid ?? false) {
      var phaseAfter = transaction.journal.phase;
      if (phaseAfter == DatabaseRestoreJournalPhase.candidateInstalled) {
        await transaction.transition(
          DatabaseRestoreJournalPhase.candidateValidated,
        );
        phaseAfter = DatabaseRestoreJournalPhase.candidateValidated;
      }
      return DatabaseRestoreStartupTransactionResult(
        transactionId: journal.transactionId,
        phaseBefore: phaseBefore,
        phaseAfter: phaseAfter,
        outcome:
            DatabaseRestoreStartupRecoveryOutcome.validatedExistingDatabase,
      );
    }

    final originalPath = transaction.journal.originalRollbackDatabasePath;
    if (originalPath != null &&
        await _fileOperations.exists(originalPath) &&
        await _isTrustedOriginal(
          transaction.journal,
          item.transaction.directory,
        )) {
      await _restoreFromOriginal(item, transaction, originalPath);
      await _requireValidActiveDatabaseState([transaction.journal]);
      return DatabaseRestoreStartupTransactionResult(
        transactionId: journal.transactionId,
        phaseBefore: phaseBefore,
        phaseAfter: transaction.journal.phase,
        outcome: DatabaseRestoreStartupRecoveryOutcome.restoredOriginalDatabase,
      );
    }

    await _restoreFromSafetyBackup(item, transaction);
    await _requireValidActiveDatabaseState([transaction.journal]);
    return DatabaseRestoreStartupTransactionResult(
      transactionId: journal.transactionId,
      phaseBefore: phaseBefore,
      phaseAfter: transaction.journal.phase,
      outcome: DatabaseRestoreStartupRecoveryOutcome.restoredSafetyBackup,
    );
  }

  Future<bool> _isTrustedOriginal(
    DatabaseRestoreJournal journal,
    Directory validationDirectory,
  ) async {
    final original = File(journal.originalRollbackDatabasePath!);
    await _assertNoSymlinkComponents(original.path);
    if (!await _fileOperations.exists(original.path)) return false;

    final retainedSidecars = <String>[];
    for (final sidecar in journal.originalSidecars) {
      if (!await _fileOperations.exists(sidecar.preservedPath)) return false;
      await _assertNoSymlinkComponents(sidecar.preservedPath);
      retainedSidecars.add(sidecar.preservedPath);
    }
    final validation = await _validateDatabaseFileSafely(
      original,
      validationDirectory,
      sidecarPaths: retainedSidecars,
    );
    return validation.isValid;
  }

  /// Inspects [databaseFile] through a disposable copy so SQLite cannot create,
  /// consume, rewrite, or delete sidecars next to a journaled artifact.
  ///
  /// WAL and rollback-journal sidecars are copied beside the disposable main
  /// database under the name SQLite expects. SHM bytes are deliberately not
  /// presented to SQLite because they are not authoritative committed state.
  Future<DatabaseRestoreCandidateValidationResult> _validateDatabaseFileSafely(
    File databaseFile,
    Directory directory, {
    Iterable<String> sidecarPaths = const [],
  }) async {
    await _assertNoSymlinkComponents(databaseFile.path);
    final validationPath = await _allocateArtifactPath(
      directory.path,
      'startup-validation',
    );
    final disposablePaths = <String>[];
    try {
      await _fileOperations.copyFile(databaseFile.path, validationPath);
      disposablePaths.add(validationPath);
      for (final sidecarPath in sidecarPaths) {
        final suffix = _sidecarSuffix(sidecarPath);
        if (suffix == '-shm') continue;
        await _assertNoSymlinkComponents(sidecarPath);
        final disposableSidecar = '$validationPath$suffix';
        await _fileOperations.copyFile(sidecarPath, disposableSidecar);
        disposablePaths.add(disposableSidecar);
      }
      return await _backupService.validateDatabaseFile(File(validationPath));
    } finally {
      for (final path in disposablePaths.toList().reversed) {
        await _fileOperations.deleteFile(path);
      }
      for (final suffix in const ['-journal', '-wal', '-shm']) {
        await _fileOperations.deleteFile('$validationPath$suffix');
      }
      await _fileOperations.deleteFile(validationPath);
    }
  }

  /// Returns `null` when the active database is absent. Invalid active state is
  /// returned to the caller so a single unresolved transaction can decide
  /// whether its own trusted artifacts justify recovery.
  Future<DatabaseRestoreCandidateValidationResult?> _inspectActiveDatabaseState(
    List<DatabaseRestoreJournal> journals,
  ) async {
    if (!await _fileOperations.exists(_activeDatabasePath)) return null;
    await _assertNoSymlinkComponents(_activeDatabasePath);

    final rollbackJournalPath = '$_activeDatabasePath-journal';
    final walPath = '$_activeDatabasePath-wal';
    final shmPath = '$_activeDatabasePath-shm';
    final hasRollbackJournal = await _fileOperations.exists(
      rollbackJournalPath,
    );
    final hasWal = await _fileOperations.exists(walPath);
    final hasShm = await _fileOperations.exists(shmPath);
    if (hasRollbackJournal && hasWal) {
      throw StateError(
        'The active database has both WAL and rollback-journal sidecars; the '
        'bundle is ambiguous.',
      );
    }

    final sidecarPaths = <String>[];
    for (final path in [rollbackJournalPath, walPath]) {
      if (!await _fileOperations.exists(path)) continue;
      await _assertNoSymlinkComponents(path);
      sidecarPaths.add(path);
    }
    if (hasShm) await _assertNoSymlinkComponents(shmPath);
    await _validateShmEvidence(journals, shmPath);

    return _validateDatabaseFileSafely(
      File(_activeDatabasePath),
      _databaseDirectory,
      sidecarPaths: sidecarPaths,
    );
  }

  Future<void> _requireValidActiveDatabaseState(
    List<DatabaseRestoreJournal> journals,
  ) async {
    final validation = await _inspectActiveDatabaseState(journals);
    if (validation == null) {
      throw FileSystemException(
        'The active database file is unavailable.',
        _activeDatabasePath,
      );
    }
    if (!validation.isValid) {
      throw StateError(
        validation.failureReason ?? 'The active database failed validation.',
      );
    }
  }

  /// SHM bytes are never authoritative for SQLite, but when a journal records
  /// an SHM restoration and both artifacts are still present, their bytes are
  /// compared without allowing SQLite to consume either original.
  Future<void> _validateShmEvidence(
    List<DatabaseRestoreJournal> journals,
    String shmPath,
  ) async {
    if (!await _fileOperations.exists(shmPath)) return;
    for (final journal in journals) {
      final operations = [
        ...journal.completedOperations,
        ...journal.reconciledOperations
            .where(
              (item) =>
                  item.resolution ==
                  DatabaseRestoreJournalOperationResolution.completed,
            )
            .map((item) => item.operation),
      ];
      for (final operation in operations.where(
        (item) =>
            item.operation ==
                DatabaseRestoreJournalOperation.restoreShmSidecar &&
            _samePath(item.destinationPath, shmPath),
      )) {
        if (!await _fileOperations.exists(operation.sourcePath)) continue;
        await _assertNoSymlinkComponents(operation.sourcePath);
        if (!await _fileOperations.filesMatch(operation.sourcePath, shmPath)) {
          throw StateError(
            'The active SHM sidecar no longer matches its journaled evidence.',
          );
        }
      }
    }
  }

  Future<void> _restoreFromOriginal(
    _LoadedTransaction item,
    DatabaseRestoreJournalTransaction transaction,
    String originalPath,
  ) async {
    await _transitionToRollingBack(transaction);
    await _quarantineActiveDatabase(
      item,
      transaction,
      label: 'failed-candidate',
    );

    // Physically place every recorded original sidecar before recording any
    // restoration completion. Do NOT journal sidecar completion yet because the
    // journal invariant forbids sidecar restoration completion before the main
    // database restoration completion. The bytes are idempotently verified.
    for (final sidecar in List<DatabaseRestoreJournalSidecar>.of(
      transaction.journal.originalSidecars,
    )) {
      final operation = switch (_sidecarSuffix(sidecar.originalPath)) {
        '-journal' => DatabaseRestoreJournalOperation.restoreJournalSidecar,
        '-wal' => DatabaseRestoreJournalOperation.restoreWalSidecar,
        '-shm' => DatabaseRestoreJournalOperation.restoreShmSidecar,
        _ => throw StateError('Unrecognized original SQLite sidecar.'),
      };
      if (_hasCompletedOperation(
        transaction.journal,
        operation,
        sidecar.preservedPath,
        sidecar.originalPath,
      )) {
        continue;
      }
      if (await _fileOperations.exists(sidecar.originalPath)) {
        if (!await _fileOperations.filesMatch(
          sidecar.preservedPath,
          sidecar.originalPath,
        )) {
          throw StateError(
            'Refusing to overwrite an existing SQLite sidecar during startup '
            'recovery.',
          );
        }
        continue;
      }
      await _fileOperations.copyFile(
        sidecar.preservedPath,
        sidecar.originalPath,
      );
    }

    // Restore main DB (journaled intent+completion) only after the complete
    // bundle can be independently validated. The copy itself may happen before
    // validation, but completion is not recorded until validation passes.
    if (!transaction.journal.completedRestorationOperations.contains(
      DatabaseRestoreJournalOperation.restoreOriginalDatabase,
    )) {
      final mainDbExists = await _fileOperations.exists(_activeDatabasePath);
      if (mainDbExists &&
          await _fileOperations.filesMatch(originalPath, _activeDatabasePath)) {
        // Main DB bytes already present (crash-retry window). Validate the
        // complete bundle before recording completion.
        await _requireValidActiveDatabaseState([transaction.journal]);
        await _adoptExistingCopy(
          item,
          transaction,
          operation: DatabaseRestoreJournalOperation.restoreOriginalDatabase,
          sourcePath: originalPath,
          destinationPath: _activeDatabasePath,
          validateActiveDatabase: true,
        );
      } else {
        if (mainDbExists) {
          throw StateError(
            'Refusing to overwrite an existing active database during startup '
            'recovery.',
          );
        }
        // Record intent, copy, validate complete bundle, then complete.
        await _performValidatedCopy(
          item,
          transaction,
          operation: DatabaseRestoreJournalOperation.restoreOriginalDatabase,
          mutationKind: DatabaseRestoreJournalMutationKind.copy,
          sourcePath: originalPath,
          destinationPath: _activeDatabasePath,
          action: () =>
              _fileOperations.copyFile(originalPath, _activeDatabasePath),
          validateActiveDatabase: true,
        );
      }
    } else {
      // Main DB already marked restored; ensure bundle is still valid.
      await _requireValidActiveDatabaseState([transaction.journal]);
    }

    // Now that main DB restoration is recorded, record sidecar completions.
    for (final sidecar in List<DatabaseRestoreJournalSidecar>.of(
      transaction.journal.originalSidecars,
    )) {
      final operation = switch (_sidecarSuffix(sidecar.originalPath)) {
        '-journal' => DatabaseRestoreJournalOperation.restoreJournalSidecar,
        '-wal' => DatabaseRestoreJournalOperation.restoreWalSidecar,
        '-shm' => DatabaseRestoreJournalOperation.restoreShmSidecar,
        _ => throw StateError('Unrecognized original SQLite sidecar.'),
      };
      if (_hasCompletedOperation(
        transaction.journal,
        operation,
        sidecar.preservedPath,
        sidecar.originalPath,
      )) {
        continue;
      }
      // Sidecar bytes were placed above; record intent+completion with evidence.
      await _adoptExistingCopy(
        item,
        transaction,
        operation: operation,
        sourcePath: sidecar.preservedPath,
        destinationPath: sidecar.originalPath,
        validateActiveDatabase: true,
      );
    }

    await _requireValidActiveDatabaseState([transaction.journal]);
    if (transaction.journal.phase == DatabaseRestoreJournalPhase.rollingBack) {
      await transaction.transition(
        DatabaseRestoreJournalPhase.originalRestored,
      );
    }
  }

  Future<void> _restoreFromSafetyBackup(
    _LoadedTransaction item,
    DatabaseRestoreJournalTransaction transaction,
  ) async {
    final safetyPath = transaction.journal.safetyBackupPath;
    if (safetyPath == null || !transaction.journal.safetyBackupVerified) {
      throw StateError(
        'The restore journal has no verified safety backup for startup '
        'recovery.',
      );
    }
    await _assertNoSymlinkComponents(safetyPath);
    final manifestPath = p.setExtension(safetyPath, '.json');
    if (!await _fileOperations.exists(safetyPath) ||
        !await _fileOperations.exists(manifestPath) ||
        await _fileOperations.exists('$safetyPath.partial') ||
        await _fileOperations.exists('$manifestPath.partial')) {
      throw StateError('The verified safety backup is incomplete on disk.');
    }
    final verification = await _backupService.verifyBackup(File(safetyPath));
    if (!verification.isValid) {
      throw StateError(
        verification.failureReason ?? 'The safety backup failed verification.',
      );
    }
    final validation = await _validateDatabaseFileSafely(
      File(safetyPath),
      _databaseDirectory,
    );
    if (!validation.isValid) {
      throw StateError(
        validation.failureReason ?? 'The safety backup failed validation.',
      );
    }

    await _transitionToSafetyRecovery(transaction);
    await _quarantineActiveDatabase(
      item,
      transaction,
      label: 'failed-original-recovery',
    );
    if (transaction.journal.completedOperations.any(
      (operation) =>
          operation.operation ==
          DatabaseRestoreJournalOperation.restoreSafetyBackup,
    )) {
      await _requireValidActiveDatabaseState([transaction.journal]);
      return;
    }
    await _performValidatedCopy(
      item,
      transaction,
      operation: DatabaseRestoreJournalOperation.restoreSafetyBackup,
      mutationKind: DatabaseRestoreJournalMutationKind.copy,
      sourcePath: safetyPath,
      destinationPath: _activeDatabasePath,
      action: () => _fileOperations.copyFile(safetyPath, _activeDatabasePath),
    );
  }

  /// Records intent, performs one filesystem mutation, independently validates
  /// the resulting database bundle (unless [validateActiveDatabase] is false for
  /// intermediate sidecar steps), and only then records completion.
  Future<void> _performValidatedCopy(
    _LoadedTransaction item,
    DatabaseRestoreJournalTransaction transaction, {
    required DatabaseRestoreJournalOperation operation,
    required DatabaseRestoreJournalMutationKind mutationKind,
    required String sourcePath,
    required String destinationPath,
    required Future<void> Function() action,
    bool validateActiveDatabase = true,
  }) async {
    final pending = DatabaseRestoreJournalPendingOperation(
      operation: operation,
      mutationKind: mutationKind,
      sourcePath: sourcePath,
      destinationPath: destinationPath,
    );
    transaction.journal = await item.service.recordPendingOperation(
      transaction.journal,
      pending,
    );
    await action();
    final evidence = await _buildEvidence(pending);
    final resolution = item.service.classifyOperationEvidence(
      pending,
      evidence,
    );
    if (resolution != DatabaseRestoreJournalOperationResolution.completed) {
      throw StateError(
        'Filesystem evidence does not prove completion of restore operation '
        '${operation.name}.',
      );
    }
    if (validateActiveDatabase) {
      await _requireValidActiveDatabaseState([transaction.journal]);
    }
    await transaction.inspectPendingOperationAfterInspection(
      evidence: evidence,
    );
  }

  /// Adopts a copy that already exists on disk, but validates the resulting
  /// database bundle before its completion is journaled.
  Future<void> _adoptExistingCopy(
    _LoadedTransaction item,
    DatabaseRestoreJournalTransaction transaction, {
    required DatabaseRestoreJournalOperation operation,
    required String sourcePath,
    required String destinationPath,
    bool validateActiveDatabase = true,
  }) async {
    final pending = DatabaseRestoreJournalPendingOperation(
      operation: operation,
      mutationKind: DatabaseRestoreJournalMutationKind.copy,
      sourcePath: sourcePath,
      destinationPath: destinationPath,
    );
    transaction.journal = await item.service.recordPendingOperation(
      transaction.journal,
      pending,
    );
    final evidence = await _buildEvidence(pending);
    final resolution = item.service.classifyOperationEvidence(
      pending,
      evidence,
    );
    if (resolution != DatabaseRestoreJournalOperationResolution.completed) {
      throw StateError(
        'Filesystem evidence does not prove completion of restore operation '
        '${operation.name}.',
      );
    }
    if (validateActiveDatabase) {
      await _requireValidActiveDatabaseState([transaction.journal]);
    }
    await transaction.inspectPendingOperationAfterInspection(
      evidence: evidence,
    );
  }

  bool _hasCompletedOperation(
    DatabaseRestoreJournal journal,
    DatabaseRestoreJournalOperation operation,
    String sourcePath,
    String destinationPath,
  ) => journal.completedOperations.any(
    (item) =>
        item.operation == operation &&
        _samePath(item.sourcePath, sourcePath) &&
        _samePath(item.destinationPath, destinationPath),
  );

  Future<void> _transitionToRollingBack(
    DatabaseRestoreJournalTransaction transaction,
  ) async {
    final phase = transaction.journal.phase;
    if (phase == DatabaseRestoreJournalPhase.rollingBack) return;
    if (phase == DatabaseRestoreJournalPhase.prepared) {
      await transaction.transition(
        DatabaseRestoreJournalPhase.preservingOriginal,
      );
    }
    if (transaction.journal.phase != DatabaseRestoreJournalPhase.rollingBack) {
      await transaction.transition(DatabaseRestoreJournalPhase.rollingBack);
    }
  }

  Future<void> _transitionToSafetyRecovery(
    DatabaseRestoreJournalTransaction transaction,
  ) async {
    final phase = transaction.journal.phase;
    if (phase == DatabaseRestoreJournalPhase.safetyRecovery) return;
    if (phase == DatabaseRestoreJournalPhase.safetyRestored) {
      throw StateError('A restored safety backup has already been recorded.');
    }
    if (_canTransitionDirectlyToSafetyRecovery(phase)) {
      await transaction.transition(DatabaseRestoreJournalPhase.safetyRecovery);
      return;
    }
    await _transitionToRollingBack(transaction);
    await transaction.transition(DatabaseRestoreJournalPhase.safetyRecovery);
  }

  bool _canTransitionDirectlyToSafetyRecovery(
    DatabaseRestoreJournalPhase phase,
  ) =>
      phase == DatabaseRestoreJournalPhase.originalPreserved ||
      phase == DatabaseRestoreJournalPhase.candidateValidated ||
      phase == DatabaseRestoreJournalPhase.rollingBack ||
      phase == DatabaseRestoreJournalPhase.originalRestored ||
      phase == DatabaseRestoreJournalPhase.aborted;

  /// Quarantines the active database and its sidecars without ever allocating
  /// a second destination for an artifact already established by the journal.
  Future<void> _quarantineActiveDatabase(
    _LoadedTransaction item,
    DatabaseRestoreJournalTransaction transaction, {
    required String label,
  }) async {
    final existingBase = _findQuarantineDestination(transaction.journal);
    final targetBase =
        existingBase ??
        await _allocateArtifactPath(
          transaction.journal.transactionDirectoryPath,
          label,
        );

    const entries = [
      ('', DatabaseRestoreJournalOperation.quarantineActiveDatabase),
      ('-journal', DatabaseRestoreJournalOperation.quarantineJournalSidecar),
      ('-wal', DatabaseRestoreJournalOperation.quarantineWalSidecar),
      ('-shm', DatabaseRestoreJournalOperation.quarantineShmSidecar),
    ];
    for (final entry in entries) {
      final suffix = entry.$1;
      final operation = entry.$2;
      final source = '$_activeDatabasePath$suffix';
      final fallbackDestination = '$targetBase$suffix';
      final existing = _findOperation(transaction.journal, operation, source);
      final destination = existing?.destinationPath ?? fallbackDestination;
      if (!await _fileOperations.exists(source)) continue;

      if (existing != null) {
        final evidence = await _buildEvidence(existing);
        final resolution = item.service.classifyOperationEvidence(
          existing,
          evidence,
        );
        if (resolution == DatabaseRestoreJournalOperationResolution.completed) {
          continue;
        }
        if (resolution !=
            DatabaseRestoreJournalOperationResolution.notStarted) {
          throw StateError(
            'Filesystem evidence cannot resolve quarantine operation '
            '${operation.name}.',
          );
        }
      }

      await transaction.runOperation(
        operation: operation,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: source,
        destinationPath: destination,
        action: () => _fileOperations.renameFile(source, destination),
      );
    }
  }

  String? _findQuarantineDestination(DatabaseRestoreJournal journal) {
    for (final operation in _allJournalOperations(journal)) {
      if (operation.operation ==
              DatabaseRestoreJournalOperation.quarantineActiveDatabase &&
          _samePath(operation.sourcePath, _activeDatabasePath)) {
        return operation.destinationPath;
      }
    }
    return null;
  }

  DatabaseRestoreJournalPendingOperation? _findOperation(
    DatabaseRestoreJournal journal,
    DatabaseRestoreJournalOperation operation,
    String sourcePath,
  ) {
    for (final candidate in _allJournalOperations(journal)) {
      if (candidate.operation == operation &&
          _samePath(candidate.sourcePath, sourcePath)) {
        return candidate;
      }
    }
    return null;
  }

  List<DatabaseRestoreJournalPendingOperation> _allJournalOperations(
    DatabaseRestoreJournal journal,
  ) => [
    if (journal.pendingOperation != null) journal.pendingOperation!,
    ...journal.completedOperations,
    ...journal.unresolvedOperations,
    ...journal.reconciledOperations.map((item) => item.operation),
  ];

  Future<String> _allocateArtifactPath(
    String directoryPath,
    String stem,
  ) async {
    for (var suffix = 0; suffix < 1000; suffix++) {
      final name = suffix == 0 ? stem : '$stem-$suffix';
      final candidate = p.join(directoryPath, '$name.sqlite');
      var available = !await _fileOperations.exists(candidate);
      if (available) {
        for (final path in [
          p.setExtension(candidate, '.json'),
          '$candidate-journal',
          '$candidate-wal',
          '$candidate-shm',
        ]) {
          if (await _fileOperations.exists(path)) {
            available = false;
            break;
          }
        }
      }
      if (available) return candidate;
    }
    throw FileSystemException(
      'Could not allocate a unique startup recovery artifact path.',
      directoryPath,
    );
  }

  Future<void> _reconcileAllOperations(
    _LoadedTransaction item,
    DatabaseRestoreJournalTransaction transaction,
  ) async {
    while (transaction.journal.pendingOperation != null) {
      final pending = transaction.journal.pendingOperation!;
      _rejectPublicationOperation(pending.operation);
      final evidence = await _buildEvidence(pending);
      if (pending.mutationKind == DatabaseRestoreJournalMutationKind.create) {
        await _reconcileCreateOperation(
          item.service,
          transaction,
          pending,
          evidence,
          isPending: true,
        );
        continue;
      }
      final resolution = item.service.classifyOperationEvidence(
        pending,
        evidence,
      );
      if (resolution == null) {
        throw StateError(
          'Filesystem evidence cannot resolve pending restore operation '
          '${pending.operation.name}.',
        );
      }
      if (resolution == DatabaseRestoreJournalOperationResolution.completed &&
          _isRestorationCompletion(pending.operation)) {
        await _requireValidActiveDatabaseState([transaction.journal]);
      }
      await transaction.inspectPendingOperationAfterInspection(
        evidence: evidence,
      );
    }

    for (final unresolved in List<DatabaseRestoreJournalPendingOperation>.of(
      transaction.journal.unresolvedOperations,
    )) {
      _rejectPublicationOperation(unresolved.operation);
      final evidence = await _buildEvidence(unresolved);
      if (unresolved.mutationKind ==
          DatabaseRestoreJournalMutationKind.create) {
        await _reconcileCreateOperation(
          item.service,
          transaction,
          unresolved,
          evidence,
          isPending: false,
        );
        continue;
      }
      final resolution = item.service.classifyOperationEvidence(
        unresolved,
        evidence,
      );
      if (resolution == null) {
        throw StateError(
          'Filesystem evidence cannot resolve unresolved restore operation '
          '${unresolved.operation.name}.',
        );
      }
      if (resolution == DatabaseRestoreJournalOperationResolution.completed &&
          _isRestorationCompletion(unresolved.operation)) {
        await _requireValidActiveDatabaseState([transaction.journal]);
      }
      await transaction.reconcileUnresolvedOperation(
        operationId: unresolved.operationId,
        resolution: resolution,
        evidence: evidence,
      );
    }
  }

  bool _isRestorationCompletion(DatabaseRestoreJournalOperation operation) =>
      operation == DatabaseRestoreJournalOperation.restoreOriginalDatabase ||
      operation == DatabaseRestoreJournalOperation.restoreJournalSidecar ||
      operation == DatabaseRestoreJournalOperation.restoreWalSidecar ||
      operation == DatabaseRestoreJournalOperation.restoreShmSidecar ||
      operation == DatabaseRestoreJournalOperation.restoreSafetyBackup;

  Future<void> _reconcileCreateOperation(
    DatabaseRestoreJournalService service,
    DatabaseRestoreJournalTransaction transaction,
    DatabaseRestoreJournalPendingOperation operation,
    DatabaseRestoreJournalOperationEvidence evidence, {
    required bool isPending,
  }) async {
    final verifiedEvidence = await _verifiedCreateEvidence(operation, evidence);
    final resolution = service.classifyOperationEvidence(
      operation,
      verifiedEvidence,
    );
    if (resolution == null) {
      throw StateError(
        'Filesystem evidence cannot resolve safety-backup creation.',
      );
    }
    if (isPending &&
        resolution == DatabaseRestoreJournalOperationResolution.completed &&
        !transaction.journal.safetyBackupVerified) {
      await transaction.recordSafetyBackupVerified(evidence: verifiedEvidence);
    }
    if (isPending) {
      await transaction.inspectPendingOperationAfterInspection(
        evidence: verifiedEvidence,
      );
      return;
    }
    await transaction.reconcileUnresolvedOperation(
      operationId: operation.operationId,
      resolution: resolution,
      evidence: verifiedEvidence,
    );
  }

  Future<DatabaseRestoreJournalOperationEvidence> _verifiedCreateEvidence(
    DatabaseRestoreJournalPendingOperation operation,
    DatabaseRestoreJournalOperationEvidence evidence,
  ) async {
    if (!evidence.destinationExists ||
        !evidence.destinationManifestExists ||
        evidence.partialBackupExists ||
        evidence.partialManifestExists) {
      return evidence;
    }
    final backup = File(operation.destinationPath);
    final verification = await _backupService.verifyBackup(backup);
    if (!verification.isValid) {
      throw StateError(
        verification.failureReason ?? 'The safety backup failed verification.',
      );
    }
    final validation = await _validateDatabaseFileSafely(
      backup,
      _databaseDirectory,
    );
    if (!validation.isValid) {
      throw StateError(
        validation.failureReason ?? 'The safety backup failed validation.',
      );
    }
    return DatabaseRestoreJournalOperationEvidence(
      sourceExists: evidence.sourceExists,
      destinationExists: evidence.destinationExists,
      contentsMatch: evidence.contentsMatch,
      destinationManifestExists: evidence.destinationManifestExists,
      partialBackupExists: evidence.partialBackupExists,
      partialManifestExists: evidence.partialManifestExists,
      safetyBackupVerified: true,
      publicationConfirmed: evidence.publicationConfirmed,
    );
  }

  Future<DatabaseRestoreJournalOperationEvidence> _buildEvidence(
    DatabaseRestoreJournalPendingOperation operation,
  ) async {
    final sourceExists = await _fileOperations.exists(operation.sourcePath);
    final destinationExists = await _fileOperations.exists(
      operation.destinationPath,
    );
    final manifestPath = p.setExtension(operation.destinationPath, '.json');
    return DatabaseRestoreJournalOperationEvidence(
      sourceExists: sourceExists,
      destinationExists: destinationExists,
      contentsMatch:
          sourceExists &&
          destinationExists &&
          await _fileOperations.filesMatch(
            operation.sourcePath,
            operation.destinationPath,
          ),
      destinationManifestExists: await _fileOperations.exists(manifestPath),
      partialBackupExists: await _fileOperations.exists(
        '${operation.destinationPath}.partial',
      ),
      partialManifestExists: await _fileOperations.exists(
        '$manifestPath.partial',
      ),
      publicationConfirmed: false,
    );
  }

  void _rejectPublicationOperation(DatabaseRestoreJournalOperation operation) {
    if (operation == DatabaseRestoreJournalOperation.publishRecoverySession) {
      throw StateError(
        'Session publication cannot be inferred from filesystem evidence.',
      );
    }
  }

  void _requireNoOpenOperations(DatabaseRestoreJournal journal) {
    if (journal.pendingOperation != null ||
        journal.unresolvedOperations.isNotEmpty) {
      throw StateError(
        'The restore journal still contains pending or unresolved operations.',
      );
    }
  }

  void _throwOnDiscoveryFailure(
    DatabaseRestoreJournalGlobalDiscovery discovery,
  ) {
    if (discovery.suspiciousPaths.isNotEmpty) {
      throw DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.suspiciousArtifacts,
        'Suspicious restore journal artifacts were found: '
        '${discovery.suspiciousPaths.join(', ')}.',
      );
    }
    if (discovery.transactionDirectoriesWithoutJournals.isNotEmpty) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.incompletePublication,
        'A restore transaction directory has no journal artifacts.',
      );
    }
    if (discovery.duplicateTransactionIds.isNotEmpty ||
        discovery.conflictingTransactionDirectories.isNotEmpty) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.conflictingRevisions,
        'Conflicting restore journal transaction directories were found.',
      );
    }
  }

  String _sidecarSuffix(String path) {
    for (final suffix in const ['-journal', '-wal', '-shm']) {
      if (path.endsWith(suffix)) return suffix;
    }
    throw StateError('Unrecognized SQLite sidecar path: $path');
  }

  bool _samePath(String first, String second) => p.equals(first, second);

  Future<void> _assertNoSymlinkComponents(String path) async {
    final absolute = p.normalize(p.absolute(path));
    final root = p.rootPrefix(absolute);
    if (root.isEmpty) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'Restore recovery paths must be absolute.',
      );
    }
    var current = root;
    for (final segment in p.split(absolute).skip(1)) {
      current = p.join(current, segment);
      final type = await _journalFileOperations.type(current);
      if (type == FileSystemEntityType.link) {
        throw DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPaths,
          'Symbolic links are not allowed in restore recovery paths: $current.',
        );
      }
      if (type == FileSystemEntityType.notFound) return;
    }
  }

  void _requireAbsolutePath(String path) {
    if (path.trim().isEmpty ||
        !p.isAbsolute(path) ||
        p.split(path).contains('..')) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'Restore recovery paths must be absolute and cannot contain traversal.',
      );
    }
  }

  bool _isTerminalPhase(DatabaseRestoreJournal journal) =>
      journal.phase == DatabaseRestoreJournalPhase.completed ||
      journal.phase == DatabaseRestoreJournalPhase.sessionPublished ||
      journal.phase == DatabaseRestoreJournalPhase.aborted;
}

@immutable
class _LoadedTransaction {
  const _LoadedTransaction({
    required this.transaction,
    required this.service,
    required this.history,
  });

  final DatabaseRestoreDiscoveredJournalTransaction transaction;
  final DatabaseRestoreJournalService service;
  final List<DatabaseRestoreJournal> history;

  DatabaseRestoreJournal get journal => history.last;
}
