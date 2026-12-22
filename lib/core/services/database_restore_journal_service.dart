import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

const int _currentFormatVersion = 4;
const int _previousFormatVersion = 3;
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

enum DatabaseRestoreJournalMutationKind {
  copy,
  rename,
  create,
  publish,
  unknown,
}

enum DatabaseRestoreJournalOperationResolution { completed, notStarted }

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
    this.operationId = '',
    required this.operation,
    this.mutationKind = DatabaseRestoreJournalMutationKind.copy,
    required this.sourcePath,
    required this.destinationPath,
  });

  final String operationId;
  final DatabaseRestoreJournalOperation operation;
  final DatabaseRestoreJournalMutationKind mutationKind;
  final String sourcePath;
  final String destinationPath;

  DatabaseRestoreJournalPendingOperation copyWith({
    String? operationId,
    DatabaseRestoreJournalMutationKind? mutationKind,
  }) => DatabaseRestoreJournalPendingOperation(
    operationId: operationId ?? this.operationId,
    operation: operation,
    mutationKind: mutationKind ?? this.mutationKind,
    sourcePath: sourcePath,
    destinationPath: destinationPath,
  );

  Map<String, Object?> toJson() => {
    'operationId': operationId,
    'operation': operation.name,
    'mutationKind': mutationKind.name,
    'sourcePath': sourcePath,
    'destinationPath': destinationPath,
  };

  factory DatabaseRestoreJournalPendingOperation.fromJson(
    Object? value, {
    int formatVersion = _currentFormatVersion,
    String? legacyOperationId,
  }) {
    final map = _requiredMap(value, 'pendingOperation');
    final operationName = _requiredString(map, 'operation');
    final operation = _parseOperation(
      operationName,
      formatVersion: formatVersion,
    );
    return DatabaseRestoreJournalPendingOperation(
      operationId: formatVersion >= _currentFormatVersion
          ? _requiredString(map, 'operationId')
          : legacyOperationId ?? _legacyOperationId(operation, map),
      operation: operation,
      mutationKind: formatVersion >= _currentFormatVersion
          ? _parseMutationKind(_requiredString(map, 'mutationKind'))
          : _legacyMutationKind(operation),
      sourcePath: _requiredString(map, 'sourcePath'),
      destinationPath: _requiredString(map, 'destinationPath'),
    );
  }
}

@immutable
class DatabaseRestoreJournalReconciledOperation {
  const DatabaseRestoreJournalReconciledOperation({
    required this.operation,
    required this.resolution,
  });

  final DatabaseRestoreJournalPendingOperation operation;
  final DatabaseRestoreJournalOperationResolution resolution;

  Map<String, Object?> toJson() => {
    'operation': operation.toJson(),
    'resolution': resolution.name,
  };

  factory DatabaseRestoreJournalReconciledOperation.fromJson(Object? value) {
    final map = _requiredMap(value, 'reconciledOperation');
    final resolutionName = _requiredString(map, 'resolution');
    DatabaseRestoreJournalOperationResolution? resolution;
    for (final candidate in DatabaseRestoreJournalOperationResolution.values) {
      if (candidate.name == resolutionName) resolution = candidate;
    }
    if (resolution == null) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidOperation,
        'The journal contains an invalid operation resolution.',
      );
    }
    return DatabaseRestoreJournalReconciledOperation(
      operation: DatabaseRestoreJournalPendingOperation.fromJson(
        map['operation'],
      ),
      resolution: resolution,
    );
  }
}

@immutable
class DatabaseRestoreJournalOperationEvidence {
  const DatabaseRestoreJournalOperationEvidence({
    required this.sourceExists,
    required this.destinationExists,
    this.contentsMatch = false,
    this.destinationManifestExists = false,
    this.partialBackupExists = false,
    this.partialManifestExists = false,
    this.safetyBackupVerified = false,
    this.publicationConfirmed = false,
  });

  final bool sourceExists;
  final bool destinationExists;
  final bool contentsMatch;
  final bool destinationManifestExists;
  final bool partialBackupExists;
  final bool partialManifestExists;
  final bool safetyBackupVerified;
  final bool publicationConfirmed;
}

@immutable
class DatabaseRestoreJournal {
  DatabaseRestoreJournal({
    required this.formatVersion,
    required this.transactionId,
    required this.activeDatabasePath,
    required this.selectedBackupPath,
    required this.safetyBackupPath,
    required this.safetyBackupVerified,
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
    required List<DatabaseRestoreJournalPendingOperation> completedOperations,
    required List<DatabaseRestoreJournalSidecar> candidateSidecars,
    required List<DatabaseRestoreJournalPendingOperation> unresolvedOperations,
    required List<DatabaseRestoreJournalReconciledOperation>
    reconciledOperations,
    required this.revision,
    required this.updatedAt,
  }) : originalSidecars = List.unmodifiable(originalSidecars),
       completedRestorationOperations = List.unmodifiable(
         completedRestorationOperations,
       ),
       completedOperations = List.unmodifiable(completedOperations),
       candidateSidecars = List.unmodifiable(candidateSidecars),
       unresolvedOperations = List.unmodifiable(unresolvedOperations),
       reconciledOperations = List.unmodifiable(reconciledOperations);

