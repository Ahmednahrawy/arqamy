import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

const int _currentFormatVersion = 3;
const int _previousFormatVersion = 2;
const int _oldestFormatVersion = 1;
const Object _notProvided = Object();

enum DatabaseRestoreJournalPhase {
  prepared,
  preservingOriginal,
  originalPreserved,
  installingCandidate,
  candidateInstalled,
  candidateValidated,
  rollingBack,
  originalRestored,
  safetyRecovery,
  safetyRestored,
  sessionPublished,
  completed,
  failed,
  aborted,
}

enum DatabaseRestoreJournalOperation {
  stageCandidateFile,
  stageManifestFile,
  createSafetyBackup,
  preserveOriginalDatabase,
  preserveJournalSidecar,
  preserveWalSidecar,
  preserveShmSidecar,
  undoOriginalSidecarPreservation,
  installCandidate,
  snapshotCandidateJournalSidecar,
  snapshotCandidateWalSidecar,
  snapshotCandidateShmSidecar,
  restoreCandidateJournalSidecar,
  restoreCandidateWalSidecar,
  restoreCandidateShmSidecar,
  quarantineActiveDatabase,
  quarantineJournalSidecar,
  quarantineWalSidecar,
  quarantineShmSidecar,
  restoreOriginalDatabase,
  restoreJournalSidecar,
  restoreWalSidecar,
  restoreShmSidecar,
  restoreSafetyBackup,
  publishRecoverySession,
}

enum DatabaseRestoreJournalErrorCode {
  malformedJournal,
  missingRequiredField,
  invalidTransactionId,
  unsupportedFormatVersion,
  invalidPhase,
  invalidOperation,
  invalidPaths,
  corruptPublishedRevision,
  conflictingRevisions,
  incompletePublication,
  suspiciousArtifacts,
  invalidPhaseTransition,
  staleRevision,
  publicationInProgress,
}

class DatabaseRestoreJournalException implements Exception {
  const DatabaseRestoreJournalException(this.code, this.message);

  final DatabaseRestoreJournalErrorCode code;
  final String message;

  @override
  String toString() => 'DatabaseRestoreJournalException: $message';
}

@immutable
class DatabaseRestoreJournalSidecar {
  const DatabaseRestoreJournalSidecar({
    required this.originalPath,
    required this.preservedPath,
  });

  final String originalPath;
  final String preservedPath;

  Map<String, Object?> toJson() => {
    'originalPath': originalPath,
    'preservedPath': preservedPath,
  };

  factory DatabaseRestoreJournalSidecar.fromJson(Object? value) {
    final map = _requiredMap(value, 'sidecar');
    return DatabaseRestoreJournalSidecar(
      originalPath: _requiredString(map, 'originalPath'),
      preservedPath: _requiredString(map, 'preservedPath'),
    );
  }
}

@immutable
class DatabaseRestoreJournalPendingOperation {
  const DatabaseRestoreJournalPendingOperation({
    required this.operation,
    required this.sourcePath,
    required this.destinationPath,
  });

  final DatabaseRestoreJournalOperation operation;
  final String sourcePath;
  final String destinationPath;

  Map<String, Object?> toJson() => {
    'operation': operation.name,
    'sourcePath': sourcePath,
    'destinationPath': destinationPath,
  };

  factory DatabaseRestoreJournalPendingOperation.fromJson(
    Object? value, {
    int formatVersion = _currentFormatVersion,
  }) {
    final map = _requiredMap(value, 'pendingOperation');
    final operationName = _requiredString(map, 'operation');
    return DatabaseRestoreJournalPendingOperation(
      operation: _parseOperation(operationName, formatVersion: formatVersion),
      sourcePath: _requiredString(map, 'sourcePath'),
      destinationPath: _requiredString(map, 'destinationPath'),
    );
  }
}

@immutable
class DatabaseRestoreJournal {
  DatabaseRestoreJournal({
    required this.formatVersion,
    required this.transactionId,
    required this.activeDatabasePath,
    required this.selectedBackupPath,
    required this.safetyBackupPath,
    required this.originalRollbackDatabasePath,
    required this.transactionDirectoryPath,
    required this.stagingDirectoryPath,
    required this.stagedCandidatePath,
    required this.stagedManifestPath,
    required List<DatabaseRestoreJournalSidecar> originalSidecars,
    required this.phase,
    required this.pendingOperation,
    required List<DatabaseRestoreJournalOperation>
    completedRestorationOperations,
    required List<DatabaseRestoreJournalSidecar> candidateSidecars,
    required List<DatabaseRestoreJournalPendingOperation> unresolvedOperations,
    required this.revision,
    required this.updatedAt,
  }) : originalSidecars = List.unmodifiable(originalSidecars),
       completedRestorationOperations = List.unmodifiable(
         completedRestorationOperations,
       ),
       candidateSidecars = List.unmodifiable(candidateSidecars),
       unresolvedOperations = List.unmodifiable(unresolvedOperations);

  final int formatVersion;
  final String transactionId;
  final String activeDatabasePath;
  final String selectedBackupPath;
  final String? safetyBackupPath;
  final String? originalRollbackDatabasePath;
  final String transactionDirectoryPath;
  final String stagingDirectoryPath;
  final String stagedCandidatePath;
  final String? stagedManifestPath;
  final List<DatabaseRestoreJournalSidecar> originalSidecars;
  final DatabaseRestoreJournalPhase phase;
  final DatabaseRestoreJournalPendingOperation? pendingOperation;
  final List<DatabaseRestoreJournalOperation> completedRestorationOperations;
  final List<DatabaseRestoreJournalSidecar> candidateSidecars;
  final List<DatabaseRestoreJournalPendingOperation> unresolvedOperations;
  final int revision;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'formatVersion': formatVersion,
    'transactionId': transactionId,
    'activeDatabasePath': activeDatabasePath,
    'selectedBackupPath': selectedBackupPath,
    'safetyBackupPath': safetyBackupPath,
    'originalRollbackDatabasePath': originalRollbackDatabasePath,
    'transactionDirectoryPath': transactionDirectoryPath,
    'stagingDirectoryPath': stagingDirectoryPath,
    'stagedCandidatePath': stagedCandidatePath,
    'stagedManifestPath': stagedManifestPath,
    'originalSidecars': originalSidecars.map((item) => item.toJson()).toList(),
    'phase': phase.name,
    'pendingOperation': pendingOperation?.toJson(),
    'completedRestorationOperations': completedRestorationOperations
        .map((operation) => operation.name)
        .toList(),
    'candidateSidecars': candidateSidecars
        .map((item) => item.toJson())
        .toList(),
    'unresolvedOperations': unresolvedOperations
        .map((operation) => operation.toJson())
        .toList(),
    'revision': revision,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  factory DatabaseRestoreJournal.fromJson(Object? value) {
    final map = _requiredMap(value, 'journal');
    final version = _requiredInt(map, 'formatVersion');
    if (version != _currentFormatVersion &&
        version != _previousFormatVersion &&
        version != _oldestFormatVersion) {
      throw DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.unsupportedFormatVersion,
        'Unsupported restore journal format version: $version.',
      );
    }

