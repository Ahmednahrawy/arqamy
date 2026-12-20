import 'dart:io';

import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/core/services/database_restore_file_replacement_service.dart';
import 'package:arqamy/core/services/database_restore_journal_service.dart';
import 'package:arqamy/core/services/database_restore_preflight_service.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:path/path.dart' as p;

/// Opens and publishes the installed restore candidate, or automatically
/// recovers the original database / verified safety backup before releasing
/// the application operation gate.
class DatabaseRestoreRecoveryService {
  DatabaseRestoreRecoveryService({
    required DatabaseSessionHost sessionHost,
    required FullDatabaseBackupService backupService,
    DatabaseRestoreFileOperations fileOperations =
        const IoDatabaseRestoreFileOperations(),
    DatabaseRestoreJournalFileOperations journalFileOperations =
        const IoDatabaseRestoreJournalFileOperations(),
  }) : _sessionHost = sessionHost,
       _backupService = backupService,
       _fileOperations = fileOperations,
       _journalFileOperations = journalFileOperations;

  final DatabaseSessionHost _sessionHost;
  final FullDatabaseBackupService _backupService;
  final DatabaseRestoreFileOperations _fileOperations;
  final DatabaseRestoreJournalFileOperations _journalFileOperations;

  Future<DatabaseRestoreResult> completeRestore(
    DatabaseRestorePreparationResult preparation,
  ) async {
    if (_sessionHost.state != DatabaseSessionState.recovering) {
      throw StateError(
        'Restore publication requires a host that is still recovering.',
      );
    }

    final journalService = DatabaseRestoreJournalService(
      transactionDirectory: Directory(preparation.stagingDirectoryPath),
      fileOperations: _journalFileOperations,
    );
    final persistedJournal = await journalService.loadLatestPublishedJournal(
      transactionId: preparation.journal.transactionId,
      expectedActiveDatabasePath: preparation.activeDatabasePath,
      expectedTransactionDirectory: preparation.stagingDirectoryPath,
    );
    if (persistedJournal == null ||
        !_samePath(
          persistedJournal.selectedBackupPath,
          preparation.candidatePath,
        ) ||
        !_samePath(
          persistedJournal.originalRollbackDatabasePath ??
              preparation.rollbackDatabasePath,
          preparation.rollbackDatabasePath,
        ) ||
        !_samePath(
          persistedJournal.safetyBackupPath ?? preparation.safetyBackupPath,
          preparation.safetyBackupPath,
        )) {
      throw StateError(
        'The persisted restore journal does not match the preparation.',
      );
    }
    final journalTransaction = DatabaseRestoreJournalTransaction(
      service: journalService,
      journal: persistedJournal,
    );

    Object? candidateFailure;
    Object? originalRecoveryFailure;
    Object? safetyBackupFailure;

    if (preparation.candidateInstalled) {
      try {
        // SQLite may consume or delete stale sidecars while the candidate is
        // being inspected. Keep byte-for-byte copies so a failed candidate can
        // still be quarantined with its original sidecars.
        await _preserveActiveSidecarsBeforeValidation(
          preparation,
          journalTransaction,
        );
        await _validateBuildAndPublish(
          preparation.activeDatabasePath,
          journalTransaction,
          validateCandidate: true,
        );
        return DatabaseRestoreResult(
          outcome: DatabaseRestoreOutcome.restored,
          candidatePath: preparation.candidatePath,
          safetyBackupPath: preparation.safetyBackupPath,
          rollbackDatabasePath: preparation.rollbackDatabasePath,
        );
      } catch (error) {
        if (_sessionHost.state != DatabaseSessionState.recovering) rethrow;
        candidateFailure = error;
        await journalTransaction.retainPendingOperationForInspection();
      }
    } else {
      candidateFailure = StateError(
        preparation.replacementFailureReason ??
            'The selected candidate could not be installed.',
      );
      await journalTransaction.retainPendingOperationForInspection();
    }

    try {
      await _recoverOriginalDatabase(
        preparation,
        journalTransaction: journalTransaction,
      );
      return DatabaseRestoreResult(
        outcome: DatabaseRestoreOutcome.rolledBack,
        candidatePath: preparation.candidatePath,
        safetyBackupPath: preparation.safetyBackupPath,
        rollbackDatabasePath: preparation.rollbackDatabasePath,
        failureReason: candidateFailure.toString(),
      );
    } catch (error) {
      if (_sessionHost.state != DatabaseSessionState.recovering) rethrow;
      originalRecoveryFailure = error;
      await journalTransaction.retainPendingOperationForInspection();
    }

    try {
      await _recoverSafetyBackup(preparation, journalTransaction);
      return DatabaseRestoreResult(
        outcome: DatabaseRestoreOutcome.recoveredFromSafetyBackup,
        candidatePath: preparation.candidatePath,
        safetyBackupPath: preparation.safetyBackupPath,
        rollbackDatabasePath: preparation.rollbackDatabasePath,
        failureReason: candidateFailure.toString(),
        rollbackFailureReason: originalRecoveryFailure.toString(),
      );
    } catch (error) {
      if (_sessionHost.state != DatabaseSessionState.recovering) rethrow;
      safetyBackupFailure = error;
    }

    if (_sessionHost.state == DatabaseSessionState.recovering) {
      _sessionHost.failRestoreRecovery();
    }

    return DatabaseRestoreResult(
      outcome: DatabaseRestoreOutcome.recoveryFailed,
      candidatePath: preparation.candidatePath,
      safetyBackupPath: preparation.safetyBackupPath,
      rollbackDatabasePath: preparation.rollbackDatabasePath,
      failureReason: candidateFailure.toString(),
      rollbackFailureReason: originalRecoveryFailure.toString(),
      safetyBackupFailureReason: safetyBackupFailure.toString(),
    );
  }

