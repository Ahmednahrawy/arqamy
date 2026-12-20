import 'dart:io';

import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/core/services/database_restore_journal_service.dart';
import 'package:arqamy/core/services/database_restore_preflight_service.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Artifacts and file-swap status returned by restore preparation.
///
/// The candidate may or may not have been installed. The database session
/// remains unavailable until the recovery service validates and publishes a
/// usable session.
@immutable
class DatabaseRestorePreparationResult {
  const DatabaseRestorePreparationResult({
    required this.candidatePath,
    required this.activeDatabasePath,
    required this.safetyBackupPath,
    required this.rollbackDatabasePath,
    required this.stagingDirectoryPath,
    required this.stagedManifestPath,
    required this.journal,
    required this.preservedSidecarPaths,
    this.candidateInstalled = true,
    this.replacementFailureReason,
  });

  final String candidatePath;
  final String activeDatabasePath;
  final String safetyBackupPath;
  final String rollbackDatabasePath;
  final String stagingDirectoryPath;
  final String stagedManifestPath;
  final DatabaseRestoreJournal journal;
  final List<String> preservedSidecarPaths;
  final bool candidateInstalled;
  final String? replacementFailureReason;
}

/// Failure while preparing or replacing the active database file.
class DatabaseRestorePreparationException implements Exception {
  const DatabaseRestorePreparationException(
    this.message, {
    this.cause,
    this.rollbackFailure,
  });

  final String message;
  final Object? cause;
  final Object? rollbackFailure;

  @override
  String toString() {
    final rollback = rollbackFailure == null
        ? ''
        : ' Rollback also failed: $rollbackFailure';
    return 'DatabaseRestorePreparationException: $message$rollback';
  }
}

/// Creates a verified safety backup, stages a validated candidate, closes the
/// current session, and replaces the database file while preserving rollback
/// artifacts. It does not open or publish the restored database.
class DatabaseRestoreFileReplacementService {
  DatabaseRestoreFileReplacementService({
    required DatabaseSessionHost sessionHost,
    DatabaseRestoreFileOperations fileOperations =
        const IoDatabaseRestoreFileOperations(),
    DatabaseRestoreJournalFileOperations journalFileOperations =
        const IoDatabaseRestoreJournalFileOperations(),
  }) : _sessionHost = sessionHost,
       _fileOperations = fileOperations,
       _journalFileOperations = journalFileOperations;

  final DatabaseSessionHost _sessionHost;
  final DatabaseRestoreFileOperations _fileOperations;
  final DatabaseRestoreJournalFileOperations _journalFileOperations;

