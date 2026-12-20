import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Creates and validates independent SQLite snapshots of the operational DB.
///
/// This service deliberately does not restore, schedule, encrypt, or retain
/// backups. Those responsibilities belong to later backup stages.
class FullDatabaseBackupService {
  FullDatabaseBackupService({
    required AppDatabase database,
    required String sourceDatabasePath,
  }) : _database = database,
       _sourceDatabasePath = sourceDatabasePath;

  final AppDatabase _database;
  final String _sourceDatabasePath;

  static const int manifestVersion = 1;
  static const String checksumAlgorithm = 'SHA-256';
  static const Uuid _uuid = Uuid();

  static const List<String> _expectedTables = [
    'currencies',
    'parties',
    'party_roles',
    'financial_accounts',
    'invoices',
    'invoice_lines',
    'payment_identities',
    'cash_events',
    'financial_transactions',
    'cash_event_versions',
    'cash_event_heads',
    'reconciliation_cases',
    'suspense_resolutions',
    'suspense_entries',
    'invoice_allocations',
    'allocation_reversals',
    'allocation_status_history',
    'payment_refunds',
    'refund_financial_transactions',
    'refund_allocation_reversals',
    'invoice_lifecycle_events',
    'legacy_migration_runs',
    'legacy_migration_occurrences',
    'legacy_party_review_decisions',
    'legacy_invoice_import_runs',
    'legacy_invoice_import_occurrences',
    'legacy_invoice_import_attempts',
    'legacy_invoice_import_events',
    'legacy_invoice_occurrence_mappings',
  ];

  /// Creates a validated full database backup and its integrity manifest.
  ///
  /// The SQLite file and manifest are first written to temporary paths in the
  /// destination directory. The manifest is published last; if publication
  /// fails, the already-published SQLite file is removed.
  Future<File> createBackup({
    Directory? destinationDirectory,
    File? destinationFile,
    DateTime? now,
  }) async {
    final sourceFile = File(_sourceDatabasePath);
    if (!await sourceFile.exists()) {
      throw FileSystemException(
        'The source database file does not exist.',
        _sourceDatabasePath,
      );
    }

    final versionRow = await _database
        .customSelect('SELECT sqlite_version() AS version')
        .getSingle();
    final sqliteVersion = versionRow.read<String>('version');
    if (!isVacuumIntoSupported(sqliteVersion)) {
      throw UnsupportedError(
        'SQLite $sqliteVersion does not support VACUUM INTO; version 3.27.0 '
        'or newer is required.',
      );
    }

    final folder =
        destinationDirectory ??
        Directory(
          p.join(
            (await getApplicationDocumentsDirectory()).path,
            'backups',
            'database',
          ),
        );
    await folder.create(recursive: true);

    final timestamp = now ?? DateTime.now();
    final paths = await _allocateBackupPaths(
      folder,
      timestamp,
      destinationFile: destinationFile,
    );
    final temporaryFile = paths.temporaryFile;
    final finalFile = paths.finalFile;
    final temporaryManifest = paths.temporaryManifest;
    final finalManifest = paths.finalManifest;
    var backupPublished = false;
    final preserveIncompleteArtifacts = destinationFile != null;

    try {
      await _database.customStatement('VACUUM INTO ?', [temporaryFile.path]);

      await _validateSnapshot(
        temporaryFile,
        expectedSchemaVersion: _database.schemaVersion,
      );

      final fileSize = await temporaryFile.length();
      final checksum = await _calculateSha256(temporaryFile);
      final manifest = <String, Object>{
        'manifest_version': manifestVersion,
        'backup_id': _uuid.v4(),
        'backup_type': 'full_database',
        'created_at': timestamp.toIso8601String(),
        'database_schema_version': _database.schemaVersion,
        'file_name': p.basename(finalFile.path),
        'file_size_bytes': fileSize,
        'checksum_algorithm': checksumAlgorithm,
        'checksum': checksum,
      };

      await temporaryManifest.writeAsString(
        const JsonEncoder.withIndent('  ').convert(manifest),
        flush: true,
      );

      await temporaryFile.rename(finalFile.path);
      backupPublished = true;
      await temporaryManifest.rename(finalManifest.path);
      return finalFile;
    } catch (_) {
      if (!preserveIncompleteArtifacts) {
        await _deleteDatabaseArtifacts(temporaryFile);
        await _deleteIfExists(temporaryManifest);
        if (backupPublished) await _deleteDatabaseArtifacts(finalFile);
      }
      rethrow;
    }
  }