  Future<void> _validateBuildAndPublish(
    String databasePath,
    DatabaseRestoreJournalTransaction journalTransaction, {
    bool validateCandidate = false,
  }) async {
    final validation = await _backupService.validateDatabaseFile(
      File(databasePath),
    );
    if (!validation.isValid) {
      throw StateError(
        validation.failureReason ?? 'The database file is invalid.',
      );
    }

    if (validateCandidate &&
        journalTransaction.journal.phase ==
            DatabaseRestoreJournalPhase.candidateInstalled) {
      await journalTransaction.transition(
        DatabaseRestoreJournalPhase.candidateValidated,
      );
    }

    DatabaseSession? unpublishedSession;
    await journalTransaction.runOperation(
      operation: DatabaseRestoreJournalOperation.publishRecoverySession,
      mutationKind: DatabaseRestoreJournalMutationKind.publish,
      sourcePath: databasePath,
      destinationPath: databasePath,
      action: () async {
        try {
          final session = await _sessionHost.buildRecoverySession(
            databasePath: databasePath,
          );
          unpublishedSession = session;
          _sessionHost.publishRecoverySession(
            session,
            databasePath: databasePath,
          );
          unpublishedSession = null;
        } catch (_) {
          if (unpublishedSession != null) {
            try {
              await _sessionHost.discardRecoverySession(unpublishedSession!);
            } catch (_) {
              // Preserve the original publication or initialization failure.
            }
          }
          rethrow;
        }
      },
    );
    await journalTransaction.transition(DatabaseRestoreJournalPhase.completed);
  }

