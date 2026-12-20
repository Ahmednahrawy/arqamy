import 'dart:io';

import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// File-system operations used by the database restore workflow.
///
/// Keeping these operations behind an interface makes destructive restore and
/// rollback paths deterministic to test without changing production behavior.
abstract interface class DatabaseRestoreFileOperations {
  Future<bool> exists(String path);

  Future<String> resolvePath(String path);

  Future<void> copyFile(String sourcePath, String destinationPath);

  Future<void> renameFile(String sourcePath, String destinationPath);

  Future<void> deleteFile(String path);

  Future<int> fileLength(String path);

  Future<bool> filesMatch(String firstPath, String secondPath);
}

/// Production implementation of [DatabaseRestoreFileOperations].
class IoDatabaseRestoreFileOperations implements DatabaseRestoreFileOperations {
  const IoDatabaseRestoreFileOperations();

  @override
  Future<bool> exists(String path) => FileSystemEntity.type(
    path,
  ).then((type) => type == FileSystemEntityType.file);

  @override
  Future<String> resolvePath(String path) => File(path).resolveSymbolicLinks();

  @override
  Future<void> copyFile(String sourcePath, String destinationPath) async {
    await File(sourcePath).copy(destinationPath);
  }

  @override
  Future<void> renameFile(String sourcePath, String destinationPath) async {
    await File(sourcePath).rename(destinationPath);
  }

  @override
  Future<void> deleteFile(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<int> fileLength(String path) => File(path).length();

  @override
  Future<bool> filesMatch(String firstPath, String secondPath) async {
    final firstType = await FileSystemEntity.type(
      firstPath,
      followLinks: false,
    );
    final secondType = await FileSystemEntity.type(
      secondPath,
      followLinks: false,
    );
    if (firstType != FileSystemEntityType.file ||
        secondType != FileSystemEntityType.file) {
      return false;
    }
    final firstDigest = await sha256.bind(File(firstPath).openRead()).first;
    final secondDigest = await sha256.bind(File(secondPath).openRead()).first;
    return firstDigest == secondDigest;
  }
}

/// Final outcome of a complete database restore attempt.
enum DatabaseRestoreOutcome {
  /// The selected backup was installed and its new session validated.
  restored,

  /// Restore failed, but the previous database was successfully recovered.
  rolledBack,

  /// The original database could not be recovered, but the verified safety
  /// backup was successfully opened and published.
  recoveredFromSafetyBackup,

  /// Restore and both recovery attempts failed; access must stay blocked.
  recoveryFailed,
}

/// Structured result returned by a completed restore attempt.
class DatabaseRestoreResult {
  const DatabaseRestoreResult({
    required this.outcome,
    required this.candidatePath,
    this.safetyBackupPath,
    this.failureReason,
    this.rollbackFailureReason,
    this.safetyBackupFailureReason,
    this.rollbackDatabasePath,
  });

  final DatabaseRestoreOutcome outcome;
  final String candidatePath;
  final String? safetyBackupPath;
  final String? failureReason;
  final String? rollbackFailureReason;
  final String? safetyBackupFailureReason;
  final String? rollbackDatabasePath;

  bool get isSafetyBackupRecovered =>
      outcome == DatabaseRestoreOutcome.recoveredFromSafetyBackup;

  bool get isRestored => outcome == DatabaseRestoreOutcome.restored;

  bool get isRolledBack => outcome == DatabaseRestoreOutcome.rolledBack;

  bool get isRecoveryFailed => outcome == DatabaseRestoreOutcome.recoveryFailed;
}

/// Failure categories detected before a restore can begin.
enum DatabaseRestorePreflightFailure {
  candidateMissing,
  activeDatabaseMissing,
  candidateIsActiveDatabase,
  candidateInvalid,
  pathResolutionFailed,
}

/// Result of the non-destructive restore preflight.
class DatabaseRestorePreflightResult {
  const DatabaseRestorePreflightResult._({
    required this.isEligible,
    this.candidateFile,
    this.canonicalCandidatePath,
    this.canonicalActiveDatabasePath,
    this.validation,
    this.failure,
    this.failureReason,
  });