  /// Lists SQLite backup candidates from the application backup directory.
  ///
  /// Completed `.sqlite` files and orphaned `.json` manifests are included.
  /// Temporary files and unrelated files are ignored. Invalid or incomplete
  /// pairs remain visible with a failed verification result.
  Future<List<DatabaseBackupCatalogEntry>> listBackups({
    Directory? sourceDirectory,
  }) async {
    final folder =
        sourceDirectory ??
        Directory(
          p.join(
            (await getApplicationDocumentsDirectory()).path,
            'backups',
            'database',
          ),
        );
    if (!await folder.exists()) return const [];

    final entities = await folder.list(followLinks: false).toList();

    final entries = <DatabaseBackupCatalogEntry>[];
    final sqliteFiles = entities
        .where(
          (entity) =>
              entity is File &&
              p.extension(entity.path).toLowerCase() == '.sqlite',
        )
        .cast<File>()
        .toList();
    final pairedManifestPaths = sqliteFiles
        .map((file) => _normalizeCatalogPath(manifestFileFor(file).path))
        .toSet();

    for (final file in sqliteFiles) {
      final verification = await verifyBackup(file);
      final metadata = await _readCatalogManifest(manifestFileFor(file));
      entries.add(
        DatabaseBackupCatalogEntry(
          backupFile: file,
          manifestFile: manifestFileFor(file),
          createdAt: metadata.createdAt,
          databaseSchemaVersion: metadata.schemaVersion,
          fileSizeBytes: metadata.fileSizeBytes,
          verification: verification,
        ),
      );
    }

    final orphanManifests = entities
        .where(
          (entity) =>
              entity is File &&
              p.extension(entity.path).toLowerCase() == '.json' &&
              !pairedManifestPaths.contains(_normalizeCatalogPath(entity.path)),
        )
        .cast<File>();
    for (final manifestFile in orphanManifests) {
      final metadata = await _readCatalogManifest(manifestFile);
      entries.add(
        DatabaseBackupCatalogEntry(
          backupFile: null,
          manifestFile: manifestFile,
          createdAt: metadata.createdAt,
          databaseSchemaVersion: metadata.schemaVersion,
          fileSizeBytes: metadata.fileSizeBytes,
          verification: const BackupVerificationResult.failure(
            'The corresponding SQLite backup file is missing.',
          ),
        ),
      );
    }

    entries.sort((left, right) {
      final leftDate = left.createdAt;
      final rightDate = right.createdAt;
      if (leftDate == null && rightDate != null) return 1;
      if (leftDate != null && rightDate == null) return -1;
      if (leftDate != null && rightDate != null) {
        final byDate = rightDate.compareTo(leftDate);
        if (byDate != 0) return byDate;
      }
      return _catalogEntryPath(right).compareTo(_catalogEntryPath(left));
    });
    return List.unmodifiable(entries);
  }

  String _catalogEntryPath(DatabaseBackupCatalogEntry entry) =>
      entry.backupFile?.path ?? entry.manifestFile.path;

