import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temporaryDirectory;
  late Directory backupDirectory;
  late String databasePath;
  late AppDatabase database;
  late FullDatabaseBackupService service;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'arqamy_full_database_backup_test_',
    );
    backupDirectory = Directory(
      '${temporaryDirectory.path}${Platform.pathSeparator}backups',
    );
    databasePath =
        '${temporaryDirectory.path}${Platform.pathSeparator}ledger.sqlite';
    database = await AppDatabase.open(path: databasePath);
    await database.ensureInitialCurrency();
    await database.customStatement(
      'INSERT INTO parties (party_id, display_name, created_at, updated_at) '
      'VALUES (?, ?, ?, ?)',
      ['backup-party', 'Backup Party', 100, 200],
    );
    service = FullDatabaseBackupService(
      database: database,
      sourceDatabasePath: databasePath,
    );
  });

  tearDown(() async {
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  Future<File> createBackup() => service.createBackup(
    destinationDirectory: backupDirectory,
    now: DateTime(2026, 12, 8, 3, 15, 20),
  );

  Future<Map<String, dynamic>> readManifest(File backup) async =>
      jsonDecode(
            await FullDatabaseBackupService.manifestFileFor(
              backup,
            ).readAsString(),
          )
          as Map<String, dynamic>;

  Future<void> writeManifest(File backup, Map<String, dynamic> manifest) async {
    await FullDatabaseBackupService.manifestFileFor(
      backup,
    ).writeAsString(jsonEncode(manifest));
  }

  Future<void> refreshManifestAfterDatabaseMutation(File backup) async {
    final manifest = await readManifest(backup);
    manifest['file_size_bytes'] = await backup.length();
    manifest['checksum'] = (await sha256.bind(backup.openRead()).first)
        .toString();
    await writeManifest(backup, manifest);
  }

  test(
    'creates a complete, independently openable and valid snapshot',
    () async {
      final backup = await createBackup();

      expect(await backup.exists(), isTrue);
      expect(backup.path, endsWith('.sqlite'));
      expect(backup.path, isNot(endsWith('.partial')));

      final restored = await AppDatabase.open(path: backup.path);
      try {
        expect(await restored.storedSchemaVersion, database.schemaVersion);
        final party = await restored
            .customSelect(
              "SELECT display_name FROM parties WHERE party_id = 'backup-party'",
            )
            .getSingle();
        expect(party.read<String>('display_name'), 'Backup Party');
        expect(
          await restored
              .customSelect('PRAGMA integrity_check')
              .getSingle()
              .then((row) => row.read<String>('integrity_check')),
          'ok',
        );
        expect(
          await restored.customSelect('PRAGMA foreign_key_check').get(),
          isEmpty,
        );
      } finally {
        await restored.close();
      }

      final sourceParty = await database
          .customSelect(
            "SELECT display_name FROM parties WHERE party_id = 'backup-party'",
          )
          .getSingle();
      expect(sourceParty.read<String>('display_name'), 'Backup Party');
      expect(await database.storedSchemaVersion, 9);
    },
  );

  test(
    'writes a versioned manifest with the correct SHA-256 checksum',
    () async {
      final backup = await createBackup();
      final manifestFile = FullDatabaseBackupService.manifestFileFor(backup);
      final manifest = await readManifest(backup);
      final expectedChecksum = (await sha256.bind(backup.openRead()).first)
          .toString();

      expect(await manifestFile.exists(), isTrue);
      expect(manifest['manifest_version'], 1);
      expect(manifest['backup_id'], isA<String>());
      expect((manifest['backup_id'] as String).isNotEmpty, isTrue);
      expect(manifest['backup_type'], 'full_database');
      expect(manifest['database_schema_version'], database.schemaVersion);
      expect(manifest['file_name'], backup.uri.pathSegments.last);
      expect(manifest['file_size_bytes'], await backup.length());
      expect(manifest['checksum_algorithm'], 'SHA-256');
      expect(manifest['checksum'], expectedChecksum);
    },
  );

  test('verifies an unchanged backup and manifest', () async {
    final backup = await createBackup();

    final result = await service.verifyBackup(backup);

    expect(result.isValid, isTrue);
    expect(result.failureReason, isNull);
    expect(result.fileSizeBytes, await backup.length());
    expect(
      result.checksum,
      (await sha256.bind(backup.openRead()).first).toString(),
    );
  });

  test(
    'creates unique backup and manifest files for the same timestamp',
    () async {
      final first = await createBackup();
      final second = await createBackup();

      expect(first.path, isNot(second.path));
      expect(await first.exists(), isTrue);
      expect(await second.exists(), isTrue);
      expect(
        FullDatabaseBackupService.manifestFileFor(first).path,
        isNot(FullDatabaseBackupService.manifestFileFor(second).path),
      );
    },
  );

  test('rejects a destination path that is a file', () async {
    final destinationFile = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}not-a-folder',
    );
    await destinationFile.writeAsString('occupied');

    await expectLater(
      service.createBackup(
        destinationDirectory: Directory(destinationFile.path),
      ),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('removes temporary backup artifacts when VACUUM INTO fails', () async {
    await expectLater(
      database.transaction(() async {
        await service.createBackup(destinationDirectory: backupDirectory);
      }),
      throwsA(anything),
    );

    expect(await backupDirectory.exists(), isTrue);
    expect(await backupDirectory.list().toList(), isEmpty);
  });

  test('detects a missing backup file', () async {
    final backup = await createBackup();
    await backup.delete();

    final result = await service.verifyBackup(backup);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('does not exist'));
  });

  test('detects a missing manifest', () async {
    final backup = await createBackup();
    await FullDatabaseBackupService.manifestFileFor(backup).delete();

    final result = await service.verifyBackup(backup);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('manifest'));
  });

  test('rejects malformed manifest JSON', () async {
    final backup = await createBackup();
    await FullDatabaseBackupService.manifestFileFor(
      backup,
    ).writeAsString('{invalid');

    final result = await service.verifyBackup(backup);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('invalid JSON'));
  });

  test('rejects unsupported manifest versions', () async {
    final backup = await createBackup();
    final manifest = await readManifest(backup);
    manifest['manifest_version'] = 99;
    await writeManifest(backup, manifest);

    final result = await service.verifyBackup(backup);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('Unsupported'));
  });

  test('detects a filename mismatch', () async {
    final backup = await createBackup();
    final manifest = await readManifest(backup);
    manifest['file_name'] = 'another.sqlite';
    await writeManifest(backup, manifest);

    final result = await service.verifyBackup(backup);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('filename'));
  });

  test('detects a file-size mismatch', () async {
    final backup = await createBackup();
    final manifest = await readManifest(backup);
    manifest['file_size_bytes'] = (manifest['file_size_bytes'] as int) + 1;
    await writeManifest(backup, manifest);

    final result = await service.verifyBackup(backup);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('file size'));
  });

  test(
    'rejects unsupported checksum algorithms and malformed checksums',
    () async {
      final backup = await createBackup();
      final manifest = await readManifest(backup);
      manifest['checksum_algorithm'] = 'MD5';
      await writeManifest(backup, manifest);

      final algorithmResult = await service.verifyBackup(backup);
      expect(algorithmResult.isValid, isFalse);
      expect(algorithmResult.failureReason, contains('algorithm'));

      manifest['checksum_algorithm'] = 'SHA-256';
      manifest['checksum'] = 'not-a-sha256';
      await writeManifest(backup, manifest);

      final formatResult = await service.verifyBackup(backup);
      expect(formatResult.isValid, isFalse);
      expect(formatResult.failureReason, contains('checksum is invalid'));
    },
  );

  test('detects a modified backup file and checksum mismatch', () async {
    final backup = await createBackup();
    await backup.writeAsBytes([1, 2, 3], mode: FileMode.append);

    final result = await service.verifyBackup(backup);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('file size'));
  });

  test('detects checksum mismatch when file size is unchanged', () async {
    final backup = await createBackup();
    final originalBytes = await backup.readAsBytes();
    originalBytes[0] = originalBytes[0] ^ 0xff;
    await backup.writeAsBytes(originalBytes, flush: true);

    final manifest = await readManifest(backup);
    manifest['file_size_bytes'] = await backup.length();
    await writeManifest(backup, manifest);

    final result = await service.verifyBackup(backup);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('checksum'));
  });

  test('lists completed backups with verified manifest metadata', () async {
    final backup = await createBackup();

    final entries = await service.listBackups(sourceDirectory: backupDirectory);

    expect(entries, hasLength(1));
    expect(entries.single.backupFile!.path, backup.path);
    expect(entries.single.createdAt, DateTime(2026, 12, 8, 3, 15, 20));
    expect(entries.single.databaseSchemaVersion, database.schemaVersion);
    expect(entries.single.fileSizeBytes, await backup.length());
    expect(entries.single.isVerified, isTrue);
  });

  test(
    'lists orphaned manifests and ignores partial and unrelated files',
    () async {
      await createBackup();
      await File(
        '${backupDirectory.path}${Platform.pathSeparator}unfinished.sqlite.partial',
      ).writeAsString('partial');
      final orphanManifest = File(
        '${backupDirectory.path}${Platform.pathSeparator}orphan.json',
      );
      await orphanManifest.writeAsString(
        jsonEncode({
          'created_at': '2026-12-09T03:15:20.000',
          'database_schema_version': 9,
          'file_size_bytes': 123,
        }),
      );
      await File(
        '${backupDirectory.path}${Platform.pathSeparator}notes.txt',
      ).writeAsString('not a backup');
      await File(
        '${backupDirectory.path}${Platform.pathSeparator}notes.json',
      ).writeAsString('{}');
      final malformedOrphan = File(
        '${backupDirectory.path}${Platform.pathSeparator}broken.json',
      );
      await malformedOrphan.writeAsString('{invalid');

      final entries = await service.listBackups(
        sourceDirectory: backupDirectory,
      );

      expect(entries, hasLength(4));
      final pairedEntry = entries.singleWhere(
        (entry) => entry.backupFile != null,
      );
      final orphanEntry = entries.singleWhere(
        (entry) => entry.manifestFile.path == orphanManifest.path,
      );
      final emptyOrphanEntry = entries.singleWhere(
        (entry) => entry.manifestFile.path.endsWith('notes.json'),
      );
      final malformedOrphanEntry = entries.singleWhere(
        (entry) => entry.manifestFile.path == malformedOrphan.path,
      );
      expect(pairedEntry.isVerified, isTrue);
      expect(orphanEntry.isOrphanedManifest, isTrue);
      expect(orphanEntry.manifestFile.path, orphanManifest.path);
      expect(orphanEntry.createdAt, DateTime(2026, 12, 9, 3, 15, 20));
      expect(orphanEntry.databaseSchemaVersion, 9);
      expect(orphanEntry.fileSizeBytes, 123);
      expect(orphanEntry.isVerified, isFalse);
      expect(
        orphanEntry.verification.failureReason,
        contains('corresponding SQLite backup file is missing'),
      );
      expect(emptyOrphanEntry.isOrphanedManifest, isTrue);
      expect(emptyOrphanEntry.createdAt, isNull);
      expect(emptyOrphanEntry.databaseSchemaVersion, isNull);
      expect(emptyOrphanEntry.fileSizeBytes, isNull);
      expect(
        emptyOrphanEntry.verification.failureReason,
        contains('corresponding SQLite backup file is missing'),
      );
      expect(malformedOrphanEntry.isOrphanedManifest, isTrue);
      expect(malformedOrphanEntry.createdAt, isNull);
      expect(malformedOrphanEntry.databaseSchemaVersion, isNull);
      expect(malformedOrphanEntry.fileSizeBytes, isNull);
      expect(
        malformedOrphanEntry.verification.failureReason,
        contains('corresponding SQLite backup file is missing'),
      );
    },
  );

  test(
    'keeps incomplete backup pairs visible as unverifiable candidates',
    () async {
      final incomplete = File(
        '${backupDirectory.path}${Platform.pathSeparator}incomplete.sqlite',
      );
      await backupDirectory.create(recursive: true);
      await incomplete.writeAsBytes([1, 2, 3]);

      final entries = await service.listBackups(
        sourceDirectory: backupDirectory,
      );

      expect(entries, hasLength(1));
      expect(entries.single.backupFile!.path, incomplete.path);
      expect(entries.single.isVerified, isFalse);
      expect(entries.single.verification.failureReason, contains('manifest'));
    },
  );

  test(
    'returns an empty catalog when the backup directory is absent',
    () async {
      final missingDirectory = Directory(
        '${temporaryDirectory.path}${Platform.pathSeparator}missing-backups',
      );

      final entries = await service.listBackups(
        sourceDirectory: missingDirectory,
      );

      expect(entries, isEmpty);
    },
  );

  test(
    'orders timestamp-less entries deterministically and keeps malformed orphan manifests',
    () async {
      await backupDirectory.create(recursive: true);
      final firstBackup = File(
        '${backupDirectory.path}${Platform.pathSeparator}a.sqlite',
      );
      final secondBackup = File(
        '${backupDirectory.path}${Platform.pathSeparator}z.sqlite',
      );
      final malformedOrphan = File(
        '${backupDirectory.path}${Platform.pathSeparator}'
        'arqamy-full-database-backup-20261209-031520.json',
      );
      await firstBackup.writeAsBytes([1]);
      await secondBackup.writeAsBytes([2]);
      await malformedOrphan.writeAsString('{invalid');

      final entries = await service.listBackups(
        sourceDirectory: backupDirectory,
      );

      expect(entries, hasLength(3));
      expect(entries.map((entry) => entry.createdAt), everyElement(isNull));
      expect(entries.first.backupFile!.path, secondBackup.path);
      expect(entries[1].backupFile, isNull);
      expect(entries[1].manifestFile.path, malformedOrphan.path);
      expect(entries[1].isVerified, isFalse);
      expect(
        entries[1].verification.failureReason,
        contains('corresponding SQLite backup file is missing'),
      );
      expect(entries.last.backupFile!.path, firstBackup.path);
    },
  );

  test('orders backup catalog newest first', () async {
    final older = await service.createBackup(
      destinationDirectory: backupDirectory,
      now: DateTime(2026, 12, 7, 3, 15, 20),
    );
    final newer = await service.createBackup(
      destinationDirectory: backupDirectory,
      now: DateTime(2026, 12, 8, 3, 15, 20),
    );

    final entries = await service.listBackups(sourceDirectory: backupDirectory);

    expect(entries, hasLength(2));
    expect(entries.first.backupFile!.path, newer.path);
    expect(entries.last.backupFile!.path, older.path);
  });

  test('accepts a verified schema-compatible restore candidate', () async {
    final backup = await createBackup();

    final result = await service.validateRestoreCandidate(backup);

    expect(result.isValid, isTrue);
    expect(result.failureReason, isNull);
    expect(result.schemaVersion, 9);
    expect(result.fileSizeBytes, await backup.length());
    expect(result.checksum, isNotNull);
  });

  test(
    'rejects a restore candidate with an unsupported manifest schema',
    () async {
      final backup = await createBackup();
      final manifest = await readManifest(backup);
      manifest['database_schema_version'] = 8;
      await writeManifest(backup, manifest);

      final result = await service.validateRestoreCandidate(backup);

      expect(result.isValid, isFalse);
      expect(
        result.failureReason,
        contains('Unsupported backup schema version 8'),
      );
    },
  );

  test(
    'rejects a SQLite file whose internal schema version is incompatible',
    () async {
      final backup = await createBackup();
      final candidateDatabase = await AppDatabase.open(path: backup.path);
      await candidateDatabase.customStatement('PRAGMA user_version = 8');
      await candidateDatabase.close();
      await refreshManifestAfterDatabaseMutation(backup);

      final result = await service.validateRestoreCandidate(backup);

      expect(result.isValid, isFalse);
      expect(result.failureReason, contains('SQLite schema version 8'));
    },
  );

  test('rejects a candidate missing a required application table', () async {
    final backup = await createBackup();
    final candidateDatabase = await AppDatabase.open(path: backup.path);
    await candidateDatabase.customStatement('DROP TABLE party_roles');
    await candidateDatabase.close();
    await refreshManifestAfterDatabaseMutation(backup);

    final result = await service.validateRestoreCandidate(backup);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('party_roles'));
  });

  test('rejects a SQLite file that cannot be opened', () async {
    final backup = await createBackup();
    await backup.writeAsString('this is not a SQLite database');
    await refreshManifestAfterDatabaseMutation(backup);

    final result = await service.validateRestoreCandidate(backup);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('Could not open or validate'));
  });

  test('rejects a candidate that fails SQLite integrity_check', () async {
    final backup = await createBackup();
    final candidateDatabase = await AppDatabase.open(path: backup.path);
    await candidateDatabase.customStatement(
      'PRAGMA ignore_check_constraints = ON',
    );
    await candidateDatabase.customStatement(
      "INSERT INTO currencies (currency_code, minor_unit_scale, display_name) "
      "VALUES ('BAD', 7, 'Invalid Currency')",
    );
    await candidateDatabase.close();
    await refreshManifestAfterDatabaseMutation(backup);

    final result = await service.validateRestoreCandidate(backup);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('integrity_check'));
  });

  test('rejects a candidate with foreign key violations', () async {
    final backup = await createBackup();
    final candidateDatabase = await AppDatabase.open(path: backup.path);
    await candidateDatabase.customStatement('PRAGMA foreign_keys = OFF');
    await candidateDatabase.customStatement(
      "INSERT INTO party_roles (party_id, role) VALUES ('missing-party', 'customer')",
    );
    await candidateDatabase.close();
    await refreshManifestAfterDatabaseMutation(backup);

    final result = await service.validateRestoreCandidate(backup);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('foreign_key_check'));
  });

  test('rejects non-SQLite file extensions as restore candidates', () async {
    final backup = await createBackup();
    final renamed = File('${backup.path}.txt');
    await backup.rename(renamed.path);

    final result = await service.validateRestoreCandidate(renamed);

    expect(result.isValid, isFalse);
    expect(result.failureReason, contains('.sqlite'));
  });

  test('recognizes the minimum SQLite version for VACUUM INTO', () {
    expect(FullDatabaseBackupService.isVacuumIntoSupported('3.26.9'), isFalse);
    expect(FullDatabaseBackupService.isVacuumIntoSupported('3.27.0'), isTrue);
    expect(FullDatabaseBackupService.isVacuumIntoSupported('3.45.1'), isTrue);
    expect(FullDatabaseBackupService.isVacuumIntoSupported('unknown'), isFalse);
  });
}
