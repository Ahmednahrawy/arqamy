import 'dart:io';

import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/database/database_session_host.dart';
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
  }) : _sessionHost = sessionHost,
       _fileOperations = fileOperations;

  final DatabaseSessionHost _sessionHost;
  final DatabaseRestoreFileOperations _fileOperations;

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

    try {
      final session = await _sessionHost.beginRestoreRecovery();
      recoveryStarted = true;
      if (!identical(session, initialSession) ||
          _sessionHost.databasePath != initialDatabasePath) {
        throw StateError(
          'The active database session changed during restore preflight.',
        );
      }

      // No application writes can occur after recovery starts. The live
      // database connection remains open while VACUUM INTO creates this copy.
      safetyBackup = await session.backupService.createBackup(
        destinationDirectory: safetyBackupDirectory,
        now: now,
      );
      final safetyVerification = await session.backupService.verifyBackup(
        safetyBackup,
      );
      if (!safetyVerification.isValid) {
        throw DatabaseRestorePreparationException(
          'The safety backup could not be verified: '
          '${safetyVerification.failureReason ?? 'unknown verification error'}',
        );
      }

      final activePath = initialDatabasePath;
      final activeDirectory = p.dirname(activePath);
      stagingDirectory = await _createStagingDirectory(
        activeDirectory,
        now ?? DateTime.now(),
      );

      final stagedCandidatePath = p.join(
        stagingDirectory.path,
        p.basename(inspection.canonicalCandidatePath!),
      );
      stagedManifestPath = p.setExtension(stagedCandidatePath, '.json');

      await _fileOperations.copyFile(
        inspection.canonicalCandidatePath!,
        stagedCandidatePath,
      );
      await _fileOperations.copyFile(
        p.setExtension(inspection.canonicalCandidatePath!, '.json'),
        stagedManifestPath,
      );

      final stagedValidation = await session.backupService
          .validateRestoreCandidate(File(stagedCandidatePath));
      if (!stagedValidation.isValid) {
        throw DatabaseRestorePreparationException(
          'The staged restore candidate failed validation: '
          '${stagedValidation.failureReason ?? 'unknown validation error'}',
        );
      }

      rollbackPath = await _allocateRollbackPath(activePath, now);
      await _sessionHost.closeSessionForRestore();
      sessionClosed = true;

      final preservedSidecars = await _replaceActiveDatabase(
        activePath: activePath,
        stagedCandidatePath: stagedCandidatePath,
        rollbackPath: rollbackPath,
      );

      return DatabaseRestorePreparationResult(
        candidatePath: inspection.canonicalCandidatePath!,
        activeDatabasePath: activePath,
        safetyBackupPath: safetyBackup.path,
        rollbackDatabasePath: rollbackPath,
        stagingDirectoryPath: stagingDirectory.path,
        stagedManifestPath: stagedManifestPath,
        preservedSidecarPaths: List.unmodifiable(preservedSidecars),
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
          rollbackPath != null) {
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
          safetyBackupPath: safetyBackup.path,
          rollbackDatabasePath: rollbackPath,
          stagingDirectoryPath: stagingDirectory.path,
          stagedManifestPath: stagedManifestPath,
          preservedSidecarPaths: List.unmodifiable(preservedSidecars),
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
        await _fileOperations.renameFile(original, preserved);
        movedSidecars.add((original, preserved));
      }

      await _fileOperations.renameFile(activePath, rollbackPath);

      try {
        await _fileOperations.renameFile(stagedCandidatePath, activePath);
      } catch (replacementError) {
        Object? rollbackError;
        try {
          await _fileOperations.renameFile(rollbackPath, activePath);
          for (final sidecar in movedSidecars.reversed) {
            await _fileOperations.renameFile(sidecar.$2, sidecar.$1);
          }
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
      // If the active file was not moved, return any sidecars already moved.
      // If the active file was moved, the inner replacement handler restores it.
      if (await _fileOperations.exists(activePath)) {
        for (final sidecar in movedSidecars.reversed) {
          if (await _fileOperations.exists(sidecar.$2) &&
              !await _fileOperations.exists(sidecar.$1)) {
            await _fileOperations.renameFile(sidecar.$2, sidecar.$1);
          }
        }
      }
      rethrow;
    }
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

  Future<String> _allocateRollbackPath(String activePath, DateTime? now) async {
    final timestamp = (now ?? DateTime.now()).microsecondsSinceEpoch;
    final stem = '$activePath.rollback-$timestamp';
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