  Future<void> _recoverOriginalDatabase(
    DatabaseRestorePreparationResult preparation, {
    required DatabaseRestoreJournalTransaction journalTransaction,
  }) async {
    final activePath = preparation.activeDatabasePath;

    if (!preparation.candidateInstalled &&
        journalTransaction.journal.phase ==
            DatabaseRestoreJournalPhase.prepared &&
        await _fileOperations.exists(activePath)) {
      await journalTransaction.transition(DatabaseRestoreJournalPhase.aborted);
    }

    if (!preparation.candidateInstalled &&
        (journalTransaction.journal.phase ==
                DatabaseRestoreJournalPhase.originalRestored ||
            journalTransaction.journal.phase ==
                DatabaseRestoreJournalPhase.aborted) &&
        await _fileOperations.exists(activePath)) {
      try {
        await _copyPreservedSidecars(
          preparation,
          journalTransaction: journalTransaction,
          onlyWhenDestinationMissing: true,
        );
        await _validateBuildAndPublish(activePath, journalTransaction);
        return;
      } catch (activeOriginalFailure) {
        if (_sessionHost.state != DatabaseSessionState.recovering) rethrow;
        Error.throwWithStackTrace(activeOriginalFailure, StackTrace.current);
      }
    } else if (!preparation.candidateInstalled &&
        journalTransaction.journal.phase ==
            DatabaseRestoreJournalPhase.rollingBack &&
        journalTransaction.journal.completedRestorationOperations.contains(
          DatabaseRestoreJournalOperation.restoreOriginalDatabase,
        ) &&
        await _fileOperations.exists(activePath)) {
      await _copyPreservedSidecars(
        preparation,
        journalTransaction: journalTransaction,
      );
      await journalTransaction.transition(
        DatabaseRestoreJournalPhase.originalRestored,
      );
      await _validateBuildAndPublish(activePath, journalTransaction);
      return;
    } else {
      if ((journalTransaction.journal.phase ==
                  DatabaseRestoreJournalPhase.aborted ||
              journalTransaction.journal.phase ==
                  DatabaseRestoreJournalPhase.originalRestored) &&
          !await _fileOperations.exists(activePath)) {
        throw FileSystemException(
          'The original database is unavailable in its restored state.',
          activePath,
        );
      }
      if (journalTransaction.journal.phase !=
          DatabaseRestoreJournalPhase.rollingBack) {
        await journalTransaction.transition(
          DatabaseRestoreJournalPhase.rollingBack,
        );
      }
      await _restoreStagedSidecars(preparation, journalTransaction);
      await _quarantineActiveDatabase(
        preparation,
        journalTransaction: journalTransaction,
        label: 'failed-candidate',
      );
    }

    try {
      if (!await _fileOperations.exists(preparation.rollbackDatabasePath)) {
        throw FileSystemException(
          'The preserved original database is unavailable.',
          preparation.rollbackDatabasePath,
        );
      }
      if (!journalTransaction.journal.completedRestorationOperations.contains(
        DatabaseRestoreJournalOperation.restoreOriginalDatabase,
      )) {
        await journalTransaction.runOperation(
          operation: DatabaseRestoreJournalOperation.restoreOriginalDatabase,
          mutationKind: DatabaseRestoreJournalMutationKind.copy,
          sourcePath: preparation.rollbackDatabasePath,
          destinationPath: activePath,
          action: () => _fileOperations.copyFile(
            preparation.rollbackDatabasePath,
            activePath,
          ),
        );
      }
      await _copyPreservedSidecars(
        preparation,
        journalTransaction: journalTransaction,
      );
      if (journalTransaction.journal.phase ==
          DatabaseRestoreJournalPhase.rollingBack) {
        await journalTransaction.transition(
          DatabaseRestoreJournalPhase.originalRestored,
        );
      }
      await _validateBuildAndPublish(activePath, journalTransaction);
    } catch (_) {
      if (_sessionHost.state != DatabaseSessionState.recovering) rethrow;
      await journalTransaction.retainPendingOperationForInspection();
      if (journalTransaction.journal.phase ==
          DatabaseRestoreJournalPhase.rollingBack) {
        await _quarantineActiveDatabase(
          preparation,
          journalTransaction: journalTransaction,
          label: 'failed-original-recovery',
        );
      }
      rethrow;
    }
  }

  Future<void> _copyPreservedSidecars(
    DatabaseRestorePreparationResult preparation, {
    required DatabaseRestoreJournalTransaction journalTransaction,
    bool onlyWhenDestinationMissing = false,
  }) async {
    for (final preservedPath in preparation.preservedSidecarPaths) {
      if (!await _fileOperations.exists(preservedPath)) continue;
      final suffix = _sidecarSuffix(preservedPath);
      final destination = '${preparation.activeDatabasePath}$suffix';
      if (onlyWhenDestinationMissing &&
          await _fileOperations.exists(destination)) {
        continue;
      }
      if (journalTransaction.journal.phase ==
              DatabaseRestoreJournalPhase.originalRestored ||
          journalTransaction.journal.phase ==
              DatabaseRestoreJournalPhase.aborted) {
        await journalTransaction.runOperation(
          operation:
              DatabaseRestoreJournalOperation.undoOriginalSidecarPreservation,
          mutationKind: DatabaseRestoreJournalMutationKind.copy,
          sourcePath: preservedPath,
          destinationPath: destination,
          action: () => _fileOperations.copyFile(preservedPath, destination),
        );
        continue;
      }
      final operation = switch (suffix) {
        '-journal' => DatabaseRestoreJournalOperation.restoreJournalSidecar,
        '-wal' => DatabaseRestoreJournalOperation.restoreWalSidecar,
        '-shm' => DatabaseRestoreJournalOperation.restoreShmSidecar,
        _ => throw StateError('Unrecognized original SQLite sidecar.'),
      };
      await journalTransaction.runOperation(
        operation: operation,
        mutationKind: DatabaseRestoreJournalMutationKind.copy,
        sourcePath: preservedPath,
        destinationPath: destination,
        action: () => _fileOperations.copyFile(preservedPath, destination),
      );
    }
  }