  Future<DatabaseRestorePreparationResult> prepareAndReplace({
    required File candidate,
    Directory? safetyBackupDirectory,
    DateTime? now,
  }) async {
    if (_sessionHost.state != DatabaseSessionState.ready) {
      throw StateError(
        'A restore can only start from a ready database session.',
      );
    }

    final initialSession = _sessionHost.session;
    final initialDatabasePath = _sessionHost.databasePath;
    final preflight = DatabaseRestorePreflightService(
      backupService: initialSession.backupService,
      activeDatabasePath: initialDatabasePath,
      fileOperations: _fileOperations,
    );
    final inspection = await preflight.inspect(candidate);
    if (!inspection.isEligible) {
      throw DatabaseRestorePreparationException(
        inspection.failureReason ?? 'The restore candidate is not eligible.',
      );
    }

    var recoveryStarted = false;
    var sessionClosed = false;
    File? safetyBackup;
    Directory? stagingDirectory;
    String? stagedManifestPath;
    String? rollbackPath;
    DatabaseRestoreJournalTransaction? journalTransaction;

    try {
      final session = await _sessionHost.beginRestoreRecovery();
      recoveryStarted = true;
      if (!identical(session, initialSession) ||
          _sessionHost.databasePath != initialDatabasePath) {
        throw StateError(
          'The active database session changed during restore preflight.',
        );
      }

      final activePath = initialDatabasePath;
      final activeDirectory = p.dirname(activePath);
      stagingDirectory = await _createStagingDirectory(
        activeDirectory,
        now ?? DateTime.now(),
      );

      final canonicalCandidatePath = inspection.canonicalCandidatePath!;
      final stagedCandidatePath = p.join(
        stagingDirectory.path,
        p.basename(canonicalCandidatePath),
      );
      stagedManifestPath = p.setExtension(stagedCandidatePath, '.json');
      final journalService = DatabaseRestoreJournalService(
        transactionDirectory: stagingDirectory,
        fileOperations: _journalFileOperations,
      );
      final initialJournal = await journalService.createInitialJournal(
        activeDatabasePath: activePath,
        selectedBackupPath: canonicalCandidatePath,
        stagingDirectoryPath: stagingDirectory.path,
        stagedCandidatePath: stagedCandidatePath,
        stagedManifestPath: stagedManifestPath,
        now: now,
      );
      journalTransaction = DatabaseRestoreJournalTransaction(
        service: journalService,
        journal: initialJournal,
      );

      final safetyBackupPath = p.join(
        stagingDirectory.path,
        'safety-backup-${initialJournal.transactionId}.sqlite',
      );
      await journalTransaction.runOperation(
        operation: DatabaseRestoreJournalOperation.createSafetyBackup,
        mutationKind: DatabaseRestoreJournalMutationKind.create,
        sourcePath: activePath,
        destinationPath: safetyBackupPath,
        action: () async {
          // The destination is declared before VACUUM INTO creates the backup.
          safetyBackup = await session.backupService.createBackup(
            destinationDirectory: stagingDirectory,
            destinationFile: File(safetyBackupPath),
            now: now,
          );
          final safetyVerification = await session.backupService.verifyBackup(
            safetyBackup!,
          );
          if (!safetyVerification.isValid) {
            throw DatabaseRestorePreparationException(
              'The safety backup could not be verified: '
              '${safetyVerification.failureReason ?? 'unknown verification error'}',
            );
          }
          final manifestPath = p.setExtension(safetyBackupPath, '.json');
          await journalTransaction!.recordSafetyBackupVerified(
            evidence: DatabaseRestoreJournalOperationEvidence(
              sourceExists: await _fileOperations.exists(activePath),
              destinationExists: await _fileOperations.exists(safetyBackupPath),
              contentsMatch: true,
              destinationManifestExists: await _fileOperations.exists(
                manifestPath,
              ),
              partialBackupExists: await _fileOperations.exists(
                '$safetyBackupPath.partial',
              ),
              partialManifestExists: await _fileOperations.exists(
                '$manifestPath.partial',
              ),
              safetyBackupVerified: true,
            ),
          );
        },
      );

      await journalTransaction.runOperation(
        operation: DatabaseRestoreJournalOperation.stageCandidateFile,
        mutationKind: DatabaseRestoreJournalMutationKind.copy,
        sourcePath: canonicalCandidatePath,
        destinationPath: stagedCandidatePath,
        action: () => _fileOperations.copyFile(
          canonicalCandidatePath,
          stagedCandidatePath,
        ),
      );
      await journalTransaction.runOperation(
        operation: DatabaseRestoreJournalOperation.stageManifestFile,
        mutationKind: DatabaseRestoreJournalMutationKind.copy,
        sourcePath: p.setExtension(canonicalCandidatePath, '.json'),
        destinationPath: stagedManifestPath,
        action: () => _fileOperations.copyFile(
          p.setExtension(canonicalCandidatePath, '.json'),
          stagedManifestPath!,
        ),
      );

      final stagedValidation = await session.backupService
          .validateRestoreCandidate(File(stagedCandidatePath));
      if (!stagedValidation.isValid) {
        throw DatabaseRestorePreparationException(
          'The staged restore candidate failed validation: '
          '${stagedValidation.failureReason ?? 'unknown validation error'}',
        );
      }

      rollbackPath = await _allocateRollbackPath(
        stagingDirectory.path,
        activePath,
        now,
      );
      await _sessionHost.closeSessionForRestore();
      sessionClosed = true;

      final preservedSidecars = await _replaceActiveDatabase(
        activePath: activePath,
        stagedCandidatePath: stagedCandidatePath,
        rollbackPath: rollbackPath,
        journalTransaction: journalTransaction,
      );

      return DatabaseRestorePreparationResult(
        candidatePath: canonicalCandidatePath,
        activeDatabasePath: activePath,
        safetyBackupPath: safetyBackup!.path,
        rollbackDatabasePath: rollbackPath,
        stagingDirectoryPath: stagingDirectory.path,
        stagedManifestPath: stagedManifestPath,
        preservedSidecarPaths: List.unmodifiable(preservedSidecars),
        journal: journalTransaction.journal,
      );
    } catch (error) {
      // Once the old session is closed, a file-swap failure is handed to the
      // recovery service. The original file may already have been restored by
      // _replaceActiveDatabase, or may still be available at rollbackPath.
      if (recoveryStarted &&
          sessionClosed &&
          _sessionHost.state == DatabaseSessionState.recovering &&
          safetyBackup != null &&
          stagingDirectory != null &&
          stagedManifestPath != null &&
          rollbackPath != null &&
          journalTransaction != null) {
        const sidecarSuffixes = ['-journal', '-wal', '-shm'];
        final preservedSidecars = <String>[];
        for (final suffix in sidecarSuffixes) {
          final path = '$rollbackPath$suffix';
          if (await _fileOperations.exists(path)) {
            preservedSidecars.add(path);
          }
        }
        return DatabaseRestorePreparationResult(
          candidatePath: inspection.canonicalCandidatePath!,
          activeDatabasePath: initialDatabasePath,
          safetyBackupPath: safetyBackup!.path,
          rollbackDatabasePath: rollbackPath,
          stagingDirectoryPath: stagingDirectory.path,
          stagedManifestPath: stagedManifestPath,
          preservedSidecarPaths: List.unmodifiable(preservedSidecars),
          journal: journalTransaction.journal,
          candidateInstalled: false,
          replacementFailureReason: error.toString(),
        );
      }

      if (recoveryStarted &&
          _sessionHost.state == DatabaseSessionState.recovering) {
        _sessionHost.cancelRestoreRecovery();
      }
      if (error is DatabaseRestorePreparationException) rethrow;
      throw DatabaseRestorePreparationException(
        'Could not prepare or replace the database file.',
        cause: error,
      );
    }
  }