    final transactionId = _requiredString(map, 'transactionId');
    if (!_isValidTransactionId(transactionId)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidTransactionId,
        'The restore journal transaction ID is invalid.',
      );
    }

    final phaseName = _requiredString(map, 'phase');
    final sidecarsValue = _requiredList(map, 'originalSidecars');
    final pendingValue = _requiredNullableValue(map, 'pendingOperation');
    final completedRestorationOperations = version == _oldestFormatVersion
        ? const <DatabaseRestoreJournalOperation>[]
        : _parseCompletedRestorationOperations(
            _requiredList(map, 'completedRestorationOperations'),
            formatVersion: version,
          );
    final candidateSidecars = version < _currentFormatVersion
        ? const <DatabaseRestoreJournalSidecar>[]
        : _requiredList(
            map,
            'candidateSidecars',
          ).map(DatabaseRestoreJournalSidecar.fromJson).toList();
    final unresolvedOperations = version < _currentFormatVersion
        ? const <DatabaseRestoreJournalPendingOperation>[]
        : _requiredList(
            map,
            'unresolvedOperations',
          ).map(DatabaseRestoreJournalPendingOperation.fromJson).toList();
    final revision = _requiredInt(map, 'revision');
    if (revision < 1) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.malformedJournal,
        'The journal revision must be a positive integer.',
      );
    }

    final updatedAtValue = _requiredString(map, 'updatedAt');
    final updatedAt = DateTime.tryParse(updatedAtValue);
    if (updatedAt == null) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.malformedJournal,
        'The journal updatedAt value is not a valid timestamp.',
      );
    }

    return DatabaseRestoreJournal(
      formatVersion: _currentFormatVersion,
      transactionId: transactionId,
      activeDatabasePath: _requiredString(map, 'activeDatabasePath'),
      selectedBackupPath: _requiredString(map, 'selectedBackupPath'),
      safetyBackupPath: _requiredNullableString(map, 'safetyBackupPath'),
      originalRollbackDatabasePath: _requiredNullableString(
        map,
        'originalRollbackDatabasePath',
      ),
      transactionDirectoryPath: _requiredString(
        map,
        'transactionDirectoryPath',
      ),
      stagingDirectoryPath: _requiredString(map, 'stagingDirectoryPath'),
      stagedCandidatePath: _requiredString(map, 'stagedCandidatePath'),
      stagedManifestPath: _requiredNullableString(map, 'stagedManifestPath'),
      originalSidecars: sidecarsValue
          .map(DatabaseRestoreJournalSidecar.fromJson)
          .toList(),
      phase: _parsePhase(phaseName, formatVersion: version),
      pendingOperation: pendingValue == null
          ? null
          : DatabaseRestoreJournalPendingOperation.fromJson(
              pendingValue,
              formatVersion: version,
            ),
      completedRestorationOperations: completedRestorationOperations,
      candidateSidecars: candidateSidecars,
      unresolvedOperations: unresolvedOperations,
      revision: revision,
      updatedAt: updatedAt,
    );
  }

  DatabaseRestoreJournal copyWith({
    int? formatVersion,
    String? transactionId,
    String? activeDatabasePath,
    String? selectedBackupPath,
    Object? safetyBackupPath = _notProvided,
    Object? originalRollbackDatabasePath = _notProvided,
    String? transactionDirectoryPath,
    String? stagingDirectoryPath,
    String? stagedCandidatePath,
    Object? stagedManifestPath = _notProvided,
    List<DatabaseRestoreJournalSidecar>? originalSidecars,
    DatabaseRestoreJournalPhase? phase,
    Object? pendingOperation = _notProvided,
    List<DatabaseRestoreJournalOperation>? completedRestorationOperations,
    List<DatabaseRestoreJournalSidecar>? candidateSidecars,
    List<DatabaseRestoreJournalPendingOperation>? unresolvedOperations,
    int? revision,
    DateTime? updatedAt,
  }) => DatabaseRestoreJournal(
    formatVersion: formatVersion ?? this.formatVersion,
    transactionId: transactionId ?? this.transactionId,
    activeDatabasePath: activeDatabasePath ?? this.activeDatabasePath,
    selectedBackupPath: selectedBackupPath ?? this.selectedBackupPath,
    safetyBackupPath: identical(safetyBackupPath, _notProvided)
        ? this.safetyBackupPath
        : safetyBackupPath as String?,
    originalRollbackDatabasePath:
        identical(originalRollbackDatabasePath, _notProvided)
        ? this.originalRollbackDatabasePath
        : originalRollbackDatabasePath as String?,
    transactionDirectoryPath:
        transactionDirectoryPath ?? this.transactionDirectoryPath,
    stagingDirectoryPath: stagingDirectoryPath ?? this.stagingDirectoryPath,
    stagedCandidatePath: stagedCandidatePath ?? this.stagedCandidatePath,
    stagedManifestPath: identical(stagedManifestPath, _notProvided)
        ? this.stagedManifestPath
        : stagedManifestPath as String?,
    originalSidecars: originalSidecars ?? this.originalSidecars,
    phase: phase ?? this.phase,
    pendingOperation: identical(pendingOperation, _notProvided)
        ? this.pendingOperation
        : pendingOperation as DatabaseRestoreJournalPendingOperation?,
    completedRestorationOperations:
        completedRestorationOperations ?? this.completedRestorationOperations,
    candidateSidecars: candidateSidecars ?? this.candidateSidecars,
    unresolvedOperations: unresolvedOperations ?? this.unresolvedOperations,
    revision: revision ?? this.revision,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

@immutable
class DatabaseRestoreJournalRevision {
  const DatabaseRestoreJournalRevision({
    required this.revision,
    required this.nonce,
    required this.file,
  });

  final int revision;
  final String nonce;
  final File file;
}

@immutable
class DatabaseRestoreJournalDiscovery {
  DatabaseRestoreJournalDiscovery({
    required List<DatabaseRestoreJournalRevision> publishedRevisions,
    required List<String> incompleteTemporaryFiles,
    required List<String> claimFiles,
    required List<String> suspiciousArtifacts,
  }) : publishedRevisions = List.unmodifiable(publishedRevisions),
       incompleteTemporaryFiles = List.unmodifiable(incompleteTemporaryFiles),
       claimFiles = List.unmodifiable(claimFiles),
       suspiciousArtifacts = List.unmodifiable(suspiciousArtifacts);

  final List<DatabaseRestoreJournalRevision> publishedRevisions;
  final List<String> incompleteTemporaryFiles;
  final List<String> claimFiles;
  final List<String> suspiciousArtifacts;
}

abstract interface class DatabaseRestoreJournalFileOperations {
  Future<List<FileSystemEntity>> list(Directory directory);

  Future<FileSystemEntityType> type(String path);

  Future<String> readAsString(String path);

  Future<void> writeAndFlush(String path, String contents);

  Future<void> createExclusiveFile(String path);

  Future<void> createDirectory(String path);

  Future<void> renameFile(String sourcePath, String destinationPath);

  Future<void> deleteFile(String path);
}

class IoDatabaseRestoreJournalFileOperations
    implements DatabaseRestoreJournalFileOperations {
  const IoDatabaseRestoreJournalFileOperations();

  @override
  Future<List<FileSystemEntity>> list(Directory directory) =>
      directory.list(followLinks: false).toList();

  @override
  Future<FileSystemEntityType> type(String path) =>
      FileSystemEntity.type(path, followLinks: false);

  @override
  Future<String> readAsString(String path) => File(path).readAsString();

  @override
  Future<void> writeAndFlush(String path, String contents) async {
    final file = File(path);
    await file.create(exclusive: true);
    final handle = await file.open(mode: FileMode.writeOnly);
    try {
      await handle.writeString(contents, encoding: utf8);
      await handle.flush();
    } finally {
      await handle.close();
    }
  }

  @override
  Future<void> createExclusiveFile(String path) async {
    await File(path).create(exclusive: true);
  }

  @override
  Future<void> createDirectory(String path) async {
    await Directory(path).create(recursive: true);
  }

  @override
  Future<void> renameFile(String sourcePath, String destinationPath) async {
    await File(sourcePath).rename(destinationPath);
  }

  @override
  Future<void> deleteFile(String path) async {
    await File(path).delete();
  }
}

/// Persists immutable, complete revisions for a single restore transaction.
///
/// Published files have unique revisioned names. The previous revision is
/// never renamed over or deleted; temporary files are ignored by discovery.
class DatabaseRestoreJournalService {
  DatabaseRestoreJournalService({
    required Directory transactionDirectory,
    DatabaseRestoreJournalFileOperations fileOperations =
        const IoDatabaseRestoreJournalFileOperations(),
    Uuid uuid = const Uuid(),
    DateTime Function()? clock,
  }) : _transactionDirectory = Directory(
         p.normalize(p.absolute(transactionDirectory.path)),
       ),
       _fileOperations = fileOperations,
       _uuid = uuid,
       _clock = clock ?? DateTime.now;

  final Directory _transactionDirectory;
  final DatabaseRestoreJournalFileOperations _fileOperations;
  final Uuid _uuid;
  final DateTime Function() _clock;

  Future<DatabaseRestoreJournal> createInitialJournal({
    required String activeDatabasePath,
    required String selectedBackupPath,
    required String stagingDirectoryPath,
    required String stagedCandidatePath,
    String? stagedManifestPath,
    String? transactionId,
    DateTime? now,
  }) async {
    final id = transactionId ?? _uuid.v4();
    if (!_isValidTransactionId(id)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidTransactionId,
        'The restore journal transaction ID is invalid.',
      );
    }
    await _prepareTransactionDirectory();
    final journal = DatabaseRestoreJournal(
      formatVersion: _currentFormatVersion,
      transactionId: id,
      activeDatabasePath: activeDatabasePath,
      selectedBackupPath: selectedBackupPath,
      safetyBackupPath: null,
      originalRollbackDatabasePath: null,
      transactionDirectoryPath: _transactionDirectory.path,
      stagingDirectoryPath: stagingDirectoryPath,
      stagedCandidatePath: stagedCandidatePath,
      stagedManifestPath: stagedManifestPath,
      originalSidecars: const [],
      phase: DatabaseRestoreJournalPhase.prepared,
      pendingOperation: null,
      completedRestorationOperations: const [],
      candidateSidecars: const [],
      unresolvedOperations: const [],
      revision: 1,
      updatedAt: (now ?? _clock()).toUtc(),
    );
    await _validateJournal(
      journal,
      expectedActiveDatabasePath: activeDatabasePath,
      expectedTransactionDirectory: _transactionDirectory.path,
    );
    await _persist(journal, expectedPreviousJournal: null);
    return journal;
  }

  Future<DatabaseRestoreJournal?> loadLatestPublishedJournal({
    required String transactionId,
    required String expectedActiveDatabasePath,
    required String expectedTransactionDirectory,
  }) async {
    if (!_isValidTransactionId(transactionId)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidTransactionId,
        'The restore journal transaction ID is invalid.',
      );
    }
    _ensureExpectedDirectory(expectedTransactionDirectory);
    final discovery = await _discover(transactionId);
    if (discovery.suspiciousArtifacts.isNotEmpty) {
      throw DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.suspiciousArtifacts,
        'Suspicious restore journal artifacts were found: '
        '${discovery.suspiciousArtifacts.join(', ')}.',
      );
    }
    if (discovery.publishedRevisions.isEmpty) {
      if (discovery.incompleteTemporaryFiles.isNotEmpty ||
          discovery.claimFiles.isNotEmpty) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.incompletePublication,
          'An incomplete restore journal publication exists without a '
          'published revision.',
        );
      }
      return null;
    }

    final revisions = discovery.publishedRevisions;
    _throwOnConflictingRevisions(revisions);

    final latest = revisions.last;
    final fileType = await _fileOperations.type(latest.file.path);
    if (fileType == FileSystemEntityType.link ||
        fileType != FileSystemEntityType.file) {
      throw DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'Published journal artifact is not a regular file: '
        '${latest.file.path}.',
      );
    }

    final contents = await _fileOperations.readAsString(latest.file.path);

    final Object? decoded;
    try {
      decoded = jsonDecode(contents);
    } on FormatException catch (error) {
      throw DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.corruptPublishedRevision,
        'Published journal revision ${latest.revision} is malformed: '
        '${error.message}.',
      );
    }

    final journal = DatabaseRestoreJournal.fromJson(decoded);
    if (journal.transactionId != transactionId ||
        journal.revision != latest.revision) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.corruptPublishedRevision,
        'Published journal filename and contents do not match.',
      );
    }
    await _validateJournal(
      journal,
      expectedActiveDatabasePath: expectedActiveDatabasePath,
      expectedTransactionDirectory: expectedTransactionDirectory,
    );
    return journal;
  }

  Future<DatabaseRestoreJournalDiscovery> listPublishedRevisions({
    required String transactionId,
  }) async {
    if (!_isValidTransactionId(transactionId)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidTransactionId,
        'The restore journal transaction ID is invalid.',
      );
    }
    return _discover(transactionId);
  }

  Future<void> validateJournal(
    DatabaseRestoreJournal journal, {
    required String expectedActiveDatabasePath,
    required String expectedTransactionDirectory,
  }) => _validateJournal(
    journal,
    expectedActiveDatabasePath: expectedActiveDatabasePath,
    expectedTransactionDirectory: expectedTransactionDirectory,
  );

  Future<DatabaseRestoreJournal> recordSafetyBackupCreated(
    DatabaseRestoreJournal journal,
    String safetyBackupPath, {
    DateTime? now,
  }) async {
    if (journal.pendingOperation != null ||
        journal.safetyBackupPath != null ||
        journal.phase == DatabaseRestoreJournalPhase.installingCandidate ||
        journal.phase == DatabaseRestoreJournalPhase.candidateInstalled ||
        journal.phase == DatabaseRestoreJournalPhase.candidateValidated ||
        journal.phase == DatabaseRestoreJournalPhase.rollingBack ||
        journal.phase == DatabaseRestoreJournalPhase.originalRestored ||
        journal.phase == DatabaseRestoreJournalPhase.safetyRecovery ||
        journal.phase == DatabaseRestoreJournalPhase.safetyRestored ||
        journal.phase == DatabaseRestoreJournalPhase.sessionPublished ||
        journal.phase == DatabaseRestoreJournalPhase.completed ||
        journal.phase == DatabaseRestoreJournalPhase.failed) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'A safety backup cannot be recorded in the current journal state.',
      );
    }
    final updated = journal.copyWith(
      safetyBackupPath: safetyBackupPath,
      revision: journal.revision + 1,
      updatedAt: (now ?? _clock()).toUtc(),
    );
    await _persistUpdate(journal, updated);
    return updated;
  }

  Future<DatabaseRestoreJournal> transitionPhase(
    DatabaseRestoreJournal journal,
    DatabaseRestoreJournalPhase nextPhase, {
    DateTime? now,
  }) async {
    if ((journal.pendingOperation != null &&
            nextPhase != DatabaseRestoreJournalPhase.failed) ||
        !_isValidPhaseTransition(journal.phase, nextPhase)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'The requested restore journal phase transition is not valid.',
      );
    }
    if (nextPhase == DatabaseRestoreJournalPhase.originalRestored &&
        !_hasCompletedOriginalRestoration(journal)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'The original database and every recorded sidecar must be restored '
        'before leaving the rollback phase.',
      );
    }
    final updated = journal.copyWith(
      phase: nextPhase,
      revision: journal.revision + 1,
      updatedAt: (now ?? _clock()).toUtc(),
    );
    await _persistUpdate(journal, updated);
    return updated;
  }

  Future<DatabaseRestoreJournal> recordPendingOperation(
    DatabaseRestoreJournal journal,
    DatabaseRestoreJournalPendingOperation operation, {
    DateTime? now,
  }) async {
    if (journal.pendingOperation != null) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'A journal operation is already pending.',
      );
    }
    final nextPhase = _phaseForPendingOperation(journal.phase, operation);
    final rollbackPath =
        operation.operation ==
            DatabaseRestoreJournalOperation.preserveOriginalDatabase
        ? operation.destinationPath
        : journal.originalRollbackDatabasePath;
    final updated = journal.copyWith(
      phase: nextPhase,
      pendingOperation: operation,
      originalRollbackDatabasePath: rollbackPath,
      revision: journal.revision + 1,
      updatedAt: (now ?? _clock()).toUtc(),
    );
    await _persistUpdate(journal, updated);
    return updated;
  }

  /// Retains an operation whose filesystem outcome is uncertain while
  /// allowing a separately journaled compensating operation to proceed.
  Future<DatabaseRestoreJournal> retainPendingOperationForInspection(
    DatabaseRestoreJournal journal, {
    DateTime? now,
  }) async {
    final pending = journal.pendingOperation;
    if (pending == null) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'There is no pending operation to retain.',
      );
    }
    final updated = journal.copyWith(
      pendingOperation: null,
      unresolvedOperations: [...journal.unresolvedOperations, pending],
      revision: journal.revision + 1,
      updatedAt: (now ?? _clock()).toUtc(),
    );
    await _persistUpdate(journal, updated);
    return updated;
  }

  Future<DatabaseRestoreJournal> completePendingOperation(
    DatabaseRestoreJournal journal, {
    DateTime? now,
  }) async {
    final operation = journal.pendingOperation;
    if (operation == null ||
        journal.phase == DatabaseRestoreJournalPhase.failed) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'The pending journal operation cannot be completed in this state.',
      );
    }

    var sidecars = journal.originalSidecars;
    var candidateSidecars = journal.candidateSidecars;
    var completedRestorations = journal.completedRestorationOperations;
    String? safetyBackupPath = journal.safetyBackupPath;
    if (_isPreserveSidecar(operation.operation)) {
      if (sidecars.any((item) => item.originalPath == operation.sourcePath)) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPaths,
          'The original sidecar is already recorded.',
        );
      }
      sidecars = [
        ...sidecars,
        DatabaseRestoreJournalSidecar(
          originalPath: operation.sourcePath,
          preservedPath: operation.destinationPath,
        ),
      ];
    }
    if (_isCandidateSidecarSnapshot(operation.operation)) {
      final suffix = _sidecarSuffixForOperation(operation.operation);
      if (candidateSidecars.any(
        (item) => _samePath(item.originalPath, operation.sourcePath),
      )) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPaths,
          'The candidate sidecar snapshot is already recorded.',
        );
      }
      candidateSidecars = [
        ...candidateSidecars,
        DatabaseRestoreJournalSidecar(
          originalPath: operation.sourcePath,
          preservedPath: operation.destinationPath,
        ),
      ];
      if (suffix == null) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidOperation,
          'The candidate sidecar operation is invalid.',
        );
      }
    }
    if (_isOriginalRestoreOperation(operation.operation)) {
      if (!completedRestorations.contains(operation.operation)) {
        completedRestorations = [...completedRestorations, operation.operation];
      }
      if (_isRestoreSidecar(operation.operation) &&
          !journal.originalSidecars.any(
            (sidecar) => _sidecarRestoreMatches(operation.operation, sidecar),
          )) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPaths,
          'A sidecar restoration operation is not recorded in the journal.',
        );
      }
    }

    final nextPhase = switch (operation.operation) {
      DatabaseRestoreJournalOperation.createSafetyBackup => journal.phase,
      DatabaseRestoreJournalOperation.preserveOriginalDatabase =>
        DatabaseRestoreJournalPhase.originalPreserved,
      DatabaseRestoreJournalOperation.stageCandidateFile ||
      DatabaseRestoreJournalOperation.stageManifestFile ||
      DatabaseRestoreJournalOperation.undoOriginalSidecarPreservation ||
      DatabaseRestoreJournalOperation.preserveJournalSidecar ||
      DatabaseRestoreJournalOperation.preserveWalSidecar ||
      DatabaseRestoreJournalOperation.preserveShmSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateJournalSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateWalSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateShmSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateJournalSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateWalSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateShmSidecar ||
      DatabaseRestoreJournalOperation.quarantineActiveDatabase ||
      DatabaseRestoreJournalOperation.quarantineJournalSidecar ||
      DatabaseRestoreJournalOperation.quarantineWalSidecar ||
      DatabaseRestoreJournalOperation.quarantineShmSidecar => journal.phase,
      DatabaseRestoreJournalOperation.installCandidate =>
        DatabaseRestoreJournalPhase.candidateInstalled,
      DatabaseRestoreJournalOperation.restoreOriginalDatabase =>
        DatabaseRestoreJournalPhase.rollingBack,
      DatabaseRestoreJournalOperation.restoreJournalSidecar ||
      DatabaseRestoreJournalOperation.restoreWalSidecar ||
      DatabaseRestoreJournalOperation.restoreShmSidecar => journal.phase,
      DatabaseRestoreJournalOperation.restoreSafetyBackup =>
        DatabaseRestoreJournalPhase.safetyRestored,
      DatabaseRestoreJournalOperation.publishRecoverySession =>
        DatabaseRestoreJournalPhase.sessionPublished,
    };

    if (operation.operation ==
        DatabaseRestoreJournalOperation.createSafetyBackup) {
      safetyBackupPath = operation.destinationPath;
    }
    final updated = journal.copyWith(
      phase: nextPhase,
      pendingOperation: null,
      originalSidecars: sidecars,
      completedRestorationOperations: completedRestorations,
      candidateSidecars: candidateSidecars,
      safetyBackupPath: safetyBackupPath,
      revision: journal.revision + 1,
      updatedAt: (now ?? _clock()).toUtc(),
    );
    await _persistUpdate(journal, updated);
    return updated;
  }

  Future<void> _persistUpdate(
    DatabaseRestoreJournal current,
    DatabaseRestoreJournal updated,
  ) async {
    if (updated.revision != current.revision + 1) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.staleRevision,
        'Journal revisions must increase by exactly one.',
      );
    }
    await _validateJournal(
      updated,
      expectedActiveDatabasePath: current.activeDatabasePath,
      expectedTransactionDirectory: _transactionDirectory.path,
    );
    await _persist(updated, expectedPreviousJournal: current);
  }

  Future<void> _persist(
    DatabaseRestoreJournal journal, {
    required DatabaseRestoreJournal? expectedPreviousJournal,
  }) async {
    await _prepareTransactionDirectory();
    final claimPath = p.join(
      _transactionDirectory.path,
      _claimFileName(journal.transactionId, journal.revision),
    );
    try {
      await _fileOperations.createExclusiveFile(claimPath);
    } on FileSystemException {
      final type = await _fileOperations.type(claimPath);
      if (type != FileSystemEntityType.notFound) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.publicationInProgress,
          'Another publisher or an incomplete publication holds this '
          'journal revision.',
        );
      }
      rethrow;
    }

    try {
      final discovery = await _discover(journal.transactionId);
      if (discovery.suspiciousArtifacts.isNotEmpty) {
        throw DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.suspiciousArtifacts,
          'Suspicious restore journal artifacts were found: '
          '${discovery.suspiciousArtifacts.join(', ')}.',
        );
      }
      _throwOnConflictingRevisions(discovery.publishedRevisions);
      final revisions = discovery.publishedRevisions;
      if (expectedPreviousJournal == null) {
        if (revisions.isNotEmpty || journal.revision != 1) {
          throw const DatabaseRestoreJournalException(
            DatabaseRestoreJournalErrorCode.conflictingRevisions,
            'An initial journal already exists or has an invalid revision.',
          );
        }
      } else {
        final expectedPreviousRevision = expectedPreviousJournal.revision;
        if (revisions.isEmpty ||
            revisions.last.revision != expectedPreviousRevision ||
            journal.revision != expectedPreviousRevision + 1) {
          throw const DatabaseRestoreJournalException(
            DatabaseRestoreJournalErrorCode.staleRevision,
            'The journal changed since this update was created.',
          );
        }
        final latestJournal = await loadLatestPublishedJournal(
          transactionId: journal.transactionId,
          expectedActiveDatabasePath: journal.activeDatabasePath,
          expectedTransactionDirectory: _transactionDirectory.path,
        );
        if (latestJournal == null ||
            latestJournal.revision != expectedPreviousRevision ||
            latestJournal.transactionId != journal.transactionId ||
            jsonEncode(latestJournal.toJson()) !=
                jsonEncode(expectedPreviousJournal.toJson())) {
          throw const DatabaseRestoreJournalException(
            DatabaseRestoreJournalErrorCode.staleRevision,
            'The latest published journal does not match the expected revision.',
          );
        }
      }

      await _validateJournal(
        journal,
        expectedActiveDatabasePath: journal.activeDatabasePath,
        expectedTransactionDirectory: _transactionDirectory.path,
      );
      final nonce = _uuid.v4().replaceAll('-', '');
      final stem =
          'database-restore-journal-${journal.transactionId}-r'
          '${journal.revision.toString().padLeft(12, '0')}';
      final temporaryPath = p.join(
        _transactionDirectory.path,
        '$stem-$nonce.tmp',
      );
      final publishedPath = p.join(
        _transactionDirectory.path,
        '$stem-$nonce.json',
      );

      await _fileOperations.writeAndFlush(
        temporaryPath,
        jsonEncode(journal.toJson()),
      );
      final destinationType = await _fileOperations.type(publishedPath);
      if (destinationType != FileSystemEntityType.notFound) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.conflictingRevisions,
          'The unique journal publication path is already in use.',
        );
      }
      await _fileOperations.renameFile(temporaryPath, publishedPath);
    } finally {
      await _fileOperations.deleteFile(claimPath);
    }
  }

  Future<DatabaseRestoreJournalDiscovery> _discover(
    String transactionId,
  ) async {
    await _assertNoSymlinkComponents(_transactionDirectory.path);
    final directoryType = await _fileOperations.type(
      _transactionDirectory.path,
    );
    if (directoryType == FileSystemEntityType.notFound) {
      return DatabaseRestoreJournalDiscovery(
        publishedRevisions: const [],
        incompleteTemporaryFiles: const [],
        claimFiles: const [],
        suspiciousArtifacts: const [],
      );
    }
    if (directoryType != FileSystemEntityType.directory) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'The restore transaction path is not a regular directory.',
      );
    }
    final prefix = 'database-restore-journal-$transactionId-';
    final publishedPattern = RegExp(
      '^${RegExp.escape(prefix)}r([0-9]{12,})-([0-9a-f]{32})\\.json\$',
    );
    final temporaryPattern = RegExp(
      '^${RegExp.escape(prefix)}r([0-9]{12,})-([0-9a-f]{32})\\.tmp\$',
    );
    final claimPattern = RegExp(
      '^${RegExp.escape(prefix)}r([0-9]{12,})\\.claim\$',
    );
    final published = <DatabaseRestoreJournalRevision>[];
    final incomplete = <String>[];
    final claims = <String>[];
    final suspicious = <String>[];

    for (final entity in await _fileOperations.list(_transactionDirectory)) {
      final name = p.basename(entity.path);
      if (!_hasTransactionPrefix(name, prefix)) continue;
      final publishedMatch = publishedPattern.firstMatch(name);
      final temporaryMatch = temporaryPattern.firstMatch(name);
      final claimMatch = claimPattern.firstMatch(name);
      final type = await _fileOperations.type(entity.path);
      if (publishedMatch != null) {
        final revision = int.tryParse(publishedMatch.group(1)!);
        if (revision == null ||
            revision < 1 ||
            type != FileSystemEntityType.file) {
          suspicious.add(entity.path);
        } else {
          published.add(
            DatabaseRestoreJournalRevision(
              revision: revision,
              nonce: publishedMatch.group(2)!,
              file: File(entity.path),
            ),
          );
        }
      } else if (temporaryMatch != null) {
        final revision = int.tryParse(temporaryMatch.group(1)!);
        if (revision == null ||
            revision < 1 ||
            type != FileSystemEntityType.file) {
          suspicious.add(entity.path);
        } else {
          incomplete.add(entity.path);
        }
      } else if (claimMatch != null) {
        final revision = int.tryParse(claimMatch.group(1)!);
        if (revision == null ||
            revision < 1 ||
            type != FileSystemEntityType.file) {
          suspicious.add(entity.path);
        } else {
          claims.add(entity.path);
        }
      } else {
        suspicious.add(entity.path);
      }
    }
    published.sort((left, right) => left.revision.compareTo(right.revision));
    incomplete.sort();
    claims.sort();
    suspicious.sort();
    return DatabaseRestoreJournalDiscovery(
      publishedRevisions: published,
      incompleteTemporaryFiles: incomplete,
      claimFiles: claims,
      suspiciousArtifacts: suspicious,
    );
  }

  Future<void> _prepareTransactionDirectory() async {
    await _assertNoSymlinkComponents(_transactionDirectory.path);
    final type = await _fileOperations.type(_transactionDirectory.path);
    if (type == FileSystemEntityType.notFound) {
      await _fileOperations.createDirectory(_transactionDirectory.path);
    } else if (type != FileSystemEntityType.directory) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'The restore transaction path is not a directory.',
      );
    }
    await _assertNoSymlinkComponents(_transactionDirectory.path);
  }

  Future<void> _validateJournal(
    DatabaseRestoreJournal journal, {
    required String expectedActiveDatabasePath,
    required String expectedTransactionDirectory,
  }) async {
    _ensureExpectedDirectory(expectedTransactionDirectory);
    if (journal.formatVersion != _currentFormatVersion) {
      throw DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.unsupportedFormatVersion,
        'Unsupported restore journal format version: '
        '${journal.formatVersion}.',
      );
    }
    if (!_isValidTransactionId(journal.transactionId)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidTransactionId,
        'The restore journal transaction ID is invalid.',
      );
    }
    if (!_samePath(journal.activeDatabasePath, expectedActiveDatabasePath)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'The active database path does not match the expected database.',
      );
    }
    if (!_samePath(
      journal.transactionDirectoryPath,
      expectedTransactionDirectory,
    )) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'The journal transaction directory does not match the expected '
        'directory.',
      );
    }
    if (journal.revision < 1) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.malformedJournal,
        'The journal revision must be a positive integer.',
      );
    }
    if (journal.completedRestorationOperations.toSet().length !=
            journal.completedRestorationOperations.length ||
        journal.completedRestorationOperations.any(
          (operation) => !_isOriginalRestoreOperation(operation),
        )) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.malformedJournal,
        'Completed restoration operations must be unique restore operations.',
      );
    }
    if (journal.completedRestorationOperations.contains(
          DatabaseRestoreJournalOperation.restoreOriginalDatabase,
        ) &&
        journal.originalRollbackDatabasePath == null) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'The original database restoration has no rollback artifact path.',
      );
    }
    if (journal.completedRestorationOperations.any(_isRestoreSidecar) &&
        !journal.completedRestorationOperations.contains(
          DatabaseRestoreJournalOperation.restoreOriginalDatabase,
        )) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.malformedJournal,
        'SQLite sidecars cannot be restored before the original database.',
      );
    }
    for (final operation in journal.completedRestorationOperations.where(
      _isRestoreSidecar,
    )) {
      if (!journal.originalSidecars.any(
        (sidecar) => _sidecarRestoreMatches(operation, sidecar),
      )) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPaths,
          'A completed sidecar restoration is not recorded in the journal.',
        );
      }
    }
    if (journal.phase == DatabaseRestoreJournalPhase.originalRestored &&
        !_hasCompletedOriginalRestoration(journal)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.malformedJournal,
        'The original-restored phase is missing completed restoration '
        'operations.',
      );
    }

    _requireAbsolutePath(journal.activeDatabasePath);
    _requireAbsolutePath(journal.selectedBackupPath);
    _requireAbsolutePath(journal.transactionDirectoryPath);
    _requireAbsolutePath(journal.stagingDirectoryPath);
    _requireAbsolutePath(journal.stagedCandidatePath);
    _requireInside(
      journal.stagingDirectoryPath,
      expectedTransactionDirectory,
      'stagingDirectoryPath',
    );
    _requireInside(
      journal.stagedCandidatePath,
      journal.stagingDirectoryPath,
      'stagedCandidatePath',
      allowRoot: false,
    );
    if (journal.stagedManifestPath != null) {
      _requireAbsolutePath(journal.stagedManifestPath!);
      _requireInside(
        journal.stagedManifestPath!,
        journal.stagingDirectoryPath,
        'stagedManifestPath',
        allowRoot: false,
      );
    }
    if (journal.safetyBackupPath != null) {
      _requireAbsolutePath(journal.safetyBackupPath!);
      _requireInside(
        journal.safetyBackupPath!,
        expectedTransactionDirectory,
        'safetyBackupPath',
        allowRoot: false,
      );
    }
    if (journal.originalRollbackDatabasePath != null) {
      _requireAbsolutePath(journal.originalRollbackDatabasePath!);
      _requireInside(
        journal.originalRollbackDatabasePath!,
        expectedTransactionDirectory,
        'originalRollbackDatabasePath',
        allowRoot: false,
      );
    }

    final seenSidecars = <String>{};
    for (final sidecar in journal.originalSidecars) {
      final suffix = _sidecarSuffixForPath(
        sidecar.originalPath,
        journal.activeDatabasePath,
      );
      if (suffix == null ||
          !_samePath(
            sidecar.originalPath,
            '${journal.activeDatabasePath}$suffix',
          )) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPaths,
          'An original sidecar path is not a SQLite sidecar of the active '
          'database.',
        );
      }
      _requireAbsolutePath(sidecar.preservedPath);
      _requireInside(
        sidecar.preservedPath,
        expectedTransactionDirectory,
        'preservedSidecarPath',
        allowRoot: false,
      );
      final key = _pathKey(sidecar.originalPath);
      if (!seenSidecars.add(key)) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPaths,
          'The journal contains a duplicate original sidecar.',
        );
      }
    }
    final seenCandidateSidecars = <String>{};
    for (final sidecar in journal.candidateSidecars) {
      final suffix = _sidecarSuffixForPath(
        sidecar.originalPath,
        journal.activeDatabasePath,
      );
      if (suffix == null ||
          !_samePath(
            sidecar.originalPath,
            '${journal.activeDatabasePath}$suffix',
          )) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPaths,
          'A candidate sidecar path is not a SQLite sidecar of the active '
          'database.',
        );
      }
      _requireInside(
        sidecar.preservedPath,
        expectedTransactionDirectory,
        'candidateSidecarPath',
        allowRoot: false,
      );
      if (!seenCandidateSidecars.add(_pathKey(sidecar.originalPath))) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPaths,
          'The journal contains a duplicate candidate sidecar.',
        );
      }
    }

    _validatePendingOperation(journal, expectedTransactionDirectory);
    for (final operation in journal.unresolvedOperations) {
      _validateUnresolvedOperation(
        journal,
        operation,
        expectedTransactionDirectory,
      );
    }
    await _assertNoSymlinkComponents(expectedTransactionDirectory);
    await _validateArtifactType(
      journal.stagingDirectoryPath,
      expectDirectory: true,
    );
    for (final path in [
      journal.stagedCandidatePath,
      if (journal.stagedManifestPath != null) journal.stagedManifestPath!,
      if (journal.safetyBackupPath != null) journal.safetyBackupPath!,
      if (journal.originalRollbackDatabasePath != null)
        journal.originalRollbackDatabasePath!,
      ...journal.originalSidecars.map((item) => item.preservedPath),
      ...journal.candidateSidecars.map((item) => item.preservedPath),
      if (journal.pendingOperation != null) ...[
        journal.pendingOperation!.sourcePath,
        journal.pendingOperation!.destinationPath,
      ],
      for (final operation in journal.unresolvedOperations) ...[
        operation.sourcePath,
        operation.destinationPath,
      ],
    ]) {
      if (_isInside(path, expectedTransactionDirectory)) {
        await _validateArtifactType(path, expectDirectory: false);
      }
    }
  }

  void _validatePendingOperation(
    DatabaseRestoreJournal journal,
    String expectedTransactionDirectory,
  ) {
    final pending = journal.pendingOperation;
    if (pending == null) return;
    _requireAbsolutePath(pending.sourcePath);
    _requireAbsolutePath(pending.destinationPath);

    final active = journal.activeDatabasePath;
    final operation = pending.operation;
    final valid = switch (operation) {
      DatabaseRestoreJournalOperation.stageCandidateFile =>
        _isOperationPhase(
              journal.phase,
              DatabaseRestoreJournalPhase.prepared,
            ) &&
            _samePath(pending.sourcePath, journal.selectedBackupPath) &&
            _samePath(pending.destinationPath, journal.stagedCandidatePath),
      DatabaseRestoreJournalOperation.stageManifestFile =>
        _isOperationPhase(
              journal.phase,
              DatabaseRestoreJournalPhase.prepared,
            ) &&
            journal.stagedManifestPath != null &&
            _samePath(
              pending.sourcePath,
              p.setExtension(journal.selectedBackupPath, '.json'),
            ) &&
            _samePath(pending.destinationPath, journal.stagedManifestPath!),
      DatabaseRestoreJournalOperation.createSafetyBackup =>
        journal.phase == DatabaseRestoreJournalPhase.prepared &&
            journal.safetyBackupPath == null &&
            _samePath(pending.sourcePath, active) &&
            p.extension(pending.destinationPath).toLowerCase() == '.sqlite' &&
            _isInside(pending.destinationPath, expectedTransactionDirectory),
      DatabaseRestoreJournalOperation.preserveOriginalDatabase =>
        _isOperationPhase(
              journal.phase,
              DatabaseRestoreJournalPhase.preservingOriginal,
            ) &&
            _samePath(pending.sourcePath, active) &&
            journal.originalRollbackDatabasePath != null &&
            _samePath(
              pending.destinationPath,
              journal.originalRollbackDatabasePath!,
            ) &&
            _isInside(pending.destinationPath, expectedTransactionDirectory),
      DatabaseRestoreJournalOperation.preserveJournalSidecar ||
      DatabaseRestoreJournalOperation.preserveWalSidecar ||
      DatabaseRestoreJournalOperation.preserveShmSidecar =>
        _isOperationPhase(
              journal.phase,
              DatabaseRestoreJournalPhase.preservingOriginal,
            ) &&
            _sidecarOperationMatches(operation, pending.sourcePath, active) &&
            _isInside(pending.destinationPath, expectedTransactionDirectory),
      DatabaseRestoreJournalOperation.undoOriginalSidecarPreservation =>
        (journal.phase == DatabaseRestoreJournalPhase.preservingOriginal ||
                journal.phase == DatabaseRestoreJournalPhase.aborted ||
                journal.phase ==
                    DatabaseRestoreJournalPhase.originalRestored) &&
            _sidecarSuffixForPath(pending.destinationPath, active) != null &&
            _isInside(pending.sourcePath, expectedTransactionDirectory) &&
            (journal.originalSidecars.any(
                  (sidecar) =>
                      _samePath(
                        sidecar.originalPath,
                        pending.destinationPath,
                      ) &&
                      _samePath(sidecar.preservedPath, pending.sourcePath),
                ) ||
                journal.unresolvedOperations.any(
                  (operation) =>
                      _isPreserveSidecar(operation.operation) &&
                      _samePath(
                        operation.sourcePath,
                        pending.destinationPath,
                      ) &&
                      _samePath(operation.destinationPath, pending.sourcePath),
                )),
      DatabaseRestoreJournalOperation.installCandidate =>
        _isOperationPhase(
              journal.phase,
              DatabaseRestoreJournalPhase.installingCandidate,
            ) &&
            _samePath(pending.sourcePath, journal.stagedCandidatePath) &&
            _samePath(pending.destinationPath, active),
      DatabaseRestoreJournalOperation.snapshotCandidateJournalSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateWalSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateShmSidecar =>
        journal.phase == DatabaseRestoreJournalPhase.candidateInstalled &&
            _sidecarOperationMatches(
              _preserveOperationForSidecar(operation),
              pending.sourcePath,
              active,
            ) &&
            _isInside(pending.destinationPath, expectedTransactionDirectory) &&
            !_samePath(pending.destinationPath, active),
      DatabaseRestoreJournalOperation.restoreCandidateJournalSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateWalSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateShmSidecar =>
        (journal.phase == DatabaseRestoreJournalPhase.candidateInstalled ||
                journal.phase == DatabaseRestoreJournalPhase.rollingBack) &&
            _isSidecarSnapshotRestoreValid(journal, operation, pending),
      DatabaseRestoreJournalOperation.quarantineActiveDatabase =>
        (journal.phase == DatabaseRestoreJournalPhase.rollingBack ||
                journal.phase == DatabaseRestoreJournalPhase.safetyRecovery ||
                journal.phase == DatabaseRestoreJournalPhase.safetyRestored) &&
            _samePath(pending.sourcePath, active) &&
            _isInside(pending.destinationPath, expectedTransactionDirectory),
      DatabaseRestoreJournalOperation.quarantineJournalSidecar ||
      DatabaseRestoreJournalOperation.quarantineWalSidecar ||
      DatabaseRestoreJournalOperation.quarantineShmSidecar =>
        (journal.phase == DatabaseRestoreJournalPhase.rollingBack ||
                journal.phase == DatabaseRestoreJournalPhase.safetyRecovery ||
                journal.phase == DatabaseRestoreJournalPhase.safetyRestored) &&
            _sidecarOperationMatches(
              _preserveOperationForSidecar(operation),
              pending.sourcePath,
              active,
            ) &&
            _isInside(pending.destinationPath, expectedTransactionDirectory),
      DatabaseRestoreJournalOperation.restoreOriginalDatabase =>
        _isOperationPhase(
              journal.phase,
              DatabaseRestoreJournalPhase.rollingBack,
            ) &&
            !journal.completedRestorationOperations.contains(operation) &&
            journal.originalRollbackDatabasePath != null &&
            _samePath(
              pending.sourcePath,
              journal.originalRollbackDatabasePath!,
            ) &&
            _samePath(pending.destinationPath, active),
      DatabaseRestoreJournalOperation.restoreJournalSidecar ||
      DatabaseRestoreJournalOperation.restoreWalSidecar ||
      DatabaseRestoreJournalOperation.restoreShmSidecar =>
        _isOperationPhase(
              journal.phase,
              DatabaseRestoreJournalPhase.rollingBack,
            ) &&
            journal.completedRestorationOperations.contains(
              DatabaseRestoreJournalOperation.restoreOriginalDatabase,
            ) &&
            _isSidecarRestoreValid(journal, operation, pending),
      DatabaseRestoreJournalOperation.restoreSafetyBackup =>
        _isOperationPhase(
              journal.phase,
              DatabaseRestoreJournalPhase.safetyRecovery,
            ) &&
            journal.safetyBackupPath != null &&
            _samePath(pending.sourcePath, journal.safetyBackupPath!) &&
            _samePath(pending.destinationPath, active),
      DatabaseRestoreJournalOperation.publishRecoverySession =>
        (journal.phase == DatabaseRestoreJournalPhase.candidateValidated ||
                journal.phase == DatabaseRestoreJournalPhase.originalRestored ||
                journal.phase == DatabaseRestoreJournalPhase.safetyRestored ||
                journal.phase == DatabaseRestoreJournalPhase.aborted) &&
            _samePath(pending.sourcePath, active) &&
            _samePath(pending.destinationPath, active),
    };
    if (!valid) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'The pending filesystem operation does not match the journal state.',
      );
    }
    if (_isGeneratedDestination(operation) &&
        !_isInside(pending.destinationPath, expectedTransactionDirectory)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'The pending destination path is outside the transaction directory.',
      );
    }
  }

  void _validateUnresolvedOperation(
    DatabaseRestoreJournal journal,
    DatabaseRestoreJournalPendingOperation operation,
    String expectedTransactionDirectory,
  ) {
    _requireAbsolutePath(operation.sourcePath);
    _requireAbsolutePath(operation.destinationPath);
    if (_isGeneratedDestination(operation.operation) &&
        !_isInside(operation.destinationPath, expectedTransactionDirectory)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'An unresolved operation targets a path outside the transaction '
        'directory.',
      );
    }
    final valid = switch (operation.operation) {
      DatabaseRestoreJournalOperation.stageCandidateFile =>
        _samePath(operation.sourcePath, journal.selectedBackupPath) &&
            _samePath(operation.destinationPath, journal.stagedCandidatePath),
      DatabaseRestoreJournalOperation.stageManifestFile =>
        journal.stagedManifestPath != null &&
            _samePath(
              operation.sourcePath,
              p.setExtension(journal.selectedBackupPath, '.json'),
            ) &&
            _samePath(operation.destinationPath, journal.stagedManifestPath!),
      DatabaseRestoreJournalOperation.createSafetyBackup =>
        _samePath(operation.sourcePath, journal.activeDatabasePath) &&
            p.extension(operation.destinationPath).toLowerCase() == '.sqlite',
      DatabaseRestoreJournalOperation.preserveOriginalDatabase =>
        _samePath(operation.sourcePath, journal.activeDatabasePath) &&
            journal.originalRollbackDatabasePath != null &&
            _samePath(
              operation.destinationPath,
              journal.originalRollbackDatabasePath!,
            ),
      DatabaseRestoreJournalOperation.preserveJournalSidecar ||
      DatabaseRestoreJournalOperation.preserveWalSidecar ||
      DatabaseRestoreJournalOperation.preserveShmSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateJournalSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateWalSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateShmSidecar =>
        _sidecarOperationMatches(
              _preserveOperationForSidecar(operation.operation),
              operation.sourcePath,
              journal.activeDatabasePath,
            ) &&
            _isInside(operation.destinationPath, expectedTransactionDirectory),
      DatabaseRestoreJournalOperation.undoOriginalSidecarPreservation ||
      DatabaseRestoreJournalOperation.restoreCandidateJournalSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateWalSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateShmSidecar =>
        _isInside(operation.sourcePath, expectedTransactionDirectory) &&
            _sidecarSuffixForPath(
                  operation.destinationPath,
                  journal.activeDatabasePath,
                ) !=
                null,
      DatabaseRestoreJournalOperation.installCandidate =>
        _samePath(operation.sourcePath, journal.stagedCandidatePath) &&
            _samePath(operation.destinationPath, journal.activeDatabasePath),
      DatabaseRestoreJournalOperation.quarantineActiveDatabase =>
        _samePath(operation.sourcePath, journal.activeDatabasePath) &&
            _isInside(operation.destinationPath, expectedTransactionDirectory),
      DatabaseRestoreJournalOperation.quarantineJournalSidecar ||
      DatabaseRestoreJournalOperation.quarantineWalSidecar ||
      DatabaseRestoreJournalOperation.quarantineShmSidecar =>
        _sidecarOperationMatches(
              _preserveOperationForSidecar(operation.operation),
              operation.sourcePath,
              journal.activeDatabasePath,
            ) &&
            _isInside(operation.destinationPath, expectedTransactionDirectory),
      DatabaseRestoreJournalOperation.restoreOriginalDatabase =>
        journal.originalRollbackDatabasePath != null &&
            _samePath(
              operation.sourcePath,
              journal.originalRollbackDatabasePath!,
            ) &&
            _samePath(operation.destinationPath, journal.activeDatabasePath),
      DatabaseRestoreJournalOperation.restoreJournalSidecar ||
      DatabaseRestoreJournalOperation.restoreWalSidecar ||
      DatabaseRestoreJournalOperation.restoreShmSidecar =>
        _isSidecarRestoreValid(journal, operation.operation, operation),
      DatabaseRestoreJournalOperation.restoreSafetyBackup =>
        journal.safetyBackupPath != null &&
            _samePath(operation.sourcePath, journal.safetyBackupPath!) &&
            _samePath(operation.destinationPath, journal.activeDatabasePath),
      DatabaseRestoreJournalOperation.publishRecoverySession =>
        _samePath(operation.sourcePath, journal.activeDatabasePath) &&
            _samePath(operation.destinationPath, journal.activeDatabasePath),
    };
    if (!valid) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'An unresolved filesystem operation has invalid paths.',
      );
    }
  }

  DatabaseRestoreJournalPhase _phaseForPendingOperation(
    DatabaseRestoreJournalPhase current,
    DatabaseRestoreJournalPendingOperation operation,
  ) {
    final next = switch (operation.operation) {
      DatabaseRestoreJournalOperation.stageCandidateFile ||
      DatabaseRestoreJournalOperation.stageManifestFile ||
      DatabaseRestoreJournalOperation.createSafetyBackup =>
        DatabaseRestoreJournalPhase.prepared,
      DatabaseRestoreJournalOperation.preserveOriginalDatabase ||
      DatabaseRestoreJournalOperation.preserveJournalSidecar ||
      DatabaseRestoreJournalOperation.preserveWalSidecar ||
      DatabaseRestoreJournalOperation.preserveShmSidecar =>
        DatabaseRestoreJournalPhase.preservingOriginal,
      DatabaseRestoreJournalOperation.undoOriginalSidecarPreservation ||
      DatabaseRestoreJournalOperation.snapshotCandidateJournalSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateWalSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateShmSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateJournalSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateWalSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateShmSidecar ||
      DatabaseRestoreJournalOperation.quarantineActiveDatabase ||
      DatabaseRestoreJournalOperation.quarantineJournalSidecar ||
      DatabaseRestoreJournalOperation.quarantineWalSidecar ||
      DatabaseRestoreJournalOperation.quarantineShmSidecar ||
      DatabaseRestoreJournalOperation.publishRecoverySession => current,
      DatabaseRestoreJournalOperation.installCandidate =>
        DatabaseRestoreJournalPhase.installingCandidate,
      DatabaseRestoreJournalOperation.restoreOriginalDatabase ||
      DatabaseRestoreJournalOperation.restoreJournalSidecar ||
      DatabaseRestoreJournalOperation.restoreWalSidecar ||
      DatabaseRestoreJournalOperation.restoreShmSidecar =>
        DatabaseRestoreJournalPhase.rollingBack,
      DatabaseRestoreJournalOperation.restoreSafetyBackup =>
        DatabaseRestoreJournalPhase.safetyRecovery,
    };
    if (current != next && !_isValidPhaseTransition(current, next)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'The pending operation is not valid in the current journal phase.',
      );
    }
    return next;
  }

  Future<void> _validateArtifactType(
    String path, {
    required bool expectDirectory,
  }) async {
    await _assertNoSymlinkComponents(path);
    final type = await _fileOperations.type(path);
    if (type == FileSystemEntityType.notFound) return;
    if (type == FileSystemEntityType.link ||
        (expectDirectory && type != FileSystemEntityType.directory) ||
        (!expectDirectory && type != FileSystemEntityType.file)) {
      throw DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'A transaction artifact has an unexpected filesystem type: $path.',
      );
    }
  }

  Future<void> _assertNoSymlinkComponents(String path) async {
    final absolute = p.normalize(p.absolute(path));
    final root = p.rootPrefix(absolute);
    if (root.isEmpty) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'A transaction artifact path must be absolute.',
      );
    }
    var current = root;
    for (final segment in p.split(absolute).skip(1)) {
      current = p.join(current, segment);
      final type = await _fileOperations.type(current);
      if (type == FileSystemEntityType.link) {
        throw DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPaths,
          'Symbolic links are not allowed in transaction artifact paths: '
          '$current.',
        );
      }
      if (type == FileSystemEntityType.notFound) return;
    }
  }

  void _ensureExpectedDirectory(String expectedDirectory) {
    _requireAbsolutePath(expectedDirectory);
    if (!_samePath(expectedDirectory, _transactionDirectory.path)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'The requested transaction directory does not match this service.',
      );
    }
  }
}

