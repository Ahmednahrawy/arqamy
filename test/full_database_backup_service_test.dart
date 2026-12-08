import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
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

  test(
    'creates a complete, independently openable and valid snapshot',
    () async {
      final backup = await service.createBackup(
        destinationDirectory: backupDirectory,
        now: DateTime(2026, 12, 8, 3, 15, 20),
      );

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
    'creates unique files for consecutive backups with the same timestamp',
    () async {
      final timestamp = DateTime(2026, 12, 8, 3, 15, 20);
      final first = await service.createBackup(
        destinationDirectory: backupDirectory,
        now: timestamp,
      );
      final second = await service.createBackup(
        destinationDirectory: backupDirectory,
        now: timestamp,
      );

      expect(first.path, isNot(second.path));
      expect(await first.exists(), isTrue);
      expect(await second.exists(), isTrue);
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

  test('removes the temporary backup when VACUUM INTO fails', () async {
    await expectLater(
      database.transaction(() async {
        await service.createBackup(destinationDirectory: backupDirectory);
      }),
      throwsA(anything),
    );

    expect(await backupDirectory.exists(), isTrue);
    expect(await backupDirectory.list().toList(), isEmpty);
  });

  test('recognizes the minimum SQLite version for VACUUM INTO', () {
    expect(FullDatabaseBackupService.isVacuumIntoSupported('3.26.9'), isFalse);
    expect(FullDatabaseBackupService.isVacuumIntoSupported('3.27.0'), isTrue);
    expect(FullDatabaseBackupService.isVacuumIntoSupported('3.45.1'), isTrue);
    expect(FullDatabaseBackupService.isVacuumIntoSupported('unknown'), isFalse);
  });
}