  Future<List<String>> _replaceActiveDatabase({
    required String activePath,
    required String stagedCandidatePath,
    required String rollbackPath,
    required DatabaseRestoreJournalTransaction journalTransaction,
  }) async {
    const sidecarSuffixes = ['-journal', '-wal', '-shm'];
    final movedSidecars = <(String original, String preserved)>[];

    try {
      // Sidecars are preserved, never discarded. They are moved only after
      // SQLite has closed its connection to the active database.
      for (final suffix in sidecarSuffixes) {
        final original = '$activePath$suffix';
        if (!await _fileOperations.exists(original)) continue;
        final preserved = '$rollbackPath$suffix';
        final operation = switch (suffix) {
          '-journal' => DatabaseRestoreJournalOperation.preserveJournalSidecar,
          '-wal' => DatabaseRestoreJournalOperation.preserveWalSidecar,
          '-shm' => DatabaseRestoreJournalOperation.preserveShmSidecar,
          _ => throw StateError('Unsupported SQLite sidecar: $suffix'),
        };
        await journalTransaction.runOperation(
          operation: operation,
          mutationKind: DatabaseRestoreJournalMutationKind.rename,
          sourcePath: original,
          destinationPath: preserved,
          action: () => _fileOperations.renameFile(original, preserved),
        );
        movedSidecars.add((original, preserved));
      }

      await journalTransaction.runOperation(
        operation: DatabaseRestoreJournalOperation.preserveOriginalDatabase,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: activePath,
        destinationPath: rollbackPath,
        action: () => _fileOperations.renameFile(activePath, rollbackPath),
      );

      try {
        await journalTransaction.runOperation(
          operation: DatabaseRestoreJournalOperation.installCandidate,
          mutationKind: DatabaseRestoreJournalMutationKind.rename,
          sourcePath: stagedCandidatePath,
          destinationPath: activePath,
          action: () =>
              _fileOperations.renameFile(stagedCandidatePath, activePath),
        );
      } catch (replacementError) {
        Object? rollbackError;
        try {
          final pending = journalTransaction.journal.pendingOperation;
          if (pending != null) {
            await journalTransaction.inspectPendingOperationAfterInspection(
              evidence: await _buildOperationEvidence(pending),
            );
          }
          if (journalTransaction.journal.unresolvedOperations.isNotEmpty ||
              journalTransaction.journal.phase ==
                  DatabaseRestoreJournalPhase.candidateInstalled) {
            throw DatabaseRestorePreparationException(
              'The candidate installation outcome requires quarantine before '
              'rollback.',
              cause: replacementError,
            );
          }
          await journalTransaction.transition(
            DatabaseRestoreJournalPhase.rollingBack,
          );
          await _restoreOriginalFiles(
            activePath: activePath,
            rollbackPath: rollbackPath,
            movedSidecars: movedSidecars,
            journalTransaction: journalTransaction,
          );
        } catch (error) {
          rollbackError = error;
        }
        throw DatabaseRestorePreparationException(
          'The candidate could not be installed at the active database path.',
          cause: replacementError,
          rollbackFailure: rollbackError,
        );
      }

      return movedSidecars.map((entry) => entry.$2).toList(growable: false);
    } catch (error) {
      if (journalTransaction.journal.phase ==
          DatabaseRestoreJournalPhase.preservingOriginal) {
        await _compensateOriginalPreservation(
          activePath: activePath,
          rollbackPath: rollbackPath,
          journalTransaction: journalTransaction,
        );
      }
      rethrow;
    }
  }