  final int formatVersion;
  final String transactionId;
  final String activeDatabasePath;
  final String selectedBackupPath;
  final String? safetyBackupPath;
  final bool safetyBackupVerified;
  final String? originalRollbackDatabasePath;
  final String transactionDirectoryPath;
  final String stagingDirectoryPath;
  final String stagedCandidatePath;
  final String? stagedManifestPath;
  final List<DatabaseRestoreJournalSidecar> originalSidecars;
  final DatabaseRestoreJournalPhase phase;
  final DatabaseRestoreJournalPendingOperation? pendingOperation;
  final List<DatabaseRestoreJournalOperation> completedRestorationOperations;
  final List<DatabaseRestoreJournalPendingOperation> completedOperations;
  final List<DatabaseRestoreJournalSidecar> candidateSidecars;
  final List<DatabaseRestoreJournalPendingOperation> unresolvedOperations;
  final List<DatabaseRestoreJournalReconciledOperation> reconciledOperations;
  final int revision;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'formatVersion': formatVersion,
    'transactionId': transactionId,
    'activeDatabasePath': activeDatabasePath,
    'selectedBackupPath': selectedBackupPath,
    'safetyBackupPath': safetyBackupPath,
    'safetyBackupVerified': safetyBackupVerified,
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
    'completedOperations': completedOperations
        .map((operation) => operation.toJson())
        .toList(),
    'candidateSidecars': candidateSidecars
        .map((item) => item.toJson())
        .toList(),
    'unresolvedOperations': unresolvedOperations
        .map((operation) => operation.toJson())
        .toList(),
    'reconciledOperations': reconciledOperations
        .map((operation) => operation.toJson())
        .toList(),
    'revision': revision,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  factory DatabaseRestoreJournal.fromJson(Object? value) {
    final map = _requiredMap(value, 'journal');
    final version = _requiredInt(map, 'formatVersion');
    if (version < _oldestFormatVersion || version > _currentFormatVersion) {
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
    final revision = _requiredInt(map, 'revision');
    if (revision < 1) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.malformedJournal,
        'The journal revision must be a positive integer.',
      );
    }
    final safetyBackupPath = _requiredNullableString(map, 'safetyBackupPath');
    final completedRestorationOperations = version == _oldestFormatVersion
        ? const <DatabaseRestoreJournalOperation>[]
        : _parseCompletedRestorationOperations(
            _requiredList(map, 'completedRestorationOperations'),
            formatVersion: version,
          );
    final candidateSidecars = version < _previousFormatVersion
        ? const <DatabaseRestoreJournalSidecar>[]
        : _requiredList(
            map,
            'candidateSidecars',
          ).map(DatabaseRestoreJournalSidecar.fromJson).toList();
    final unresolvedOperations = version < _previousFormatVersion
        ? const <DatabaseRestoreJournalPendingOperation>[]
        : _requiredList(map, 'unresolvedOperations')
              .asMap()
              .entries
              .map(
                (entry) => DatabaseRestoreJournalPendingOperation.fromJson(
                  entry.value,
                  formatVersion: version,
                  legacyOperationId: 'legacy-unresolved-$revision-${entry.key}',
                ),
              )
              .toList();
    final completedOperations = version < _currentFormatVersion
        ? const <DatabaseRestoreJournalPendingOperation>[]
        : _requiredList(map, 'completedOperations')
              .map(
                (operation) =>
                    DatabaseRestoreJournalPendingOperation.fromJson(operation),
              )
              .toList();
    final reconciledOperations = version < _currentFormatVersion
        ? const <DatabaseRestoreJournalReconciledOperation>[]
        : _requiredList(
            map,
            'reconciledOperations',
          ).map(DatabaseRestoreJournalReconciledOperation.fromJson).toList();
    final pendingOperation = pendingValue == null
        ? null
        : DatabaseRestoreJournalPendingOperation.fromJson(
            pendingValue,
            formatVersion: version,
            legacyOperationId: 'legacy-pending-$revision',
          );
    final safetyBackupVerified = version == _currentFormatVersion
        ? _requiredBool(map, 'safetyBackupVerified')
        : safetyBackupPath != null;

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
      safetyBackupPath: safetyBackupPath,
      safetyBackupVerified: safetyBackupVerified,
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
      pendingOperation: pendingOperation,
      completedRestorationOperations: completedRestorationOperations,
      completedOperations: completedOperations,
      candidateSidecars: candidateSidecars,
      unresolvedOperations: unresolvedOperations,
      reconciledOperations: reconciledOperations,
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
    bool? safetyBackupVerified,
    Object? originalRollbackDatabasePath = _notProvided,
    String? transactionDirectoryPath,
    String? stagingDirectoryPath,
    String? stagedCandidatePath,
    Object? stagedManifestPath = _notProvided,
    List<DatabaseRestoreJournalSidecar>? originalSidecars,
    DatabaseRestoreJournalPhase? phase,
    Object? pendingOperation = _notProvided,
    List<DatabaseRestoreJournalOperation>? completedRestorationOperations,
    List<DatabaseRestoreJournalPendingOperation>? completedOperations,
    List<DatabaseRestoreJournalSidecar>? candidateSidecars,
    List<DatabaseRestoreJournalPendingOperation>? unresolvedOperations,
    List<DatabaseRestoreJournalReconciledOperation>? reconciledOperations,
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
    safetyBackupVerified: safetyBackupVerified ?? this.safetyBackupVerified,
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
    completedOperations: completedOperations ?? this.completedOperations,
    candidateSidecars: candidateSidecars ?? this.candidateSidecars,
    unresolvedOperations: unresolvedOperations ?? this.unresolvedOperations,
    reconciledOperations: reconciledOperations ?? this.reconciledOperations,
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

/// One transaction directory found by journal discovery without prior
/// knowledge of its transaction ID.
@immutable
class DatabaseRestoreDiscoveredJournalTransaction {
  const DatabaseRestoreDiscoveredJournalTransaction({
    required this.transactionId,
    required this.directory,
    required this.discovery,
  });

  final String transactionId;
  final Directory directory;
  final DatabaseRestoreJournalDiscovery discovery;
}

/// Transaction directories and journal artifacts found in a parent directory.
///
/// Discovery is intentionally non-destructive. Callers must decide whether the
/// reported artifacts are safe before changing any database file.
@immutable
class DatabaseRestoreJournalGlobalDiscovery {
  DatabaseRestoreJournalGlobalDiscovery({
    required List<DatabaseRestoreDiscoveredJournalTransaction> transactions,
    required List<String> suspiciousPaths,
    required List<String> conflictingTransactionDirectories,
    required List<String> duplicateTransactionIds,
    required List<String> transactionDirectoriesWithoutJournals,
  }) : transactions = List.unmodifiable(transactions),
       suspiciousPaths = List.unmodifiable(suspiciousPaths),
       conflictingTransactionDirectories = List.unmodifiable(
         conflictingTransactionDirectories,
       ),
       duplicateTransactionIds = List.unmodifiable(duplicateTransactionIds),
       transactionDirectoriesWithoutJournals = List.unmodifiable(
         transactionDirectoriesWithoutJournals,
       );