  String _normalizeCatalogPath(String path) {
    final normalized = p.normalize(path);
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  Future<_CatalogManifestMetadata> _readCatalogManifest(
    File manifestFile,
  ) async {
    try {
      final decoded = jsonDecode(await manifestFile.readAsString());
      if (decoded is Map<String, dynamic>) {
        final rawDate = decoded['created_at'];
        final rawVersion = decoded['database_schema_version'];
        final rawSize = decoded['file_size_bytes'];
        return _CatalogManifestMetadata(
          createdAt: rawDate is String ? DateTime.tryParse(rawDate) : null,
          schemaVersion: rawVersion is int ? rawVersion : null,
          fileSizeBytes: rawSize is int ? rawSize : null,
        );
      }
    } on FormatException {
      // Keep malformed entries visible with their verification failure.
    } on FileSystemException {
      // The verification result contains the corresponding read failure.
    }
    return const _CatalogManifestMetadata();
  }

  /// Returns the manifest path associated with [backupFile].
  static File manifestFileFor(File backupFile) =>
      File(p.setExtension(backupFile.path, '.json'));

  /// Verifies a backup against its adjacent versioned JSON manifest.
  ///
  /// This establishes consistency with the manifest; it does not authenticate
  /// the manifest itself.
  Future<BackupVerificationResult> verifyBackup(File backupFile) async {
    if (!await backupFile.exists()) {
      return const BackupVerificationResult.failure(
        'Backup file does not exist.',
      );
    }

    final manifestFile = manifestFileFor(backupFile);
    if (!await manifestFile.exists()) {
      return const BackupVerificationResult.failure(
        'Backup manifest does not exist.',
      );
    }

    try {
      final decoded = jsonDecode(await manifestFile.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return const BackupVerificationResult.failure(
          'Backup manifest must contain a JSON object.',
        );
      }

      final version = decoded['manifest_version'];
      if (version != manifestVersion) {
        return const BackupVerificationResult.failure(
          'Unsupported backup manifest version.',
        );
      }

      if (decoded['backup_type'] != 'full_database' ||
          decoded['backup_id'] is! String ||
          (decoded['backup_id'] as String).isEmpty ||
          decoded['created_at'] is! String ||
          decoded['database_schema_version'] is! int) {
        return const BackupVerificationResult.failure(
          'Backup manifest metadata is invalid.',
        );
      }

      if (decoded['file_name'] != p.basename(backupFile.path)) {
        return const BackupVerificationResult.failure(
          'Backup filename does not match the manifest.',
        );
      }

      final expectedSize = decoded['file_size_bytes'];
      if (expectedSize is! int || expectedSize < 1) {
        return const BackupVerificationResult.failure(
          'Backup manifest file size is invalid.',
        );
      }
      final actualSize = await backupFile.length();
      if (actualSize != expectedSize) {
        return const BackupVerificationResult.failure(
          'Backup file size does not match the manifest.',
        );
      }

      if (decoded['checksum_algorithm'] != checksumAlgorithm) {
        return const BackupVerificationResult.failure(
          'Unsupported backup checksum algorithm.',
        );
      }

      final expectedChecksum = decoded['checksum'];
      if (expectedChecksum is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(expectedChecksum)) {
        return const BackupVerificationResult.failure(
          'Backup manifest checksum is invalid.',
        );
      }

      final actualChecksum = await _calculateSha256(backupFile);
      if (actualChecksum != expectedChecksum) {
        return const BackupVerificationResult.failure(
          'Backup checksum does not match the manifest.',
        );
      }

      if (await backupFile.length() != actualSize) {
        return const BackupVerificationResult.failure(
          'Backup file changed during verification.',
        );
      }

      return BackupVerificationResult.success(
        fileSizeBytes: actualSize,
        checksum: actualChecksum,
      );
    } on FormatException {
      return const BackupVerificationResult.failure(
        'Backup manifest contains invalid JSON.',
      );
    } on FileSystemException catch (error) {
      return BackupVerificationResult.failure(
        'Could not read backup files: ${error.message}',
      );
    }
  }

  /// Validates that [backupFile] is safe to offer as a restore candidate.
  ///
  /// The manifest checksum is checked first, followed by strict application
  /// schema compatibility and read-only SQLite structural checks. This method
  /// never runs migrations or modifies the candidate database.
  Future<DatabaseRestoreCandidateValidationResult> validateRestoreCandidate(
    File backupFile,
  ) async {
    if (p.extension(backupFile.path).toLowerCase() != '.sqlite') {
      return const DatabaseRestoreCandidateValidationResult.failure(
        'Restore candidate must be a .sqlite file.',
      );
    }

    final verification = await verifyBackup(backupFile);
    if (!verification.isValid) {
      return DatabaseRestoreCandidateValidationResult.failure(
        verification.failureReason ?? 'Backup verification failed.',
      );
    }

    final manifestFile = manifestFileFor(backupFile);
    try {
      final decoded = jsonDecode(await manifestFile.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return const DatabaseRestoreCandidateValidationResult.failure(
          'Backup manifest must contain a JSON object.',
        );
      }
      final manifestSchemaVersion = decoded['database_schema_version'];
      if (manifestSchemaVersion != _database.schemaVersion) {
        return DatabaseRestoreCandidateValidationResult.failure(
          'Unsupported backup schema version $manifestSchemaVersion. '
          'This app supports schema version ${_database.schemaVersion}.',
        );
      }
    } on FormatException {
      return const DatabaseRestoreCandidateValidationResult.failure(
        'Backup manifest contains invalid JSON.',
      );
    } on FileSystemException catch (error) {
      return DatabaseRestoreCandidateValidationResult.failure(
        'Could not read backup manifest: ${error.message}',
      );
    }

    final inspector = _BackupValidationDatabase(
      NativeDatabase(
        backupFile,
        setup: (connection) => connection.execute('PRAGMA foreign_keys = ON'),
        enableMigrations: false,
      ),
      _database.schemaVersion,
    );

    try {
      final versionRow = await inspector
          .customSelect('PRAGMA user_version')
          .getSingle();
      final actualSchemaVersion = versionRow.read<int>('user_version');
      if (actualSchemaVersion != _database.schemaVersion) {
        return DatabaseRestoreCandidateValidationResult.failure(
          'SQLite schema version $actualSchemaVersion does not match the '
          'supported version ${_database.schemaVersion}.',
        );
      }

      final tableRows = await inspector
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get();
      final actualTables = tableRows
          .map((row) => row.read<String>('name'))
          .toSet();
      final missingTables = _expectedTables
          .where((table) => !actualTables.contains(table))
          .toList();
      if (missingTables.isNotEmpty) {
        return DatabaseRestoreCandidateValidationResult.failure(
          'Backup is missing required tables: ${missingTables.join(', ')}.',
        );
      }

      final integrityRows = await inspector
          .customSelect('PRAGMA integrity_check')
          .get();
      if (integrityRows.length != 1 ||
          integrityRows.single.read<String>('integrity_check') != 'ok') {
        return const DatabaseRestoreCandidateValidationResult.failure(
          'SQLite integrity_check failed for the backup.',
        );
      }

      final foreignKeyRows = await inspector
          .customSelect('PRAGMA foreign_key_check')
          .get();
      if (foreignKeyRows.isNotEmpty) {
        return const DatabaseRestoreCandidateValidationResult.failure(
          'SQLite foreign_key_check found violations in the backup.',
        );
      }

      return DatabaseRestoreCandidateValidationResult.success(
        schemaVersion: actualSchemaVersion,
        fileSizeBytes: verification.fileSizeBytes!,
        checksum: verification.checksum!,
      );
    } catch (error) {
      return DatabaseRestoreCandidateValidationResult.failure(
        'Could not open or validate SQLite backup: $error',
      );
    } finally {
      await inspector.close();
    }
  }

  /// Validates an installed or rollback database without requiring a
  /// backup manifest. It opens an independent inspection connection with
  /// migrations disabled and performs no writes to the database.
  Future<DatabaseRestoreCandidateValidationResult> validateDatabaseFile(
    File databaseFile,
  ) async {
    if (!await databaseFile.exists()) {
      return const DatabaseRestoreCandidateValidationResult.failure(
        'Database file does not exist.',
      );
    }

    final inspector = _BackupValidationDatabase(
      NativeDatabase(
        databaseFile,
        setup: (connection) => connection.execute('PRAGMA foreign_keys = ON'),
        enableMigrations: false,
      ),
      _database.schemaVersion,
    );

    try {
      final versionRow = await inspector
          .customSelect('PRAGMA user_version')
          .getSingle();
      final actualSchemaVersion = versionRow.read<int>('user_version');
      if (actualSchemaVersion != _database.schemaVersion) {
        return DatabaseRestoreCandidateValidationResult.failure(
          'SQLite schema version $actualSchemaVersion does not match the '
          'supported version ${_database.schemaVersion}.',
        );
      }

      final tableRows = await inspector
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get();
      final actualTables = tableRows
          .map((row) => row.read<String>('name'))
          .toSet();
      final missingTables = _expectedTables
          .where((table) => !actualTables.contains(table))
          .toList();
      if (missingTables.isNotEmpty) {
        return DatabaseRestoreCandidateValidationResult.failure(
          'Database is missing required tables: ${missingTables.join(', ')}.',
        );
      }

      final integrityRows = await inspector
          .customSelect('PRAGMA integrity_check')
          .get();
      if (integrityRows.length != 1 ||
          integrityRows.single.read<String>('integrity_check') != 'ok') {
        return const DatabaseRestoreCandidateValidationResult.failure(
          'SQLite integrity_check failed for the database.',
        );
      }

      final foreignKeyRows = await inspector
          .customSelect('PRAGMA foreign_key_check')
          .get();
      if (foreignKeyRows.isNotEmpty) {
        return const DatabaseRestoreCandidateValidationResult.failure(
          'SQLite foreign_key_check found violations in the database.',
        );
      }

      return DatabaseRestoreCandidateValidationResult.success(
        schemaVersion: actualSchemaVersion,
        fileSizeBytes: await databaseFile.length(),
        checksum: await _calculateSha256(databaseFile),
      );
    } catch (error) {
      return DatabaseRestoreCandidateValidationResult.failure(
        'Could not open or validate SQLite database: $error',
      );
    } finally {
      await inspector.close();
    }
  }

  Future<String> _calculateSha256(File file) async =>
      (await sha256.bind(file.openRead()).first).toString();

  /// SQLite added VACUUM INTO in version 3.27.0.
  static bool isVacuumIntoSupported(String version) {
    final match = RegExp(r'^(\d+)\.(\d+)\.(\d+)').firstMatch(version);
    if (match == null) return false;

    final major = int.parse(match.group(1)!);
    final minor = int.parse(match.group(2)!);
    final patch = int.parse(match.group(3)!);

    if (major != 3) return major > 3;
    if (minor != 27) return minor > 27;
    return patch >= 0;
  }

  Future<Map<String, int>> _readTableCounts(GeneratedDatabase database) async {
    final counts = <String, int>{};
    for (final table in _expectedTables) {
      final row = await database
          .customSelect('SELECT COUNT(*) AS row_count FROM "$table"')
          .getSingle();
      counts[table] = row.read<int>('row_count');
    }
    return counts;
  }

  Future<void> _validateSnapshot(
    File snapshot, {
    required int expectedSchemaVersion,
  }) async {
    if (!await snapshot.exists() || await snapshot.length() == 0) {
      throw StateError('SQLite did not produce a non-empty backup file.');
    }

    final inspector = _BackupValidationDatabase(
      NativeDatabase(
        snapshot,
        setup: (connection) => connection.execute('PRAGMA foreign_keys = ON'),
        enableMigrations: false,
      ),
      expectedSchemaVersion,
    );

    try {
      final versionRow = await inspector
          .customSelect('PRAGMA user_version')
          .getSingle();
      final actualSchemaVersion = versionRow.read<int>('user_version');
      if (actualSchemaVersion != expectedSchemaVersion) {
        throw StateError(
          'Backup schema version $actualSchemaVersion does not match '
          'the source version $expectedSchemaVersion.',
        );
      }

      final tableRows = await inspector
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get();
      final actualTables = tableRows
          .map((row) => row.read<String>('name'))
          .toSet();
      if (!actualTables.containsAll(_expectedTables)) {
        final missing = _expectedTables
            .where((table) => !actualTables.contains(table))
            .join(', ');
        throw StateError('Backup is missing expected tables: $missing.');
      }

      // Read every expected table's row count from the independent copy.
      // Do not compare with counts collected before VACUUM INTO: concurrent
      // legitimate writes could otherwise cause a false backup failure.
      final snapshotRowCounts = await _readTableCounts(inspector);
      if (snapshotRowCounts.length != _expectedTables.length) {
        throw StateError('Could not verify all expected backup table counts.');
      }

      final integrityRows = await inspector
          .customSelect('PRAGMA integrity_check')
          .get();
      if (integrityRows.length != 1 ||
          integrityRows.single.read<String>('integrity_check') != 'ok') {
        throw StateError('SQLite integrity_check failed for the backup.');
      }

      final foreignKeyRows = await inspector
          .customSelect('PRAGMA foreign_key_check')
          .get();
      if (foreignKeyRows.isNotEmpty) {
        throw StateError('SQLite foreign_key_check failed for the backup.');
      }
    } finally {
      await inspector.close();
    }
  }

  Future<_BackupPaths> _allocateBackupPaths(
    Directory folder,
    DateTime timestamp, {
    File? destinationFile,
  }) async {
    if (destinationFile != null) {
      final folderPath = p.normalize(p.absolute(folder.path));
      final destinationPath = p.normalize(p.absolute(destinationFile.path));
      final destinationDirectoryPath = p.dirname(destinationPath);
      final sameDirectory = Platform.isWindows
          ? folderPath.toLowerCase() == destinationDirectoryPath.toLowerCase()
          : folderPath == destinationDirectoryPath;
      if (!sameDirectory ||
          p.extension(destinationPath).toLowerCase() != '.sqlite') {
        throw ArgumentError.value(
          destinationFile.path,
          'destinationFile',
          'Must be a .sqlite file directly inside destinationDirectory.',
        );
      }

      final finalFile = File(destinationPath);
      final finalManifest = manifestFileFor(finalFile);
      final temporaryFile = File('${finalFile.path}.partial');
      final temporaryManifest = File('${finalManifest.path}.partial');
      if (await finalFile.exists() ||
          await finalManifest.exists() ||
          await temporaryManifest.exists()) {
        throw FileSystemException(
          'The requested SQLite backup destination is already in use.',
          finalFile.path,
        );
      }
      await temporaryFile.create(exclusive: true);
      return _BackupPaths(
        temporaryFile: temporaryFile,
        finalFile: finalFile,
        temporaryManifest: temporaryManifest,
        finalManifest: finalManifest,
      );
    }

    String two(int value) => value.toString().padLeft(2, '0');
    final stem =
        'arqamy-full-database-backup-${timestamp.year}${two(timestamp.month)}${two(timestamp.day)}-${two(timestamp.hour)}${two(timestamp.minute)}${two(timestamp.second)}';

    for (var suffix = 0; suffix < 1000; suffix++) {
      final name = suffix == 0 ? stem : '$stem-$suffix';
      final finalFile = File(p.join(folder.path, '$name.sqlite'));
      final finalManifest = File(p.join(folder.path, '$name.json'));
      final temporaryFile = File(p.join(folder.path, '$name.sqlite.partial'));
      final temporaryManifest = File(p.join(folder.path, '$name.json.partial'));
      if (await finalFile.exists() ||
          await finalManifest.exists() ||
          await temporaryManifest.exists()) {
        continue;
      }

      try {
        // VACUUM INTO accepts a new or empty destination. Exclusive creation
        // prevents this service from reusing another operation's temp file.
        await temporaryFile.create(exclusive: true);
        return _BackupPaths(
          temporaryFile: temporaryFile,
          finalFile: finalFile,
          temporaryManifest: temporaryManifest,
          finalManifest: finalManifest,
        );
      } on FileSystemException {
        if (await temporaryFile.exists()) continue;
        rethrow;
      }
    }

    throw FileSystemException(
      'Could not allocate a unique SQLite backup destination.',
      folder.path,
    );
  }

  Future<void> _deleteIfExists(File file) async {
    if (await file.exists()) await file.delete();
  }

  Future<void> _deleteDatabaseArtifacts(File file) async {
    for (final path in [
      file.path,
      '${file.path}-journal',
      '${file.path}-wal',
      '${file.path}-shm',
    ]) {
      final artifact = File(path);
      if (await artifact.exists()) {
        await artifact.delete();
      }
    }
  }
}

/// One database backup discovered in the local backup directory.
class DatabaseBackupCatalogEntry {
  const DatabaseBackupCatalogEntry({
    required this.backupFile,
    required this.manifestFile,
    required this.createdAt,
    required this.databaseSchemaVersion,
    required this.fileSizeBytes,
    required this.verification,
  });