  Future<void> _restoreOriginalFiles({
    required String activePath,
    required String rollbackPath,
    required List<(String original, String preserved)> movedSidecars,
    required DatabaseRestoreJournalTransaction journalTransaction,
  }) async {
    await journalTransaction.runOperation(
      operation: DatabaseRestoreJournalOperation.restoreOriginalDatabase,
      mutationKind: DatabaseRestoreJournalMutationKind.rename,
      sourcePath: rollbackPath,
      destinationPath: activePath,
      action: () => _fileOperations.renameFile(rollbackPath, activePath),
    );
    for (final sidecar in movedSidecars.reversed) {
      if (!await _fileOperations.exists(sidecar.$2)) continue;
      if (await _fileOperations.exists(sidecar.$1)) {
        if (await _fileOperations.filesMatch(sidecar.$2, sidecar.$1)) {
          continue;
        }
        throw FileSystemException(
          'Refusing to overwrite an existing SQLite sidecar during rollback.',
          sidecar.$1,
        );
      }
      final operation = switch (_sidecarSuffix(sidecar.$1, activePath)) {
        '-journal' => DatabaseRestoreJournalOperation.restoreJournalSidecar,
        '-wal' => DatabaseRestoreJournalOperation.restoreWalSidecar,
        '-shm' => DatabaseRestoreJournalOperation.restoreShmSidecar,
        _ => throw StateError('Unrecognized original SQLite sidecar.'),
      };
      await journalTransaction.runOperation(
        operation: operation,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: sidecar.$2,
        destinationPath: sidecar.$1,
        action: () => _fileOperations.renameFile(sidecar.$2, sidecar.$1),
      );
    }
    await journalTransaction.transition(
      DatabaseRestoreJournalPhase.originalRestored,
    );
  }