/// Keeps the latest immutable revision while coupling each mutation to a
/// persisted intent and completion record.
class DatabaseRestoreJournalTransaction {
  DatabaseRestoreJournalTransaction({
    required DatabaseRestoreJournalService service,
    required this.journal,
  }) : _service = service;

  final DatabaseRestoreJournalService _service;
  DatabaseRestoreJournal journal;

  Future<void> transition(DatabaseRestoreJournalPhase phase) async {
    journal = await _service.transitionPhase(journal, phase);
  }

  Future<void> runOperation({
    required DatabaseRestoreJournalOperation operation,
    required String sourcePath,
    required String destinationPath,
    required Future<void> Function() action,
  }) async {
    journal = await _service.recordPendingOperation(
      journal,
      DatabaseRestoreJournalPendingOperation(
        operation: operation,
        sourcePath: sourcePath,
        destinationPath: destinationPath,
      ),
    );
    await action();
    journal = await _service.completePendingOperation(journal);
  }

  Future<void> retainPendingOperationForInspection() async {
    if (journal.pendingOperation == null) return;
    journal = await _service.retainPendingOperationForInspection(journal);
  }

  Future<void> completePendingOperationAfterInspection() async {
    if (journal.pendingOperation == null) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'There is no pending operation to complete.',
      );
    }
    journal = await _service.completePendingOperation(journal);
  }
}