  /// Null only when the catalog entry is an orphaned manifest.
  final File? backupFile;
  final File manifestFile;
  final DateTime? createdAt;
  final int? databaseSchemaVersion;
  final int? fileSizeBytes;
  final BackupVerificationResult verification;

  bool get isVerified => verification.isValid;
  bool get isOrphanedManifest => backupFile == null;
}

class _CatalogManifestMetadata {
  const _CatalogManifestMetadata({
    this.createdAt,
    this.schemaVersion,
    this.fileSizeBytes,
  });

  final DateTime? createdAt;
  final int? schemaVersion;
  final int? fileSizeBytes;
}

/// Result of validating a database backup for a future restore operation.
class DatabaseRestoreCandidateValidationResult {
  const DatabaseRestoreCandidateValidationResult._({
    required this.isValid,
    this.failureReason,
    this.schemaVersion,
    this.fileSizeBytes,
    this.checksum,
  });

  const DatabaseRestoreCandidateValidationResult.success({
    required int schemaVersion,
    required int fileSizeBytes,
    required String checksum,
  }) : this._(
         isValid: true,
         schemaVersion: schemaVersion,
         fileSizeBytes: fileSizeBytes,
         checksum: checksum,
       );

  const DatabaseRestoreCandidateValidationResult.failure(String reason)
    : this._(isValid: false, failureReason: reason);