  final List<DatabaseRestoreDiscoveredJournalTransaction> transactions;
  final List<String> suspiciousPaths;
  final List<String> conflictingTransactionDirectories;
  final List<String> duplicateTransactionIds;
  final List<String> transactionDirectoriesWithoutJournals;

  bool get isEmpty =>
      transactions.isEmpty &&
      suspiciousPaths.isEmpty &&
      conflictingTransactionDirectories.isEmpty &&
      duplicateTransactionIds.isEmpty &&
      transactionDirectoriesWithoutJournals.isEmpty;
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
      safetyBackupVerified: false,
      originalRollbackDatabasePath: null,
      transactionDirectoryPath: _transactionDirectory.path,
      stagingDirectoryPath: stagingDirectoryPath,
      stagedCandidatePath: stagedCandidatePath,
      stagedManifestPath: stagedManifestPath,
      originalSidecars: const [],
      phase: DatabaseRestoreJournalPhase.prepared,
      pendingOperation: null,
      completedRestorationOperations: const [],
      completedOperations: const [],
      candidateSidecars: const [],
      unresolvedOperations: const [],
      reconciledOperations: const [],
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

    return _readPublishedJournal(
      revisions.last,
      transactionId: transactionId,
      expectedActiveDatabasePath: expectedActiveDatabasePath,
      expectedTransactionDirectory: expectedTransactionDirectory,
    );
  }

  Future<DatabaseRestoreJournal> _readPublishedJournal(
    DatabaseRestoreJournalRevision revision, {
    required String transactionId,
    required String expectedActiveDatabasePath,
    required String expectedTransactionDirectory,
  }) async {
    final fileType = await _fileOperations.type(revision.file.path);
    if (fileType == FileSystemEntityType.link ||
        fileType != FileSystemEntityType.file) {
      throw DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'Published journal artifact is not a regular file: '
        '${revision.file.path}.',
      );
    }

    final contents = await _fileOperations.readAsString(revision.file.path);