Map<String, Object?> _requiredMap(Object? value, String field) {
  if (value is Map<String, Object?>) return value;
  throw DatabaseRestoreJournalException(
    DatabaseRestoreJournalErrorCode.malformedJournal,
    'The $field value must be a JSON object.',
  );
}

String _requiredString(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) {
    throw DatabaseRestoreJournalException(
      DatabaseRestoreJournalErrorCode.missingRequiredField,
      'The journal is missing the required "$key" field.',
    );
  }
  final value = map[key];
  if (value is String && value.isNotEmpty) return value;
  throw DatabaseRestoreJournalException(
    DatabaseRestoreJournalErrorCode.malformedJournal,
    'The journal "$key" field must be a non-empty string.',
  );
}

String? _requiredNullableString(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) {
    throw DatabaseRestoreJournalException(
      DatabaseRestoreJournalErrorCode.missingRequiredField,
      'The journal is missing the required "$key" field.',
    );
  }
  final value = map[key];
  if (value == null) return null;
  if (value is String && value.isNotEmpty) return value;
  throw DatabaseRestoreJournalException(
    DatabaseRestoreJournalErrorCode.malformedJournal,
    'The journal "$key" field must be a string or null.',
  );
}

Object? _requiredNullableValue(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) {
    throw DatabaseRestoreJournalException(
      DatabaseRestoreJournalErrorCode.missingRequiredField,
      'The journal is missing the required "$key" field.',
    );
  }
  return map[key];
}