  const DatabaseRestorePreflightResult.success({
    required File candidateFile,
    required String canonicalCandidatePath,
    required String canonicalActiveDatabasePath,
    required DatabaseRestoreCandidateValidationResult validation,
  }) : this._(
         isEligible: true,
         candidateFile: candidateFile,
         canonicalCandidatePath: canonicalCandidatePath,
         canonicalActiveDatabasePath: canonicalActiveDatabasePath,
         validation: validation,
       );

  const DatabaseRestorePreflightResult.failed({
    required DatabaseRestorePreflightFailure failure,
    required String failureReason,
  }) : this._(
         isEligible: false,
         failure: failure,
         failureReason: failureReason,
       );

  final bool isEligible;
  final File? candidateFile;
  final String? canonicalCandidatePath;
  final String? canonicalActiveDatabasePath;
  final DatabaseRestoreCandidateValidationResult? validation;
  final DatabaseRestorePreflightFailure? failure;
  final String? failureReason;
}

/// Performs non-destructive checks before the restore workflow is allowed to
/// create a safety backup or touch the active database.
class DatabaseRestorePreflightService {
  DatabaseRestorePreflightService({
    required FullDatabaseBackupService backupService,
    required String activeDatabasePath,
    DatabaseRestoreFileOperations fileOperations =
        const IoDatabaseRestoreFileOperations(),
  }) : _backupService = backupService,
       _activeDatabasePath = activeDatabasePath,
       _fileOperations = fileOperations;

  final FullDatabaseBackupService _backupService;
  final String _activeDatabasePath;
  final DatabaseRestoreFileOperations _fileOperations;

  Future<DatabaseRestorePreflightResult> inspect(File candidate) async {
    if (!await _fileOperations.exists(candidate.path)) {
      return const DatabaseRestorePreflightResult.failed(
        failure: DatabaseRestorePreflightFailure.candidateMissing,
        failureReason: 'The selected restore candidate does not exist.',
      );
    }

    if (!await _fileOperations.exists(_activeDatabasePath)) {
      return const DatabaseRestorePreflightResult.failed(
        failure: DatabaseRestorePreflightFailure.activeDatabaseMissing,
        failureReason: 'The active database file does not exist.',
      );
    }

    late final String canonicalCandidatePath;
    late final String canonicalActiveDatabasePath;
    try {
      canonicalCandidatePath = await _fileOperations.resolvePath(
        candidate.path,
      );
      canonicalActiveDatabasePath = await _fileOperations.resolvePath(
        _activeDatabasePath,
      );
    } on FileSystemException catch (error) {
      return DatabaseRestorePreflightResult.failed(
        failure: DatabaseRestorePreflightFailure.pathResolutionFailed,
        failureReason:
            'Could not resolve database file paths: ${error.message}',
      );
    }

    if (_comparisonPath(canonicalCandidatePath) ==
        _comparisonPath(canonicalActiveDatabasePath)) {
      return const DatabaseRestorePreflightResult.failed(
        failure: DatabaseRestorePreflightFailure.candidateIsActiveDatabase,
        failureReason:
            'The active database cannot be selected as its own restore candidate.',
      );
    }

    final validation = await _backupService.validateRestoreCandidate(
      File(canonicalCandidatePath),
    );
    if (!validation.isValid) {
      return DatabaseRestorePreflightResult.failed(
        failure: DatabaseRestorePreflightFailure.candidateInvalid,
        failureReason:
            validation.failureReason ?? 'The restore candidate is invalid.',
      );
    }

    return DatabaseRestorePreflightResult.success(
      candidateFile: File(canonicalCandidatePath),
      canonicalCandidatePath: canonicalCandidatePath,
      canonicalActiveDatabasePath: canonicalActiveDatabasePath,
      validation: validation,
    );
  }

  String _comparisonPath(String path) {
    final normalized = p.normalize(p.absolute(path));
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }
}