  Future<void> _compensateOriginalPreservation({
    required String activePath,
    required String rollbackPath,
    required DatabaseRestoreJournalTransaction journalTransaction,
  }) async {
    final pending = journalTransaction.journal.pendingOperation;
    if (pending != null) {
      await journalTransaction.inspectPendingOperationAfterInspection(
        evidence: await _buildOperationEvidence(pending),
      );
    }

    final activeExists = await _fileOperations.exists(activePath);
    final rollbackExists = await _fileOperations.exists(rollbackPath);
    if (!activeExists && rollbackExists) {
      await journalTransaction.transition(
        DatabaseRestoreJournalPhase.rollingBack,
      );
      final sidecars = <(String original, String preserved)>[];
      for (final suffix in const ['-journal', '-wal', '-shm']) {
        final original = '$activePath$suffix';
        final preserved = '$rollbackPath$suffix';
        if (await _fileOperations.exists(preserved)) {
          sidecars.add((original, preserved));
        }
      }
      await _restoreOriginalFiles(
        activePath: activePath,
        rollbackPath: rollbackPath,
        movedSidecars: sidecars,
        journalTransaction: journalTransaction,
      );
      return;
    }

    for (final suffix in const ['-journal', '-wal', '-shm']) {
      final original = '$activePath$suffix';
      final preserved = '$rollbackPath$suffix';
      if (!await _fileOperations.exists(preserved) ||
          await _fileOperations.exists(original)) {
        continue;
      }
      await journalTransaction.runOperation(
        operation:
            DatabaseRestoreJournalOperation.undoOriginalSidecarPreservation,
        mutationKind: DatabaseRestoreJournalMutationKind.rename,
        sourcePath: preserved,
        destinationPath: original,
        action: () => _fileOperations.renameFile(preserved, original),
      );
    }
    if (journalTransaction.journal.phase ==
        DatabaseRestoreJournalPhase.preservingOriginal) {
      await journalTransaction.transition(DatabaseRestoreJournalPhase.aborted);
    }
  }

  Future<DatabaseRestoreJournalOperationEvidence> _buildOperationEvidence(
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
    );
  }

  String _sidecarSuffix(String path, String activePath) {
    for (final suffix in const ['-journal', '-wal', '-shm']) {
      if (p.equals(path, '$activePath$suffix')) return suffix;
    }
    throw StateError('Unrecognized SQLite sidecar path: $path');
  }

  Future<Directory> _createStagingDirectory(
    String parentPath,
    DateTime timestamp,
  ) async {
    final stem = '.arqamy-restore-${timestamp.microsecondsSinceEpoch}';
    for (var suffix = 0; suffix < 1000; suffix++) {
      final name = suffix == 0 ? stem : '$stem-$suffix';
      final directory = Directory(p.join(parentPath, name));
      if (await directory.exists()) continue;
      try {
        return await directory.create();
      } on FileSystemException {
        if (await directory.exists()) continue;
        rethrow;
      }
    }
    throw FileSystemException(
      'Could not allocate a unique restore staging directory.',
      parentPath,
    );
  }

  Future<String> _allocateRollbackPath(
    String transactionDirectoryPath,
    String activePath,
    DateTime? now,
  ) async {
    final timestamp = (now ?? DateTime.now()).microsecondsSinceEpoch;
    final stem = p.join(
      transactionDirectoryPath,
      '${p.basename(activePath)}.rollback-$timestamp',
    );
    for (var suffix = 0; suffix < 1000; suffix++) {
      final candidate = suffix == 0 ? stem : '$stem-$suffix';
      final paths = [
        candidate,
        '$candidate-journal',
        '$candidate-wal',
        '$candidate-shm',
      ];
      var available = true;
      for (final path in paths) {
        if (await _fileOperations.exists(path)) {
          available = false;
          break;
        }
      }
      if (available) return candidate;
    }
    throw FileSystemException(
      'Could not allocate a unique database rollback path.',
      activePath,
    );
  }
}