int _requiredInt(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) {
    throw DatabaseRestoreJournalException(
      DatabaseRestoreJournalErrorCode.missingRequiredField,
      'The journal is missing the required "$key" field.',
    );
  }
  final value = map[key];
  if (value is int) return value;
  throw DatabaseRestoreJournalException(
    DatabaseRestoreJournalErrorCode.malformedJournal,
    'The journal "$key" field must be an integer.',
  );
}

List<Object?> _requiredList(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) {
    throw DatabaseRestoreJournalException(
      DatabaseRestoreJournalErrorCode.missingRequiredField,
      'The journal is missing the required "$key" field.',
    );
  }
  final value = map[key];
  if (value is List<Object?>) return value;
  throw DatabaseRestoreJournalException(
    DatabaseRestoreJournalErrorCode.malformedJournal,
    'The journal "$key" field must be an array.',
  );
}

List<DatabaseRestoreJournalOperation> _parseCompletedRestorationOperations(
  List<Object?> values, {
  required int formatVersion,
}) {
  return values.map((value) {
    if (value is! String) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.malformedJournal,
        'Completed restoration operations must be strings.',
      );
    }
    final operation = _parseOperation(value, formatVersion: formatVersion);
    if (!_isOriginalRestoreOperation(operation)) {
      throw DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidOperation,
        'The "$value" operation cannot be recorded as a completed '
        'restoration.',
      );
    }
    return operation;
  }).toList();
}

