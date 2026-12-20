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
/// The service discovers transaction directories around the active database,
/// reconciles every journaled operation from filesystem evidence, and prefers
/// the preserved original database before a verified safety backup. It never
/// opens, builds, or publishes an operational database session.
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
          journal: history.last,
          revisionCount: history.length,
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

    final activeTransactions = loaded
        .where((item) => !_isTerminalSafePhase(item.journal.phase))
        .toList();
    if (activeTransactions.length > 1) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.conflictingRevisions,
        'More than one restore transaction targets the active database.',
      );
    }

    final results = <DatabaseRestoreStartupTransactionResult>[];
    for (final item in loaded) {
      results.add(await _recoverTransaction(item));
    }
    return DatabaseRestoreStartupRecoveryResult(
      discovery: discovery,
      transactions: results,
    );
  }

  Future<DatabaseRestoreStartupTransactionResult> _recoverTransaction(
    _LoadedTransaction item,
  ) async {
    final journal = item.journal;
    final phaseBefore = journal.phase;
    if (_isTerminalSafePhase(phaseBefore)) {
      _requireNoOpenOperations(journal);
      await _requireValidActiveDatabase();
      return DatabaseRestoreStartupTransactionResult(
        transactionId: journal.transactionId,
        phaseBefore: phaseBefore,
        phaseAfter: phaseBefore,
        outcome: DatabaseRestoreStartupRecoveryOutcome.noAction,
      );
    }

    final transaction = DatabaseRestoreJournalTransaction(
      service: item.service,
      journal: journal,
    );
    await _reconcileAllOperations(item.service, transaction);
    _requireNoOpenOperations(transaction.journal);

    if (await _fileOperations.exists(_activeDatabasePath)) {
      final validation = await _validateDatabaseFileSafely(
        File(_activeDatabasePath),
        item.transaction.directory,
      );
      if (validation.isValid) {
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
    }

    final originalPath = transaction.journal.originalRollbackDatabasePath;
    if (originalPath != null &&
        await _fileOperations.exists(originalPath) &&
        await _isTrustedOriginal(
          transaction.journal,
          item.transaction.directory,
        )) {
      await _restoreFromOriginal(transaction, originalPath);
      await _requireValidActiveDatabase(item.transaction.directory);
      return DatabaseRestoreStartupTransactionResult(
        transactionId: journal.transactionId,
        phaseBefore: phaseBefore,
        phaseAfter: transaction.journal.phase,
        outcome: DatabaseRestoreStartupRecoveryOutcome.restoredOriginalDatabase,
      );
    }

    await _restoreFromSafetyBackup(transaction);
    await _requireValidActiveDatabase(item.transaction.directory);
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
    final validation = await _validateDatabaseFileSafely(
      original,
      validationDirectory,
    );
    if (!validation.isValid) return false;
    for (final sidecar in journal.originalSidecars) {
      if (!await _fileOperations.exists(sidecar.preservedPath)) return false;
      await _assertNoSymlinkComponents(sidecar.preservedPath);
    }
    return true;
  }

  /// Validates a database through a disposable copy so SQLite cannot create,
  /// consume, or delete sidecars next to a journaled artifact.
  Future<DatabaseRestoreCandidateValidationResult> _validateDatabaseFileSafely(
    File databaseFile,
    Directory directory,
  ) async {
    await _assertNoSymlinkComponents(databaseFile.path);
    final validationPath = await _allocateArtifactPath(
      directory.path,
      'startup-validation',
    );
    try {
      await _fileOperations.copyFile(databaseFile.path, validationPath);
      return await _backupService.validateDatabaseFile(File(validationPath));
    } finally {
      for (final suffix in const ['-journal', '-wal', '-shm']) {
        await _fileOperations.deleteFile('$validationPath$suffix');
      }
      await _fileOperations.deleteFile(validationPath);
    }
  }

  Future<void> _restoreFromOriginal(
    DatabaseRestoreJournalTransaction transaction,
    String originalPath,
  ) async {
    await _transitionToRollingBack(transaction);
    await _quarantineActiveDatabase(transaction, label: 'failed-candidate');

    final journal = transaction.journal;
    await transaction.runOperation(
      operation: DatabaseRestoreJournalOperation.restoreOriginalDatabase,
      mutationKind: DatabaseRestoreJournalMutationKind.copy,
      sourcePath: originalPath,
      destinationPath: _activeDatabasePath,
      action: () => _fileOperations.copyFile(originalPath, _activeDatabasePath),
    );

    for (final sidecar in journal.originalSidecars) {
      final operation = switch (_sidecarSuffix(sidecar.originalPath)) {
        '-journal' => DatabaseRestoreJournalOperation.restoreJournalSidecar,
        '-wal' => DatabaseRestoreJournalOperation.restoreWalSidecar,
        '-shm' => DatabaseRestoreJournalOperation.restoreShmSidecar,
        _ => throw StateError('Unrecognized original SQLite sidecar.'),
      };
      if (await _fileOperations.exists(sidecar.originalPath)) {
        if (!await _fileOperations.filesMatch(
          sidecar.preservedPath,
          sidecar.originalPath,
        )) {
          throw StateError(
            'Refusing to overwrite an existing SQLite sidecar during '
            'startup recovery.',
          );
        }
        await transaction.runOperation(
          operation: operation,
          mutationKind: DatabaseRestoreJournalMutationKind.copy,
          sourcePath: sidecar.preservedPath,
          destinationPath: sidecar.originalPath,
          action: () async {},
        );
        continue;
      }
      await transaction.runOperation(
        operation: operation,
        mutationKind: DatabaseRestoreJournalMutationKind.copy,
        sourcePath: sidecar.preservedPath,
        destinationPath: sidecar.originalPath,
        action: () => _fileOperations.copyFile(
          sidecar.preservedPath,
          sidecar.originalPath,
        ),
      );
    }

    if (transaction.journal.phase == DatabaseRestoreJournalPhase.rollingBack) {
      await transaction.transition(
        DatabaseRestoreJournalPhase.originalRestored,
      );
    }
  }

  Future<void> _restoreFromSafetyBackup(
    DatabaseRestoreJournalTransaction transaction,
  ) async {
    final journal = transaction.journal;
    final safetyPath = journal.safetyBackupPath;
    if (safetyPath == null || !journal.safetyBackupVerified) {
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
    final validation = await _backupService.validateRestoreCandidate(
      File(safetyPath),
    );
    if (!validation.isValid) {
      throw StateError(
        validation.failureReason ?? 'The safety backup failed validation.',
      );
    }

    await _transitionToSafetyRecovery(transaction);
    await _quarantineActiveDatabase(
      transaction,
      label: 'failed-original-recovery',
    );
    await transaction.runOperation(
      operation: DatabaseRestoreJournalOperation.restoreSafetyBackup,
      mutationKind: DatabaseRestoreJournalMutationKind.copy,
      sourcePath: safetyPath,
      destinationPath: _activeDatabasePath,
      action: () => _fileOperations.copyFile(safetyPath, _activeDatabasePath),
    );
  }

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

  Future<void> _quarantineActiveDatabase(
    DatabaseRestoreJournalTransaction transaction, {
    required String label,
  }) async {
    const suffixes = ['-journal', '-wal', '-shm'];
    final targetBase = await _allocateArtifactPath(
      transaction.journal.transactionDirectoryPath,
      label,
    );

    if (await _fileOperations.exists(_activeDatabasePath)) {
      await transaction.runOperation(
        operation: DatabaseRestoreJournalOperation.quarantineActiveDatabase,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: _activeDatabasePath,
        destinationPath: targetBase,
        action: () =>
            _fileOperations.renameFile(_activeDatabasePath, targetBase),
      );
    }
    for (final suffix in suffixes) {
      final source = '$_activeDatabasePath$suffix';
      if (!await _fileOperations.exists(source)) continue;
      final operation = switch (suffix) {
        '-journal' => DatabaseRestoreJournalOperation.quarantineJournalSidecar,
        '-wal' => DatabaseRestoreJournalOperation.quarantineWalSidecar,
        '-shm' => DatabaseRestoreJournalOperation.quarantineShmSidecar,
        _ => throw StateError('Unsupported SQLite sidecar: $suffix'),
      };
      await transaction.runOperation(
        operation: operation,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: source,
        destinationPath: '$targetBase$suffix',
        action: () => _fileOperations.renameFile(source, '$targetBase$suffix'),
      );
    }
  }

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
    DatabaseRestoreJournalService service,
    DatabaseRestoreJournalTransaction transaction,
  ) async {
    while (transaction.journal.pendingOperation != null) {
      final pending = transaction.journal.pendingOperation!;
      _rejectPublicationOperation(pending.operation);
      final evidence = await _buildEvidence(pending);
      if (pending.mutationKind == DatabaseRestoreJournalMutationKind.create) {
        await _reconcileCreateOperation(
          service,
          transaction,
          pending,
          evidence,
          isPending: true,
        );
      } else {
        final resolution = service.classifyOperationEvidence(pending, evidence);
        if (resolution == null) {
          throw StateError(
            'Filesystem evidence cannot resolve pending restore operation '
            '${pending.operation.name}.',
          );
        }
        await transaction.inspectPendingOperationAfterInspection(
          evidence: evidence,
        );
      }
    }

    for (final unresolved in List<DatabaseRestoreJournalPendingOperation>.of(
      transaction.journal.unresolvedOperations,
    )) {
      _rejectPublicationOperation(unresolved.operation);
      final evidence = await _buildEvidence(unresolved);
      if (unresolved.mutationKind ==
          DatabaseRestoreJournalMutationKind.create) {
        await _reconcileCreateOperation(
          service,
          transaction,
          unresolved,
          evidence,
          isPending: false,
        );
        continue;
      }
      final resolution = service.classifyOperationEvidence(
        unresolved,
        evidence,
      );
      if (resolution == null) {
        throw StateError(
          'Filesystem evidence cannot resolve unresolved restore operation '
          '${unresolved.operation.name}.',
        );
      }
      await transaction.reconcileUnresolvedOperation(
        operationId: unresolved.operationId,
        resolution: resolution,
        evidence: evidence,
      );
    }
  }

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
    final validation = await _backupService.validateRestoreCandidate(backup);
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

  Future<void> _requireValidActiveDatabase([
    Directory? validationDirectory,
  ]) async {
    if (!await _fileOperations.exists(_activeDatabasePath)) {
      throw FileSystemException(
        'The restored database file is unavailable.',
        _activeDatabasePath,
      );
    }
    final validation = await _validateDatabaseFileSafely(
      File(_activeDatabasePath),
      validationDirectory ?? _databaseDirectory,
    );
    if (!validation.isValid) {
      throw StateError(
        validation.failureReason ?? 'The restored database failed validation.',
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

  bool _isTerminalSafePhase(DatabaseRestoreJournalPhase phase) =>
      phase == DatabaseRestoreJournalPhase.completed ||
      phase == DatabaseRestoreJournalPhase.sessionPublished ||
      phase == DatabaseRestoreJournalPhase.aborted;
}

@immutable
class _LoadedTransaction {
  const _LoadedTransaction({
    required this.transaction,
    required this.service,
    required this.journal,
    required this.revisionCount,
  });

  final DatabaseRestoreDiscoveredJournalTransaction transaction;
  final DatabaseRestoreJournalService service;
  final DatabaseRestoreJournal journal;
  final int revisionCount;
}
