import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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

  /// Creates a validated full database backup and returns its published file.
  ///
  /// The temporary file and final file are created in the same directory so
  /// the final rename stays on the same filesystem.
  Future<File> createBackup({
    Directory? destinationDirectory,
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
    final paths = await _allocateBackupPaths(folder, timestamp);
    final temporaryFile = paths.temporaryFile;
    final finalFile = paths.finalFile;

    try {
      await _database.customStatement(
        'VACUUM INTO ?',
        [temporaryFile.path],
      );

      await _validateSnapshot(
        temporaryFile,
        expectedSchemaVersion: _database.schemaVersion,
      );

      // Both files are in the same directory. The final name is selected only
      // after checking that it does not exist.
      return await temporaryFile.rename(finalFile.path);
    } catch (_) {
      await _deleteDatabaseArtifacts(temporaryFile);
      rethrow;
    }
  }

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

      final tableRows = await inspector.customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%'",
      ).get();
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
    DateTime timestamp,
  ) async {
    String two(int value) => value.toString().padLeft(2, '0');
    final stem = 'arqamy-full-database-backup-' +
        timestamp.year.toString() +
        two(timestamp.month) +
        two(timestamp.day) +
        '-' +
        two(timestamp.hour) +
        two(timestamp.minute) +
        two(timestamp.second);

    for (var suffix = 0; suffix < 1000; suffix++) {
      final name = suffix == 0 ? stem : '$stem-$suffix';
      final finalFile = File(p.join(folder.path, '$name.sqlite'));
      if (await finalFile.exists()) continue;

      final temporaryFile = File(p.join(folder.path, '$name.sqlite.partial'));
      try {
        // VACUUM INTO accepts a new or empty destination. Exclusive creation
        // prevents this service from reusing another operation's temp file.
        await temporaryFile.create(exclusive: true);
        return _BackupPaths(
          temporaryFile: temporaryFile,
          finalFile: finalFile,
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

  Future<void> _deleteDatabaseArtifacts(File file) async {
    for (final path in [
      file.path,
      file.path + '-journal',
      file.path + '-wal',
      file.path + '-shm',
    ]) {
      final artifact = File(path);
      if (await artifact.exists()) {
        await artifact.delete();
      }
    }
  }
}

class _BackupPaths {
  const _BackupPaths({
    required this.temporaryFile,
    required this.finalFile,
  });

  final File temporaryFile;
  final File finalFile;
}

class _BackupValidationDatabase extends GeneratedDatabase {
  _BackupValidationDatabase(super.executor, this._schemaVersion);

  final int _schemaVersion;

  @override
  int get schemaVersion => _schemaVersion;

  @override
  Iterable<TableInfo> get allTables => const [];

  @override
  MigrationStrategy get migration =>
      MigrationStrategy(onCreate: (_) async {});
}