DatabaseRestoreJournalPhase _parsePhase(
  String value, {
  required int formatVersion,
}) {
  for (final phase in DatabaseRestoreJournalPhase.values) {
    if (phase.name == value) {
      if (formatVersion < _currentFormatVersion &&
          phase == DatabaseRestoreJournalPhase.aborted) {
        break;
      }
      return phase;
    }
  }
  throw DatabaseRestoreJournalException(
    DatabaseRestoreJournalErrorCode.invalidPhase,
    'The restore journal phase "$value" is invalid.',
  );
}

DatabaseRestoreJournalOperation _parseOperation(
  String value, {
  required int formatVersion,
}) {
  for (final operation in DatabaseRestoreJournalOperation.values) {
    if (operation.name == value) {
      if (formatVersion < _currentFormatVersion &&
          _isFormatThreeOperation(operation)) {
        break;
      }
      return operation;
    }
  }
  throw DatabaseRestoreJournalException(
    DatabaseRestoreJournalErrorCode.invalidOperation,
    'The restore journal operation "$value" is invalid.',
  );
}

bool _isFormatThreeOperation(DatabaseRestoreJournalOperation operation) =>
    operation == DatabaseRestoreJournalOperation.createSafetyBackup ||
    operation ==
        DatabaseRestoreJournalOperation.undoOriginalSidecarPreservation ||
    _isCandidateSidecarSnapshot(operation) ||
    operation ==
        DatabaseRestoreJournalOperation.restoreCandidateJournalSidecar ||
    operation == DatabaseRestoreJournalOperation.restoreCandidateWalSidecar ||
    operation == DatabaseRestoreJournalOperation.restoreCandidateShmSidecar ||
    operation == DatabaseRestoreJournalOperation.quarantineActiveDatabase ||
    operation == DatabaseRestoreJournalOperation.quarantineJournalSidecar ||
    operation == DatabaseRestoreJournalOperation.quarantineWalSidecar ||
    operation == DatabaseRestoreJournalOperation.quarantineShmSidecar ||
    operation == DatabaseRestoreJournalOperation.publishRecoverySession;