  Future<void> _preserveActiveSidecarsBeforeValidation(
    DatabaseRestorePreparationResult preparation,
    DatabaseRestoreJournalTransaction journalTransaction,
  ) async {
    String? stagingBase;
    for (final suffix in const ['-journal', '-wal', '-shm']) {
      final source = '${preparation.activeDatabasePath}$suffix';
      if (!await _fileOperations.exists(source)) continue;
      final existing = journalTransaction.journal.candidateSidecars.where(
        (sidecar) => _samePath(sidecar.originalPath, source),
      );
      if (existing.isNotEmpty) continue;

      stagingBase ??= await _allocateStagingFilePath(
        preparation.stagingDirectoryPath,
        'candidate-sidecars-before-validation',
        '.sqlite',
      );
      final target = '$stagingBase$suffix';
      final operation = switch (suffix) {
        '-journal' =>
          DatabaseRestoreJournalOperation.snapshotCandidateJournalSidecar,
        '-wal' => DatabaseRestoreJournalOperation.snapshotCandidateWalSidecar,
        '-shm' => DatabaseRestoreJournalOperation.snapshotCandidateShmSidecar,
        _ => throw StateError('Unsupported SQLite sidecar: $suffix'),
      };
      await journalTransaction.runOperation(
        operation: operation,
        mutationKind: DatabaseRestoreJournalMutationKind.copy,
        sourcePath: source,
        destinationPath: target,
        action: () => _fileOperations.copyFile(source, target),
      );
    }
  }

  Future<void> _restoreStagedSidecars(
    DatabaseRestorePreparationResult preparation,
    DatabaseRestoreJournalTransaction journalTransaction,
  ) async {
    for (final sidecar in journalTransaction.journal.candidateSidecars) {
      if (!await _fileOperations.exists(sidecar.preservedPath)) continue;
      final suffix = _sidecarSuffix(sidecar.originalPath);
      final destination = '${preparation.activeDatabasePath}$suffix';
      final operation = switch (suffix) {
        '-journal' =>
          DatabaseRestoreJournalOperation.restoreCandidateJournalSidecar,
        '-wal' => DatabaseRestoreJournalOperation.restoreCandidateWalSidecar,
        '-shm' => DatabaseRestoreJournalOperation.restoreCandidateShmSidecar,
        _ => throw StateError('Unsupported SQLite sidecar: $suffix'),
      };
      await journalTransaction.runOperation(
        operation: operation,
        mutationKind: DatabaseRestoreJournalMutationKind.copy,
        sourcePath: sidecar.preservedPath,
        destinationPath: destination,
        action: () =>
            _fileOperations.copyFile(sidecar.preservedPath, destination),
      );
    }
  }