  final bool isValid;
  final String? failureReason;
  final int? schemaVersion;
  final int? fileSizeBytes;
  final String? checksum;
}

/// Result of checking a backup against its manifest.
class BackupVerificationResult {
  const BackupVerificationResult._({
    required this.isValid,
    this.failureReason,
    this.fileSizeBytes,
    this.checksum,
  });

  const BackupVerificationResult.success({
    required int fileSizeBytes,
    required String checksum,
  }) : this._(isValid: true, fileSizeBytes: fileSizeBytes, checksum: checksum);

  const BackupVerificationResult.failure(String reason)
    : this._(isValid: false, failureReason: reason);

  final bool isValid;
  final String? failureReason;
  final int? fileSizeBytes;
  final String? checksum;
}

class _BackupPaths {
  const _BackupPaths({
    required this.temporaryFile,
    required this.finalFile,
    required this.temporaryManifest,
    required this.finalManifest,
  });

  final File temporaryFile;
  final File finalFile;
  final File temporaryManifest;
  final File finalManifest;
}

class _BackupValidationDatabase extends GeneratedDatabase {
  _BackupValidationDatabase(super.executor, this._schemaVersion);

  final int _schemaVersion;

  @override
  int get schemaVersion => _schemaVersion;

  @override
  Iterable<TableInfo> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(onCreate: (_) async {});
}