bool _isValidTransactionId(String value) => RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
).hasMatch(value);

bool _hasTransactionPrefix(String name, String prefix) => Platform.isWindows
    ? name.toLowerCase().startsWith(prefix.toLowerCase())
    : name.startsWith(prefix);

String _claimFileName(String transactionId, int revision) =>
    'database-restore-journal-$transactionId-r'
    '${revision.toString().padLeft(12, '0')}.claim';

void _throwOnConflictingRevisions(
  List<DatabaseRestoreJournalRevision> revisions,
) {
  for (var index = 1; index < revisions.length; index++) {
    if (revisions[index - 1].revision == revisions[index].revision) {
      throw DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.conflictingRevisions,
        'More than one published journal has revision '
        '${revisions[index].revision}.',
      );
    }
  }
}

bool _isValidPhaseTransition(
  DatabaseRestoreJournalPhase from,
  DatabaseRestoreJournalPhase to,
) {
  if (from == to) return false;
  final allowed = switch (from) {
    DatabaseRestoreJournalPhase.prepared => {
      DatabaseRestoreJournalPhase.preservingOriginal,
      DatabaseRestoreJournalPhase.aborted,
      DatabaseRestoreJournalPhase.failed,
    },
    DatabaseRestoreJournalPhase.preservingOriginal => {
      DatabaseRestoreJournalPhase.originalPreserved,
      DatabaseRestoreJournalPhase.rollingBack,
      DatabaseRestoreJournalPhase.aborted,
      DatabaseRestoreJournalPhase.failed,
    },
    DatabaseRestoreJournalPhase.originalPreserved => {
      DatabaseRestoreJournalPhase.installingCandidate,
      DatabaseRestoreJournalPhase.rollingBack,
      DatabaseRestoreJournalPhase.safetyRecovery,
      DatabaseRestoreJournalPhase.failed,
    },
    DatabaseRestoreJournalPhase.installingCandidate => {
      DatabaseRestoreJournalPhase.candidateInstalled,
      DatabaseRestoreJournalPhase.rollingBack,
      DatabaseRestoreJournalPhase.failed,
    },
    DatabaseRestoreJournalPhase.candidateInstalled => {
      DatabaseRestoreJournalPhase.candidateValidated,
      DatabaseRestoreJournalPhase.rollingBack,
      DatabaseRestoreJournalPhase.failed,
    },
    DatabaseRestoreJournalPhase.candidateValidated => {
      DatabaseRestoreJournalPhase.sessionPublished,
      DatabaseRestoreJournalPhase.rollingBack,
      DatabaseRestoreJournalPhase.safetyRecovery,
      DatabaseRestoreJournalPhase.failed,
    },
    DatabaseRestoreJournalPhase.rollingBack => {
      DatabaseRestoreJournalPhase.originalRestored,
      DatabaseRestoreJournalPhase.safetyRecovery,
      DatabaseRestoreJournalPhase.failed,
    },
    DatabaseRestoreJournalPhase.originalRestored => {
      DatabaseRestoreJournalPhase.sessionPublished,
      DatabaseRestoreJournalPhase.safetyRecovery,
      DatabaseRestoreJournalPhase.completed,
      DatabaseRestoreJournalPhase.failed,
    },
    DatabaseRestoreJournalPhase.safetyRecovery => {
      DatabaseRestoreJournalPhase.safetyRestored,
      DatabaseRestoreJournalPhase.failed,
    },
    DatabaseRestoreJournalPhase.safetyRestored => {
      DatabaseRestoreJournalPhase.sessionPublished,
      DatabaseRestoreJournalPhase.failed,
    },
    DatabaseRestoreJournalPhase.sessionPublished => {
      DatabaseRestoreJournalPhase.completed,
      DatabaseRestoreJournalPhase.failed,
    },
    DatabaseRestoreJournalPhase.aborted => {
      DatabaseRestoreJournalPhase.sessionPublished,
      DatabaseRestoreJournalPhase.safetyRecovery,
      DatabaseRestoreJournalPhase.failed,
    },
    DatabaseRestoreJournalPhase.completed ||
    DatabaseRestoreJournalPhase.failed => <DatabaseRestoreJournalPhase>{},
  };
  return allowed.contains(to);
}