    final Object? decoded;
    try {
      decoded = jsonDecode(contents);
    } on FormatException catch (error) {
      throw DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.corruptPublishedRevision,
        'Published journal revision ${revision.revision} is malformed: '
        '${error.message}.',
      );
    }

    final journal = DatabaseRestoreJournal.fromJson(decoded);
    if (journal.transactionId != transactionId ||
        journal.revision != revision.revision) {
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

  /// Finds restore transaction directories under [directory] without prior
  /// knowledge of any transaction ID.
  ///
  /// Only exact staging-directory names and exact journal artifact names are
  /// accepted. Ambiguous artifacts are reported rather than repaired.
  Future<DatabaseRestoreJournalGlobalDiscovery> discoverGlobalTransactions({
    required Directory directory,
  }) async {
    await _assertNoSymlinkComponents(directory.path);
    final parentType = await _fileOperations.type(directory.path);
    if (parentType == FileSystemEntityType.notFound) {
      return DatabaseRestoreJournalGlobalDiscovery(
        transactions: const [],
        suspiciousPaths: const [],
        conflictingTransactionDirectories: const [],
        duplicateTransactionIds: const [],
        transactionDirectoriesWithoutJournals: const [],
      );
    }
    if (parentType != FileSystemEntityType.directory) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPaths,
        'The restore journal search path is not a regular directory.',
      );
    }

    final suspicious = <String>[];
    final withoutJournals = <String>[];
    final conflictingDirectories = <String>{};
    final transactions = <DatabaseRestoreDiscoveredJournalTransaction>[];
    final directoriesByTransaction = <String, List<String>>{};
    final idPattern = RegExp(
      r'^database-restore-journal-'
      r'([0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12})-',
    );
    final directoryPattern = RegExp(r'^\.arqamy-restore-[0-9]+(?:-[0-9]+)?$');

    for (final entity in await _fileOperations.list(directory)) {
      final name = p.basename(entity.path);
      if (!_hasTransactionPrefix(name, '.arqamy-restore-')) continue;
      if (!directoryPattern.hasMatch(name)) {
        suspicious.add(entity.path);
        continue;
      }
      final type = await _fileOperations.type(entity.path);
      if (type != FileSystemEntityType.directory) {
        suspicious.add(entity.path);
        continue;
      }
      await _assertNoSymlinkComponents(entity.path);
      final transactionDirectory = Directory(entity.path);
      final ids = <String>{};
      for (final child in await _fileOperations.list(transactionDirectory)) {
        final childName = p.basename(child.path);
        if (!_hasTransactionPrefix(childName, 'database-restore-journal-')) {
          continue;
        }
        final match = idPattern.firstMatch(childName);
        final transactionId = match?.group(1);
        if (transactionId == null || !_isValidTransactionId(transactionId)) {
          suspicious.add(child.path);
          continue;
        }
        ids.add(transactionId);
      }
      if (ids.isEmpty) {
        withoutJournals.add(entity.path);
        continue;
      }
      if (ids.length > 1) {
        conflictingDirectories.add(entity.path);
        for (final id in ids) {
          directoriesByTransaction
              .putIfAbsent(id, () => <String>[])
              .add(entity.path);
        }
        continue;
      }
      final transactionId = ids.single;
      directoriesByTransaction
          .putIfAbsent(transactionId, () => <String>[])
          .add(entity.path);
      final transactionService = DatabaseRestoreJournalService(
        transactionDirectory: transactionDirectory,
        fileOperations: _fileOperations,
        uuid: _uuid,
        clock: _clock,
      );
      final discovery = await transactionService._discover(transactionId);
      suspicious.addAll(discovery.suspiciousArtifacts);
      transactions.add(
        DatabaseRestoreDiscoveredJournalTransaction(
          transactionId: transactionId,
          directory: transactionDirectory,
          discovery: discovery,
        ),
      );
    }

    final duplicateIds = <String>[];
    for (final entry in directoriesByTransaction.entries) {
      if (entry.value.length > 1) {
        duplicateIds.add(entry.key);
        conflictingDirectories.addAll(entry.value);
      }
    }
    transactions.sort(
      (left, right) => left.transactionId.compareTo(right.transactionId),
    );
    suspicious.sort();
    withoutJournals.sort();
    duplicateIds.sort();
    final conflictingDirectoryList = conflictingDirectories.toList()..sort();
    return DatabaseRestoreJournalGlobalDiscovery(
      transactions: transactions,
      suspiciousPaths: List.unmodifiable(suspicious),
      conflictingTransactionDirectories: List.unmodifiable(
        conflictingDirectoryList,
      ),
      duplicateTransactionIds: List.unmodifiable(duplicateIds),
      transactionDirectoriesWithoutJournals: List.unmodifiable(withoutJournals),
    );
  }

  /// Loads and validates every published revision of one transaction.
  ///
  /// Startup recovery uses this instead of only reading the latest revision so
  /// a corrupt earlier revision can never be silently ignored.
  Future<List<DatabaseRestoreJournal>> loadPublishedJournalHistory({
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
      return const <DatabaseRestoreJournal>[];
    }
    _throwOnConflictingRevisions(discovery.publishedRevisions);
    _throwOnRevisionGaps(discovery.publishedRevisions);
    final history = <DatabaseRestoreJournal>[];
    for (final revision in discovery.publishedRevisions) {
      history.add(
        await _readPublishedJournal(
          revision,
          transactionId: transactionId,
          expectedActiveDatabasePath: expectedActiveDatabasePath,
          expectedTransactionDirectory: expectedTransactionDirectory,
        ),
      );
    }
    for (var index = 1; index < history.length; index++) {
      final previous = history[index - 1];
      final current = history[index];
      if (current.revision != previous.revision + 1) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.corruptPublishedRevision,
          'The published journal history is not revision-contiguous.',
        );
      }
      if (current.phase != previous.phase &&
          !_isValidPhaseTransition(previous.phase, current.phase)) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
          'The published journal history contains an invalid phase transition.',
        );
      }
    }
    return List.unmodifiable(history);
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

  Future<DatabaseRestoreJournal> recordSafetyBackupVerified(
    DatabaseRestoreJournal journal, {
    required DatabaseRestoreJournalOperationEvidence evidence,
    DateTime? now,
  }) async {
    final pending = journal.pendingOperation;
    if (journal.safetyBackupVerified ||
        pending?.operation !=
            DatabaseRestoreJournalOperation.createSafetyBackup ||
        pending?.mutationKind != DatabaseRestoreJournalMutationKind.create ||
        pending?.destinationPath == null) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'There is no pending safety-backup creation to verify.',
      );
    }
    _validateReconciliationEvidence(
      pending!,
      DatabaseRestoreJournalOperationResolution.completed,
      evidence,
    );
    final updated = journal.copyWith(
      safetyBackupPath: pending.destinationPath,
      safetyBackupVerified: true,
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
    final terminalPhase =
        nextPhase == DatabaseRestoreJournalPhase.sessionPublished ||
        nextPhase == DatabaseRestoreJournalPhase.completed;
    if ((journal.pendingOperation != null &&
            nextPhase != DatabaseRestoreJournalPhase.failed) ||
        (journal.unresolvedOperations.isNotEmpty && terminalPhase) ||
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
    if (terminalPhase) {
      _validateCompletionInvariant(
        journal,
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        phase: nextPhase,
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
        'Resolve the current journal operation before starting another.',
      );
    }
    if (operation.mutationKind == DatabaseRestoreJournalMutationKind.unknown ||
        !_isValidMutation(operation.operation, operation.mutationKind)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidOperation,
        'The journal operation does not declare a valid filesystem action.',
      );
    }
    final trackedOperation = operation.copyWith(
      operationId: operation.operationId.isEmpty
          ? _uuid.v4()
          : operation.operationId,
    );
    if (_operationIdExists(journal, trackedOperation.operationId)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidOperation,
        'The journal operation ID is already in use.',
      );
    }
    final nextPhase = _phaseForPendingOperation(
      journal.phase,
      trackedOperation,
    );
    final rollbackPath =
        operation.operation ==
            DatabaseRestoreJournalOperation.preserveOriginalDatabase
        ? trackedOperation.destinationPath
        : journal.originalRollbackDatabasePath;
    final updated = journal.copyWith(
      phase: nextPhase,
      pendingOperation: trackedOperation,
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
    if (pending == null ||
        journal.unresolvedOperations.any(
          (item) => item.operationId == pending.operationId,
        )) {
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

  /// Classifies a pending operation from filesystem evidence.
  ///
  /// Returns `null` when the evidence cannot prove either outcome; such an
  /// operation is uncertain and must stay unresolved until explicitly
  /// reconciled.
  DatabaseRestoreJournalOperationResolution? classifyOperationEvidence(
    DatabaseRestoreJournalPendingOperation operation,
    DatabaseRestoreJournalOperationEvidence evidence,
  ) {
    for (final resolution in DatabaseRestoreJournalOperationResolution.values) {
      try {
        _validateReconciliationEvidence(operation, resolution, evidence);
        return resolution;
      } on DatabaseRestoreJournalException {
        // Try the next classification.
      }
    }
    return null;
  }

  /// Resolves a pending operation using filesystem evidence.
  ///
  /// A proven completion is journaled directly. A proven non-start is retained
  /// and explicitly reconciled as such. An uncertain outcome is retained as an
  /// unresolved operation and is never silently discarded.
  Future<DatabaseRestoreJournal> inspectPendingOperation(
    DatabaseRestoreJournal journal, {
    required DatabaseRestoreJournalOperationEvidence evidence,
    DateTime? now,
  }) async {
    final pending = journal.pendingOperation;
    if (pending == null) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'There is no pending operation to inspect.',
      );
    }
    final resolution = classifyOperationEvidence(pending, evidence);
    if (resolution == DatabaseRestoreJournalOperationResolution.completed) {
      return completePendingOperation(journal, now: now);
    }
    final retained = await retainPendingOperationForInspection(
      journal,
      now: now,
    );
    if (resolution == null) return retained;
    return reconcileUnresolvedOperation(
      retained,
      operationId: pending.operationId,
      resolution: resolution,
      evidence: evidence,
      now: now,
    );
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
    if (operation.operation ==
            DatabaseRestoreJournalOperation.createSafetyBackup &&
        (!journal.safetyBackupVerified ||
            !_samePath(
              journal.safetyBackupPath ?? '',
              operation.destinationPath,
            ))) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'A safety backup must be verified before creation can be completed.',
      );
    }
    final updated = _completeOperationState(journal, operation, now: now);
    await _persistUpdate(journal, updated);
    return updated;
  }

  Future<DatabaseRestoreJournal> reconcileUnresolvedOperation(
    DatabaseRestoreJournal journal, {
    required String operationId,
    required DatabaseRestoreJournalOperationResolution resolution,
    required DatabaseRestoreJournalOperationEvidence evidence,
    DateTime? now,
  }) async {
    final index = journal.unresolvedOperations.indexWhere(
      (operation) => operation.operationId == operationId,
    );
    if (index < 0) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'The unresolved operation does not exist.',
      );
    }
    final operation = journal.unresolvedOperations[index];
    _validateReconciliationEvidence(operation, resolution, evidence);
    final unresolved = [...journal.unresolvedOperations]..removeAt(index);
    var updated = journal.copyWith(
      unresolvedOperations: unresolved,
      reconciledOperations: [
        ...journal.reconciledOperations,
        DatabaseRestoreJournalReconciledOperation(
          operation: operation,
          resolution: resolution,
        ),
      ],
      revision: journal.revision + 1,
      updatedAt: (now ?? _clock()).toUtc(),
    );
    if (resolution == DatabaseRestoreJournalOperationResolution.completed) {
      updated = _completeOperationState(
        updated,
        operation,
        now: now,
        incrementRevision: false,
      );
    }
    await _persistUpdate(journal, updated);
    return updated;
  }

  DatabaseRestoreJournal _completeOperationState(
    DatabaseRestoreJournal journal,
    DatabaseRestoreJournalPendingOperation operation, {
    DateTime? now,
    bool incrementRevision = true,
  }) {
    if (journal.completedOperations.any(
      (completed) => completed.operationId == operation.operationId,
    )) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidOperation,
        'The journal operation has already been completed.',
      );
    }

    var sidecars = journal.originalSidecars;
    var candidateSidecars = journal.candidateSidecars;
    var completedRestorations = journal.completedRestorationOperations;
    if (_isPreserveSidecar(operation.operation)) {
      if (sidecars.any(
        (item) => _samePath(item.originalPath, operation.sourcePath),
      )) {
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
          ) ||
          suffix == null) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPaths,
          'The candidate sidecar snapshot is invalid or already recorded.',
        );
      }
      candidateSidecars = [
        ...candidateSidecars,
        DatabaseRestoreJournalSidecar(
          originalPath: operation.sourcePath,
          preservedPath: operation.destinationPath,
        ),
      ];
    }
    if (_isOriginalRestoreOperation(operation.operation)) {
      if (_isRestoreSidecar(operation.operation) &&
          !journal.originalSidecars.any(
            (sidecar) => _sidecarRestoreMatches(operation.operation, sidecar),
          )) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.invalidPaths,
          'A sidecar restoration operation is not recorded in the journal.',
        );
      }
      if (!completedRestorations.contains(operation.operation)) {
        completedRestorations = [...completedRestorations, operation.operation];
      }
    }

    final nextPhase = switch (operation.operation) {
      DatabaseRestoreJournalOperation.preserveOriginalDatabase =>
        DatabaseRestoreJournalPhase.originalPreserved,
      DatabaseRestoreJournalOperation.installCandidate =>
        DatabaseRestoreJournalPhase.candidateInstalled,
      DatabaseRestoreJournalOperation.restoreOriginalDatabase =>
        DatabaseRestoreJournalPhase.rollingBack,
      DatabaseRestoreJournalOperation.restoreSafetyBackup =>
        DatabaseRestoreJournalPhase.safetyRestored,
      DatabaseRestoreJournalOperation.publishRecoverySession =>
        DatabaseRestoreJournalPhase.sessionPublished,
      _ => journal.phase,
    };
    final pending =
        journal.pendingOperation?.operationId == operation.operationId
        ? null
        : journal.pendingOperation;
    return journal.copyWith(
      phase: nextPhase,
      pendingOperation: pending,
      originalSidecars: sidecars,
      completedRestorationOperations: completedRestorations,
      completedOperations: [...journal.completedOperations, operation],
      candidateSidecars: candidateSidecars,
      safetyBackupPath:
          operation.operation ==
              DatabaseRestoreJournalOperation.createSafetyBackup
          ? operation.destinationPath
          : journal.safetyBackupPath,
      safetyBackupVerified:
          operation.operation ==
              DatabaseRestoreJournalOperation.createSafetyBackup
          ? true
          : journal.safetyBackupVerified,
      revision: incrementRevision ? journal.revision + 1 : journal.revision,
      updatedAt: (now ?? _clock()).toUtc(),
    );
  }

  void _validateReconciliationEvidence(
    DatabaseRestoreJournalPendingOperation operation,
    DatabaseRestoreJournalOperationResolution resolution,
    DatabaseRestoreJournalOperationEvidence evidence,
  ) {
    final matched = switch (operation.mutationKind) {
      DatabaseRestoreJournalMutationKind.copy =>
        resolution == DatabaseRestoreJournalOperationResolution.completed
            ? evidence.sourceExists &&
                  evidence.destinationExists &&
                  evidence.contentsMatch
            : evidence.sourceExists && !evidence.destinationExists,
      DatabaseRestoreJournalMutationKind.rename =>
        resolution == DatabaseRestoreJournalOperationResolution.completed
            ? !evidence.sourceExists && evidence.destinationExists
            : evidence.sourceExists && !evidence.destinationExists,
      DatabaseRestoreJournalMutationKind.create =>
        resolution == DatabaseRestoreJournalOperationResolution.completed
            ? evidence.destinationExists &&
                  evidence.destinationManifestExists &&
                  !evidence.partialBackupExists &&
                  !evidence.partialManifestExists &&
                  evidence.safetyBackupVerified
            : !evidence.destinationExists &&
                  !evidence.destinationManifestExists &&
                  !evidence.partialBackupExists &&
                  !evidence.partialManifestExists,
      DatabaseRestoreJournalMutationKind.publish =>
        resolution == DatabaseRestoreJournalOperationResolution.completed
            ? evidence.publicationConfirmed
            : !evidence.publicationConfirmed &&
                  evidence.sourceExists &&
                  evidence.destinationExists,
      DatabaseRestoreJournalMutationKind.unknown => false,
    };
    if (!matched) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'Filesystem evidence does not prove the requested operation '
        'reconciliation.',
      );
    }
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
    _validateOperationHistory(journal, expectedTransactionDirectory);
    if (journal.phase == DatabaseRestoreJournalPhase.sessionPublished ||
        journal.phase == DatabaseRestoreJournalPhase.completed) {
      _validateCompletionInvariant(
        journal,
        DatabaseRestoreJournalErrorCode.malformedJournal,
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

    // Path validation runs before semantic consistency so an unsafe generated
    // artifact is always reported as an invalid path, never masked by a state
    // consistency error.
    if (journal.safetyBackupVerified != (journal.safetyBackupPath != null)) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.malformedJournal,
        'Safety-backup verification state does not match its recorded path.',
      );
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

  void _validateOperationHistory(
    DatabaseRestoreJournal journal,
    String expectedTransactionDirectory,
  ) {
    final completedIds = journal.completedOperations
        .map((operation) => operation.operationId)
        .toList();
    final unresolvedIds = journal.unresolvedOperations
        .map((operation) => operation.operationId)
        .toList();
    final reconciledIds = journal.reconciledOperations
        .map((operation) => operation.operation.operationId)
        .toList();
    bool hasDuplicates(List<String> values) =>
        values.any((value) => value.isEmpty) ||
        values.toSet().length != values.length;
    if (hasDuplicates(completedIds) ||
        hasDuplicates(unresolvedIds) ||
        hasDuplicates(reconciledIds) ||
        journal.pendingOperation?.operationId.isEmpty == true ||
        unresolvedIds.any(
          (id) => completedIds.contains(id) || reconciledIds.contains(id),
        ) ||
        (journal.pendingOperation != null &&
            (completedIds.contains(journal.pendingOperation!.operationId) ||
                unresolvedIds.contains(journal.pendingOperation!.operationId) ||
                reconciledIds.contains(
                  journal.pendingOperation!.operationId,
                )))) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.malformedJournal,
        'Journal operation history contains conflicting operation IDs.',
      );
    }

    for (final operation in [
      ...journal.completedOperations,
      ...journal.unresolvedOperations,
      if (journal.pendingOperation != null) journal.pendingOperation!,
      ...journal.reconciledOperations.map((item) => item.operation),
    ]) {
      _validateUnresolvedOperation(
        journal,
        operation,
        expectedTransactionDirectory,
      );
    }
    for (final reconciled in journal.reconciledOperations) {
      final markedCompleted = completedIds.contains(
        reconciled.operation.operationId,
      );
      if (markedCompleted !=
          (reconciled.resolution ==
              DatabaseRestoreJournalOperationResolution.completed)) {
        throw const DatabaseRestoreJournalException(
          DatabaseRestoreJournalErrorCode.malformedJournal,
          'Reconciled operation history does not match its resolution.',
        );
      }
    }
    final completedSafetyBackup = journal.completedOperations.any(
      (operation) =>
          operation.operation ==
          DatabaseRestoreJournalOperation.createSafetyBackup,
    );
    final pendingSafetyBackup =
        journal.pendingOperation?.operation ==
        DatabaseRestoreJournalOperation.createSafetyBackup;
    if (journal.safetyBackupVerified &&
        !completedSafetyBackup &&
        !(pendingSafetyBackup &&
            _samePath(
              journal.safetyBackupPath!,
              journal.pendingOperation!.destinationPath,
            ))) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.malformedJournal,
        'A verified safety backup has no matching journal operation.',
      );
    }
  }

  void _validateCompletionInvariant(
    DatabaseRestoreJournal journal,
    DatabaseRestoreJournalErrorCode errorCode, {
    DatabaseRestoreJournalPhase? phase,
  }) {
    final effectivePhase = phase ?? journal.phase;
    final completedSafetyBackup = journal.completedOperations.any(
      (operation) =>
          operation.operation ==
              DatabaseRestoreJournalOperation.createSafetyBackup &&
          operation.mutationKind == DatabaseRestoreJournalMutationKind.create &&
          _samePath(operation.destinationPath, journal.safetyBackupPath ?? ''),
    );
    final publishedSession = journal.completedOperations.any(
      (operation) =>
          operation.operation ==
              DatabaseRestoreJournalOperation.publishRecoverySession &&
          operation.mutationKind ==
              DatabaseRestoreJournalMutationKind.publish &&
          _samePath(operation.sourcePath, journal.activeDatabasePath) &&
          _samePath(operation.destinationPath, journal.activeDatabasePath),
    );
    final safetyRecoveryCompleted = journal.completedOperations.any(
      (operation) =>
          operation.operation ==
          DatabaseRestoreJournalOperation.restoreSafetyBackup,
    );
    final originalRestoreStarted = journal.completedRestorationOperations
        .contains(DatabaseRestoreJournalOperation.restoreOriginalDatabase);
    final originalSidecarsReconciled = journal.originalSidecars.every(
      (sidecar) => journal.completedOperations.any(
        (operation) =>
            (_isRestoreSidecar(operation.operation) ||
                operation.operation ==
                    DatabaseRestoreJournalOperation
                        .undoOriginalSidecarPreservation) &&
            _samePath(operation.sourcePath, sidecar.preservedPath) &&
            _samePath(operation.destinationPath, sidecar.originalPath),
      ),
    );
    final abortedWithOriginalSidecars =
        !safetyRecoveryCompleted &&
        journal.phase == DatabaseRestoreJournalPhase.aborted &&
        journal.originalSidecars.isNotEmpty;
    final candidateSidecarsReconciled = journal.candidateSidecars.every(
      (sidecar) => journal.completedOperations.any(
        (operation) =>
            _isCandidateSidecarSnapshot(operation.operation) &&
            _samePath(operation.sourcePath, sidecar.originalPath) &&
            _samePath(operation.destinationPath, sidecar.preservedPath),
      ),
    );
    if ((effectivePhase != DatabaseRestoreJournalPhase.sessionPublished &&
            effectivePhase != DatabaseRestoreJournalPhase.completed) ||
        journal.pendingOperation != null ||
        journal.unresolvedOperations.isNotEmpty ||
        !journal.safetyBackupVerified ||
        journal.safetyBackupPath == null ||
        !completedSafetyBackup ||
        !publishedSession ||
        (originalRestoreStarted &&
            !safetyRecoveryCompleted &&
            (!_hasCompletedOriginalRestoration(journal) ||
                !originalSidecarsReconciled)) ||
        (abortedWithOriginalSidecars && !originalSidecarsReconciled) ||
        !candidateSidecarsReconciled) {
      throw DatabaseRestoreJournalException(
        errorCode,
        'The restore transaction cannot complete while filesystem work, '
        'safety-backup verification, sidecar reconciliation, or session '
        'publication is incomplete.',
      );
    }
  }

  void _validatePendingOperation(
    DatabaseRestoreJournal journal,
    String expectedTransactionDirectory,
  ) {
    final pending = journal.pendingOperation;
    if (pending == null) return;
    if (pending.operationId.isEmpty ||
        (pending.mutationKind != DatabaseRestoreJournalMutationKind.unknown &&
            !_isValidMutation(pending.operation, pending.mutationKind))) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidOperation,
        'The pending operation has invalid mutation metadata.',
      );
    }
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
            (journal.safetyBackupPath == null ||
                (journal.safetyBackupVerified &&
                    _samePath(
                      journal.safetyBackupPath!,
                      pending.destinationPath,
                    ))) &&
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
    if (operation.operationId.isEmpty ||
        (operation.mutationKind != DatabaseRestoreJournalMutationKind.unknown &&
            !_isValidMutation(operation.operation, operation.mutationKind))) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidOperation,
        'The operation has invalid mutation metadata.',
      );
    }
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
    required DatabaseRestoreJournalMutationKind mutationKind,
    required String sourcePath,
    required String destinationPath,
    required Future<void> Function() action,
  }) async {
    journal = await _service.recordPendingOperation(
      journal,
      DatabaseRestoreJournalPendingOperation(
        operation: operation,
        mutationKind: mutationKind,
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

  Future<void> reconcileUnresolvedOperation({
    required String operationId,
    required DatabaseRestoreJournalOperationResolution resolution,
    required DatabaseRestoreJournalOperationEvidence evidence,
  }) async {
    journal = await _service.reconcileUnresolvedOperation(
      journal,
      operationId: operationId,
      resolution: resolution,
      evidence: evidence,
    );
  }

  Future<void> recordSafetyBackupVerified({
    required DatabaseRestoreJournalOperationEvidence evidence,
  }) async {
    journal = await _service.recordSafetyBackupVerified(
      journal,
      evidence: evidence,
    );
  }

  /// Inspects the pending filesystem operation and journals its classified
  /// outcome. Uncertain outcomes remain unresolved for explicit reconciliation.
  Future<DatabaseRestoreJournalOperationResolution?>
  inspectPendingOperationAfterInspection({
    required DatabaseRestoreJournalOperationEvidence evidence,
  }) async {
    final pending = journal.pendingOperation;
    if (pending == null) {
      throw const DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.invalidPhaseTransition,
        'There is no pending operation to inspect.',
      );
    }
    final resolution = _service.classifyOperationEvidence(pending, evidence);
    journal = await _service.inspectPendingOperation(
      journal,
      evidence: evidence,
    );
    return resolution;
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

bool _requiredBool(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) {
    throw DatabaseRestoreJournalException(
      DatabaseRestoreJournalErrorCode.missingRequiredField,
      'The journal is missing the required "$key" field.',
    );
  }
  final value = map[key];
  if (value is bool) return value;
  throw DatabaseRestoreJournalException(
    DatabaseRestoreJournalErrorCode.malformedJournal,
    'The journal "$key" field must be a boolean.',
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
      if (formatVersion < _previousFormatVersion &&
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
      if (formatVersion < _previousFormatVersion &&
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

DatabaseRestoreJournalMutationKind _parseMutationKind(String value) {
  for (final kind in DatabaseRestoreJournalMutationKind.values) {
    if (kind.name == value) return kind;
  }
  throw DatabaseRestoreJournalException(
    DatabaseRestoreJournalErrorCode.invalidOperation,
    'The journal mutation kind "$value" is invalid.',
  );
}

String _legacyOperationId(
  DatabaseRestoreJournalOperation operation,
  Map<String, Object?> map,
) {
  final source = _requiredString(map, 'sourcePath');
  final destination = _requiredString(map, 'destinationPath');
  final encoded = base64Url.encode(utf8.encode('$source\u0000$destination'));
  return 'legacy-${operation.name}-$encoded';
}

DatabaseRestoreJournalMutationKind _legacyMutationKind(
  DatabaseRestoreJournalOperation operation,
) => switch (operation) {
  DatabaseRestoreJournalOperation.stageCandidateFile ||
  DatabaseRestoreJournalOperation.stageManifestFile ||
  DatabaseRestoreJournalOperation.snapshotCandidateJournalSidecar ||
  DatabaseRestoreJournalOperation.snapshotCandidateWalSidecar ||
  DatabaseRestoreJournalOperation.snapshotCandidateShmSidecar ||
  DatabaseRestoreJournalOperation.restoreCandidateJournalSidecar ||
  DatabaseRestoreJournalOperation.restoreCandidateWalSidecar ||
  DatabaseRestoreJournalOperation.restoreCandidateShmSidecar ||
  DatabaseRestoreJournalOperation.restoreSafetyBackup =>
    DatabaseRestoreJournalMutationKind.copy,
  DatabaseRestoreJournalOperation.createSafetyBackup =>
    DatabaseRestoreJournalMutationKind.create,
  DatabaseRestoreJournalOperation.preserveOriginalDatabase ||
  DatabaseRestoreJournalOperation.preserveJournalSidecar ||
  DatabaseRestoreJournalOperation.preserveWalSidecar ||
  DatabaseRestoreJournalOperation.preserveShmSidecar ||
  DatabaseRestoreJournalOperation.installCandidate ||
  DatabaseRestoreJournalOperation.quarantineActiveDatabase ||
  DatabaseRestoreJournalOperation.quarantineJournalSidecar ||
  DatabaseRestoreJournalOperation.quarantineWalSidecar ||
  DatabaseRestoreJournalOperation.quarantineShmSidecar =>
    DatabaseRestoreJournalMutationKind.rename,
  DatabaseRestoreJournalOperation.publishRecoverySession =>
    DatabaseRestoreJournalMutationKind.publish,
  DatabaseRestoreJournalOperation.undoOriginalSidecarPreservation ||
  DatabaseRestoreJournalOperation.restoreOriginalDatabase ||
  DatabaseRestoreJournalOperation.restoreJournalSidecar ||
  DatabaseRestoreJournalOperation.restoreWalSidecar ||
  DatabaseRestoreJournalOperation.restoreShmSidecar =>
    DatabaseRestoreJournalMutationKind.unknown,
};

bool _isValidMutation(
  DatabaseRestoreJournalOperation operation,
  DatabaseRestoreJournalMutationKind mutation,
) {
  final allowed = switch (operation) {
    DatabaseRestoreJournalOperation.stageCandidateFile ||
    DatabaseRestoreJournalOperation.stageManifestFile ||
    DatabaseRestoreJournalOperation.snapshotCandidateJournalSidecar ||
    DatabaseRestoreJournalOperation.snapshotCandidateWalSidecar ||
    DatabaseRestoreJournalOperation.snapshotCandidateShmSidecar ||
    DatabaseRestoreJournalOperation.restoreCandidateJournalSidecar ||
    DatabaseRestoreJournalOperation.restoreCandidateWalSidecar ||
    DatabaseRestoreJournalOperation.restoreCandidateShmSidecar ||
    DatabaseRestoreJournalOperation.restoreSafetyBackup => {
      DatabaseRestoreJournalMutationKind.copy,
    },
    DatabaseRestoreJournalOperation.createSafetyBackup => {
      DatabaseRestoreJournalMutationKind.create,
    },
    DatabaseRestoreJournalOperation.preserveOriginalDatabase ||
    DatabaseRestoreJournalOperation.preserveJournalSidecar ||
    DatabaseRestoreJournalOperation.preserveWalSidecar ||
    DatabaseRestoreJournalOperation.preserveShmSidecar ||
    DatabaseRestoreJournalOperation.installCandidate ||
    DatabaseRestoreJournalOperation.quarantineActiveDatabase ||
    DatabaseRestoreJournalOperation.quarantineJournalSidecar ||
    DatabaseRestoreJournalOperation.quarantineWalSidecar ||
    DatabaseRestoreJournalOperation.quarantineShmSidecar => {
      DatabaseRestoreJournalMutationKind.rename,
    },
    DatabaseRestoreJournalOperation.publishRecoverySession => {
      DatabaseRestoreJournalMutationKind.publish,
    },
    DatabaseRestoreJournalOperation.undoOriginalSidecarPreservation ||
    DatabaseRestoreJournalOperation.restoreOriginalDatabase ||
    DatabaseRestoreJournalOperation.restoreJournalSidecar ||
    DatabaseRestoreJournalOperation.restoreWalSidecar ||
    DatabaseRestoreJournalOperation.restoreShmSidecar => {
      DatabaseRestoreJournalMutationKind.copy,
      DatabaseRestoreJournalMutationKind.rename,
    },
  };
  return allowed.contains(mutation);
}

bool _isValidTransactionId(String value) => RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
).hasMatch(value);

bool _operationIdExists(DatabaseRestoreJournal journal, String operationId) =>
    journal.pendingOperation?.operationId == operationId ||
    journal.unresolvedOperations.any(
      (operation) => operation.operationId == operationId,
    ) ||
    journal.completedOperations.any(
      (operation) => operation.operationId == operationId,
    ) ||
    journal.reconciledOperations.any(
      (operation) => operation.operation.operationId == operationId,
    );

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

void _throwOnRevisionGaps(List<DatabaseRestoreJournalRevision> revisions) {
  for (var index = 0; index < revisions.length; index++) {
    final expected = index + 1;
    if (revisions[index].revision != expected) {
      throw DatabaseRestoreJournalException(
        DatabaseRestoreJournalErrorCode.corruptPublishedRevision,
        'The published journal history is missing revision $expected.',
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
