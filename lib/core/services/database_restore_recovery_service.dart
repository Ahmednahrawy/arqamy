import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/core/services/database_restore_file_replacement_service.dart';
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
  }) : _sessionHost = sessionHost,
       _backupService = backupService,
       _fileOperations = fileOperations;

  final DatabaseSessionHost _sessionHost;
  final FullDatabaseBackupService _backupService;
  final DatabaseRestoreFileOperations _fileOperations;

  Future<DatabaseRestoreResult> completeRestore(
    DatabaseRestorePreparationResult preparation,
  ) async {
    if (_sessionHost.state != DatabaseSessionState.recovering) {
      throw StateError(
        'Restore publication requires a host that is still recovering.',
      );
    }

    Object? candidateFailure;
    Object? originalRecoveryFailure;
    Object? safetyBackupFailure;
    final stagedCandidateSidecars = <String, String>{};

    if (preparation.candidateInstalled) {
      try {
        // SQLite may consume or delete stale sidecars while the candidate is
        // being inspected. Keep byte-for-byte copies so a failed candidate can
        // still be quarantined with its original sidecars.
        await _preserveActiveSidecarsBeforeValidation(
          preparation,
          stagedCandidateSidecars,
        );
        await _validateBuildAndPublish(preparation.activeDatabasePath);
        await _discardStagedSidecars(stagedCandidateSidecars);
        return DatabaseRestoreResult(
          outcome: DatabaseRestoreOutcome.restored,
          candidatePath: preparation.candidatePath,
          safetyBackupPath: preparation.safetyBackupPath,
          rollbackDatabasePath: preparation.rollbackDatabasePath,
        );
      } catch (error) {
        candidateFailure = error;
      }
    } else {
      candidateFailure = StateError(
        preparation.replacementFailureReason ??
            'The selected candidate could not be installed.',
      );
    }

    try {
      await _recoverOriginalDatabase(
        preparation,
        stagedSidecars: stagedCandidateSidecars,
      );
      return DatabaseRestoreResult(
        outcome: DatabaseRestoreOutcome.rolledBack,
        candidatePath: preparation.candidatePath,
        safetyBackupPath: preparation.safetyBackupPath,
        rollbackDatabasePath: preparation.rollbackDatabasePath,
        failureReason: candidateFailure.toString(),
      );
    } catch (error) {
      originalRecoveryFailure = error;
    }

    try {
      await _recoverSafetyBackup(preparation);
      return DatabaseRestoreResult(
        outcome: DatabaseRestoreOutcome.recoveredFromSafetyBackup,
        candidatePath: preparation.candidatePath,
        safetyBackupPath: preparation.safetyBackupPath,
        rollbackDatabasePath: preparation.rollbackDatabasePath,
        failureReason: candidateFailure.toString(),
        rollbackFailureReason: originalRecoveryFailure.toString(),
      );
    } catch (error) {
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

  Future<void> _validateBuildAndPublish(String databasePath) async {
    final validation = await _backupService.validateDatabaseFile(
      File(databasePath),
    );
    if (!validation.isValid) {
      throw StateError(
        validation.failureReason ?? 'The database file is invalid.',
      );
    }

    DatabaseSession? unpublishedSession;
    try {
      unpublishedSession = await _sessionHost.buildRecoverySession(
        databasePath: databasePath,
      );
      _sessionHost.publishRecoverySession(
        unpublishedSession,
        databasePath: databasePath,
      );
      unpublishedSession = null;
    } catch (_) {
      if (unpublishedSession != null) {
        try {
          await _sessionHost.discardRecoverySession(unpublishedSession);
        } catch (_) {
          // Preserve the original validation, initialization, or publication
          // failure. The host remains recovering and the next fallback can run.
        }
      }
      rethrow;
    }
  }

  Future<void> _recoverOriginalDatabase(
    DatabaseRestorePreparationResult preparation, {
    Map<String, String> stagedSidecars = const <String, String>{},
  }) async {
    final activePath = preparation.activeDatabasePath;

    // A failed file swap may already have put the original file back at the
    // active path. Prefer validating and opening it in place before using the
    // retained rollback copy.
    if (!preparation.candidateInstalled &&
        await _fileOperations.exists(activePath)) {
      try {
        await _copyPreservedSidecars(
          preparation,
          onlyWhenDestinationMissing: true,
        );
        await _validateBuildAndPublish(activePath);
        return;
      } catch (activeOriginalFailure) {
        await _quarantineActiveDatabase(
          preparation,
          label: 'failed-original-active',
        );
        if (!await _fileOperations.exists(preparation.rollbackDatabasePath)) {
          Error.throwWithStackTrace(activeOriginalFailure, StackTrace.current);
        }
      }
    } else {
      await _restoreStagedSidecars(preparation, stagedSidecars);
      await _quarantineActiveDatabase(preparation, label: 'failed-candidate');
    }

    try {
      if (!await _fileOperations.exists(preparation.rollbackDatabasePath)) {
        throw FileSystemException(
          'The preserved original database is unavailable.',
          preparation.rollbackDatabasePath,
        );
      }
      await _fileOperations.copyFile(
        preparation.rollbackDatabasePath,
        activePath,
      );
      await _copyPreservedSidecars(preparation);
      await _validateBuildAndPublish(activePath);
    } catch (_) {
      await _quarantineActiveDatabase(
        preparation,
        label: 'failed-original-recovery',
      );
      rethrow;
    }
  }

  Future<void> _copyPreservedSidecars(
    DatabaseRestorePreparationResult preparation, {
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
      await _fileOperations.copyFile(preservedPath, destination);
    }
  }

  /// Copies sidecars next to the installed candidate before validation.
  /// Validation can otherwise consume or delete stale journal/WAL files,
  /// losing artifacts that must be retained if the candidate fails.
  Future<void> _preserveActiveSidecarsBeforeValidation(
    DatabaseRestorePreparationResult preparation,
    Map<String, String> stagedSidecars,
  ) async {
    final activeSidecars = <String, String>{};
    for (final suffix in const ['-journal', '-wal', '-shm']) {
      final source = '${preparation.activeDatabasePath}$suffix';
      if (await _fileOperations.exists(source)) {
        activeSidecars[suffix] = source;
      }
    }
    if (activeSidecars.isEmpty) return;

    final stagingBase = await _allocateStagingFilePath(
      preparation.stagingDirectoryPath,
      'candidate-sidecars-before-validation',
      '.sqlite',
    );
    for (final entry in activeSidecars.entries) {
      final target = '$stagingBase${entry.key}';
      await _fileOperations.copyFile(entry.value, target);
      stagedSidecars[entry.key] = target;
    }
  }

  /// Best-effort cleanup of temporary sidecar copies after a successful
  /// publish. Retained copies are harmless if cleanup itself fails.
  Future<void> _discardStagedSidecars(
    Map<String, String> stagedSidecars,
  ) async {
    for (final path in stagedSidecars.values) {
      try {
        if (await _fileOperations.exists(path)) {
          await _fileOperations.deleteFile(path);
        }
      } catch (_) {
        // Keep the published restore successful even if cleanup fails.
      }
    }
  }

  /// Restores the pre-validation sidecar bytes beside the failed candidate so
  /// the quarantine step retains exactly what was present before validation.
  Future<void> _restoreStagedSidecars(
    DatabaseRestorePreparationResult preparation,
    Map<String, String> stagedSidecars,
  ) async {
    for (final entry in stagedSidecars.entries) {
      if (!await _fileOperations.exists(entry.value)) continue;
      await _fileOperations.copyFile(
        entry.value,
        '${preparation.activeDatabasePath}${entry.key}',
      );
    }
  }

  Future<void> _recoverSafetyBackup(
    DatabaseRestorePreparationResult preparation,
  ) async {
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

    final stagedSafetyPath = await _allocateStagingFilePath(
      preparation.stagingDirectoryPath,
      'safety-recovery',
      '.sqlite',
    );
    final stagedManifestPath = p.setExtension(stagedSafetyPath, '.json');

    await _fileOperations.copyFile(safetyBackup.path, stagedSafetyPath);
    await _fileOperations.copyFile(
      FullDatabaseBackupService.manifestFileFor(safetyBackup).path,
      stagedManifestPath,
    );

    // The backup validator binds the manifest to the adjacent file name.
    // Update only the staged manifest; the retained safety backup remains
    // byte-for-byte unchanged.
    final stagedManifest = File(stagedManifestPath);
    final manifestData =
        jsonDecode(await stagedManifest.readAsString()) as Map<String, dynamic>;
    manifestData['file_name'] = p.basename(stagedSafetyPath);
    await stagedManifest.writeAsString(
      const JsonEncoder.withIndent('  ').convert(manifestData),
      flush: true,
    );

    final stagedValidation = await _backupService.validateRestoreCandidate(
      File(stagedSafetyPath),
    );
    if (!stagedValidation.isValid) {
      throw StateError(
        stagedValidation.failureReason ??
            'The staged safety backup failed validation.',
      );
    }

    await _quarantineActiveDatabase(
      preparation,
      label: 'failed-original-recovery',
    );

    try {
      await _fileOperations.renameFile(
        stagedSafetyPath,
        preparation.activeDatabasePath,
      );
      await _validateBuildAndPublish(preparation.activeDatabasePath);
    } catch (_) {
      await _quarantineActiveDatabase(
        preparation,
        label: 'failed-safety-recovery',
      );
      rethrow;
    }
  }

  /// Moves the current active file and any SQLite sidecars into the retained
  /// staging directory. Nothing is deleted during recovery.
  Future<void> _quarantineActiveDatabase(
    DatabaseRestorePreparationResult preparation, {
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
      await _fileOperations.renameFile(activePath, targetBase);
    }

    for (final suffix in suffixes) {
      final activeSidecar = '$activePath$suffix';
      if (!await _fileOperations.exists(activeSidecar)) continue;
      await _fileOperations.renameFile(activeSidecar, '$targetBase$suffix');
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