bool _isPreserveSidecar(DatabaseRestoreJournalOperation operation) =>
    operation == DatabaseRestoreJournalOperation.preserveJournalSidecar ||
    operation == DatabaseRestoreJournalOperation.preserveWalSidecar ||
    operation == DatabaseRestoreJournalOperation.preserveShmSidecar;

bool _isCandidateSidecarSnapshot(DatabaseRestoreJournalOperation operation) =>
    operation ==
        DatabaseRestoreJournalOperation.snapshotCandidateJournalSidecar ||
    operation == DatabaseRestoreJournalOperation.snapshotCandidateWalSidecar ||
    operation == DatabaseRestoreJournalOperation.snapshotCandidateShmSidecar;

bool _isRestoreSidecar(DatabaseRestoreJournalOperation operation) =>
    operation == DatabaseRestoreJournalOperation.restoreJournalSidecar ||
    operation == DatabaseRestoreJournalOperation.restoreWalSidecar ||
    operation == DatabaseRestoreJournalOperation.restoreShmSidecar;

bool _isOriginalRestoreOperation(DatabaseRestoreJournalOperation operation) =>
    operation == DatabaseRestoreJournalOperation.restoreOriginalDatabase ||
    _isRestoreSidecar(operation);

bool _hasCompletedOriginalRestoration(DatabaseRestoreJournal journal) {
  if (journal.originalRollbackDatabasePath == null ||
      !journal.completedRestorationOperations.contains(
        DatabaseRestoreJournalOperation.restoreOriginalDatabase,
      )) {
    return false;
  }
  return journal.originalSidecars.every((sidecar) {
    final operation = _restoreOperationForSidecar(sidecar.originalPath);
    return operation != null &&
        journal.completedRestorationOperations.contains(operation);
  });
}

DatabaseRestoreJournalOperation? _restoreOperationForSidecar(
  String originalPath,
) {
  if (originalPath.endsWith('-journal')) {
    return DatabaseRestoreJournalOperation.restoreJournalSidecar;
  }
  if (originalPath.endsWith('-wal')) {
    return DatabaseRestoreJournalOperation.restoreWalSidecar;
  }
  if (originalPath.endsWith('-shm')) {
    return DatabaseRestoreJournalOperation.restoreShmSidecar;
  }
  return null;
}

bool _isGeneratedDestination(DatabaseRestoreJournalOperation operation) =>
    operation != DatabaseRestoreJournalOperation.stageCandidateFile &&
    operation != DatabaseRestoreJournalOperation.stageManifestFile &&
    operation != DatabaseRestoreJournalOperation.installCandidate &&
    operation !=
        DatabaseRestoreJournalOperation.undoOriginalSidecarPreservation &&
    operation !=
        DatabaseRestoreJournalOperation.restoreCandidateJournalSidecar &&
    operation != DatabaseRestoreJournalOperation.restoreCandidateWalSidecar &&
    operation != DatabaseRestoreJournalOperation.restoreCandidateShmSidecar &&
    operation != DatabaseRestoreJournalOperation.restoreOriginalDatabase &&
    operation != DatabaseRestoreJournalOperation.restoreSafetyBackup &&
    operation != DatabaseRestoreJournalOperation.publishRecoverySession &&
    operation != DatabaseRestoreJournalOperation.restoreJournalSidecar &&
    operation != DatabaseRestoreJournalOperation.restoreWalSidecar &&
    operation != DatabaseRestoreJournalOperation.restoreShmSidecar;

bool _sidecarOperationMatches(
  DatabaseRestoreJournalOperation operation,
  String sourcePath,
  String activePath,
) {
  final suffix = switch (operation) {
    DatabaseRestoreJournalOperation.preserveJournalSidecar ||
    DatabaseRestoreJournalOperation.restoreJournalSidecar => '-journal',
    DatabaseRestoreJournalOperation.preserveWalSidecar ||
    DatabaseRestoreJournalOperation.restoreWalSidecar => '-wal',
    DatabaseRestoreJournalOperation.preserveShmSidecar ||
    DatabaseRestoreJournalOperation.restoreShmSidecar ||
    DatabaseRestoreJournalOperation.snapshotCandidateShmSidecar ||
    DatabaseRestoreJournalOperation.quarantineShmSidecar => '-shm',
    DatabaseRestoreJournalOperation.snapshotCandidateJournalSidecar ||
    DatabaseRestoreJournalOperation.quarantineJournalSidecar => '-journal',
    DatabaseRestoreJournalOperation.snapshotCandidateWalSidecar ||
    DatabaseRestoreJournalOperation.quarantineWalSidecar => '-wal',
    _ => null,
  };
  return suffix != null && _samePath(sourcePath, '$activePath$suffix');
}

String? _sidecarSuffixForPath(String path, String activePath) {
  for (final suffix in const ['-journal', '-wal', '-shm']) {
    if (_samePath(path, '$activePath$suffix')) return suffix;
  }
  return null;
}

bool _isSidecarRestoreValid(
  DatabaseRestoreJournal journal,
  DatabaseRestoreJournalOperation operation,
  DatabaseRestoreJournalPendingOperation pending,
) {
  if (!_sidecarOperationMatches(
    operation,
    pending.destinationPath,
    journal.activeDatabasePath,
  )) {
    return false;
  }
  return journal.originalSidecars.any(
    (sidecar) =>
        _samePath(sidecar.originalPath, pending.destinationPath) &&
        _samePath(sidecar.preservedPath, pending.sourcePath) &&
        _sidecarRestoreMatches(operation, sidecar),
  );
}

DatabaseRestoreJournalOperation _preserveOperationForSidecar(
  DatabaseRestoreJournalOperation operation,
) {
  final suffix = _sidecarSuffixForOperation(operation);
  return switch (suffix) {
    '-journal' => DatabaseRestoreJournalOperation.preserveJournalSidecar,
    '-wal' => DatabaseRestoreJournalOperation.preserveWalSidecar,
    '-shm' => DatabaseRestoreJournalOperation.preserveShmSidecar,
    _ => operation,
  };
}

String? _sidecarSuffixForOperation(DatabaseRestoreJournalOperation operation) =>
    switch (operation) {
      DatabaseRestoreJournalOperation.preserveJournalSidecar ||
      DatabaseRestoreJournalOperation.restoreJournalSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateJournalSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateJournalSidecar ||
      DatabaseRestoreJournalOperation.quarantineJournalSidecar => '-journal',
      DatabaseRestoreJournalOperation.preserveWalSidecar ||
      DatabaseRestoreJournalOperation.restoreWalSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateWalSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateWalSidecar ||
      DatabaseRestoreJournalOperation.quarantineWalSidecar => '-wal',
      DatabaseRestoreJournalOperation.preserveShmSidecar ||
      DatabaseRestoreJournalOperation.restoreShmSidecar ||
      DatabaseRestoreJournalOperation.snapshotCandidateShmSidecar ||
      DatabaseRestoreJournalOperation.restoreCandidateShmSidecar ||
      DatabaseRestoreJournalOperation.quarantineShmSidecar => '-shm',
      _ => null,
    };

bool _isSidecarSnapshotRestoreValid(
  DatabaseRestoreJournal journal,
  DatabaseRestoreJournalOperation operation,
  DatabaseRestoreJournalPendingOperation pending,
) {
  final suffix = _sidecarSuffixForOperation(operation);
  if (suffix == null ||
      !_samePath(
        pending.destinationPath,
        '${journal.activeDatabasePath}$suffix',
      )) {
    return false;
  }
  return journal.candidateSidecars.any(
    (sidecar) =>
        _samePath(sidecar.originalPath, pending.destinationPath) &&
        _samePath(sidecar.preservedPath, pending.sourcePath),
  );
}

bool _sidecarRestoreMatches(
  DatabaseRestoreJournalOperation operation,
  DatabaseRestoreJournalSidecar sidecar,
) => _restoreOperationForSidecar(sidecar.originalPath) == operation;

bool _isOperationPhase(
  DatabaseRestoreJournalPhase actual,
  DatabaseRestoreJournalPhase expected,
) => actual == expected || actual == DatabaseRestoreJournalPhase.failed;

bool _samePath(String left, String right) => _pathKey(left) == _pathKey(right);

String _pathKey(String value) {
  final normalized = p.normalize(p.absolute(value));
  return Platform.isWindows ? normalized.toLowerCase() : normalized;
}

bool _isInside(String candidate, String root) {
  final normalizedRoot = p.normalize(p.absolute(root));
  final normalizedCandidate = p.normalize(p.absolute(candidate));
  if (!_samePath(
    p.rootPrefix(normalizedCandidate),
    p.rootPrefix(normalizedRoot),
  )) {
    return false;
  }
  final relative = p.relative(normalizedCandidate, from: normalizedRoot);
  if (relative == '.') return true;
  if (p.isAbsolute(relative)) return false;
  final segments = p.split(relative);
  return segments.isNotEmpty && segments.first != '..';
}

void _requireInside(
  String candidate,
  String root,
  String field, {
  bool allowRoot = true,
}) {
  _requireAbsolutePath(candidate);
  if (!_isInside(candidate, root) ||
      (!allowRoot && _samePath(candidate, root))) {
    throw DatabaseRestoreJournalException(
      DatabaseRestoreJournalErrorCode.invalidPaths,
      'The journal "$field" path must remain inside its expected directory.',
    );
  }
}

void _requireAbsolutePath(String value) {
  if (value.trim().isEmpty ||
      !p.isAbsolute(value) ||
      p.split(value).contains('..')) {
    throw const DatabaseRestoreJournalException(
      DatabaseRestoreJournalErrorCode.invalidPaths,
      'Journal paths must be absolute and cannot contain traversal segments.',
    );
  }
}