  Future<void> _recoverSafetyBackup(
    DatabaseRestorePreparationResult preparation,
    DatabaseRestoreJournalTransaction journalTransaction,
  ) async {
    if (journalTransaction.journal.pendingOperation != null) {
      await journalTransaction.retainPendingOperationForInspection();
    }
    if (journalTransaction.journal.phase !=
        DatabaseRestoreJournalPhase.safetyRecovery) {
      await journalTransaction.transition(
        DatabaseRestoreJournalPhase.safetyRecovery,
      );
    }
    final safetyBackup = File(preparation.safetyBackupPath);
    final safetyValidation = await _backupService.validateRestoreCandidate(
      safetyBackup,
    );
    if (!safetyValidation.isValid) {
      throw StateError(
        safetyValidation.failureReason ??
            'The safety backup failed validation.',
      );
    }

    await _quarantineActiveDatabase(
      preparation,
      journalTransaction: journalTransaction,
      label: 'failed-original-recovery',
    );

    try {
      await journalTransaction.runOperation(
        operation: DatabaseRestoreJournalOperation.restoreSafetyBackup,
        mutationKind: DatabaseRestoreJournalMutationKind.copy,
        sourcePath: safetyBackup.path,
        destinationPath: preparation.activeDatabasePath,
        action: () => _fileOperations.copyFile(
          safetyBackup.path,
          preparation.activeDatabasePath,
        ),
      );
      await _validateBuildAndPublish(
        preparation.activeDatabasePath,
        journalTransaction,
      );
    } catch (_) {
      if (_sessionHost.state != DatabaseSessionState.recovering) rethrow;
      await journalTransaction.retainPendingOperationForInspection();
      await _quarantineActiveDatabase(
        preparation,
        journalTransaction: journalTransaction,
        label: 'failed-safety-recovery',
      );
      rethrow;
    }
  }

  /// Moves the current active file and any SQLite sidecars into the retained
  /// staging directory. Nothing is deleted during recovery.
  Future<void> _quarantineActiveDatabase(
    DatabaseRestorePreparationResult preparation, {
    required DatabaseRestoreJournalTransaction journalTransaction,
    required String label,
  }) async {
    const suffixes = ['-journal', '-wal', '-shm'];
    final activePath = preparation.activeDatabasePath;
    final targetBase = await _allocateStagingFilePath(
      preparation.stagingDirectoryPath,
      label,
      '.sqlite',
    );

    if (await _fileOperations.exists(activePath)) {
      await journalTransaction.runOperation(
        operation: DatabaseRestoreJournalOperation.quarantineActiveDatabase,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: activePath,
        destinationPath: targetBase,
        action: () => _fileOperations.renameFile(activePath, targetBase),
      );
    }

    for (final suffix in suffixes) {
      final activeSidecar = '$activePath$suffix';
      if (!await _fileOperations.exists(activeSidecar)) continue;
      final operation = switch (suffix) {
        '-journal' => DatabaseRestoreJournalOperation.quarantineJournalSidecar,
        '-wal' => DatabaseRestoreJournalOperation.quarantineWalSidecar,
        '-shm' => DatabaseRestoreJournalOperation.quarantineShmSidecar,
        _ => throw StateError('Unsupported SQLite sidecar: $suffix'),
      };
      await journalTransaction.runOperation(
        operation: operation,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: activeSidecar,
        destinationPath: '$targetBase$suffix',
        action: () =>
            _fileOperations.renameFile(activeSidecar, '$targetBase$suffix'),
      );
    }
  }

  Future<String> _allocateStagingFilePath(
    String directoryPath,
    String stem,
    String extension,
  ) async {
    for (var suffix = 0; suffix < 1000; suffix++) {
      final name = suffix == 0 ? stem : '$stem-$suffix';
      final path = p.join(directoryPath, '$name$extension');
      final sidecars = ['-journal', '-wal', '-shm'];
      var available = !await _fileOperations.exists(path);
      if (available && extension == '.sqlite') {
        available = !await _fileOperations.exists(
          p.setExtension(path, '.json'),
        );
      }
      if (available) {
        for (final sidecar in sidecars) {
          if (await _fileOperations.exists('$path$sidecar')) {
            available = false;
            break;
          }
        }
      }
      if (available) return path;
    }
    throw FileSystemException(
      'Could not allocate a unique retained recovery artifact.',
      directoryPath,
    );
  }

  String _sidecarSuffix(String path) {
    for (final suffix in ['-journal', '-wal', '-shm']) {
      if (path.endsWith(suffix)) return suffix;
    }
    throw StateError('Unrecognized SQLite sidecar path: $path');
  }
}

bool _samePath(String left, String right) {
  final normalizedLeft = p.normalize(p.absolute(left));
  final normalizedRight = p.normalize(p.absolute(right));
  return Platform.isWindows
      ? normalizedLeft.toLowerCase() == normalizedRight.toLowerCase()
      : normalizedLeft == normalizedRight;
}
