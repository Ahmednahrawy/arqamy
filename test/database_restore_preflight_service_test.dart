import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/services/database_restore_preflight_service.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temporaryDirectory;
  late Directory candidateDirectory;
  late String activeDatabasePath;
  late AppDatabase database;
  late FullDatabaseBackupService backupService;
  late File candidate;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'arqamy_restore_preflight_test_',
    );
    candidateDirectory = Directory(
      '${temporaryDirectory.path}${Platform.pathSeparator}candidates',
    );
    activeDatabasePath =
        '${temporaryDirectory.path}${Platform.pathSeparator}active.sqlite';
    database = await AppDatabase.open(path: activeDatabasePath);
    await database.ensureInitialCurrency();
    backupService = FullDatabaseBackupService(
      database: database,
      sourceDatabasePath: activeDatabasePath,
    );
    candidate = await backupService.createBackup(
      destinationDirectory: candidateDirectory,
      now: DateTime(2026, 12, 15, 10, 30),
    );
  });

  tearDown(() async {
    await database.close();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  DatabaseRestorePreflightService createPreflight({
    String? activePath,
    DatabaseRestoreFileOperations fileOperations =
        const IoDatabaseRestoreFileOperations(),
  }) {
    return DatabaseRestorePreflightService(
      backupService: backupService,
      activeDatabasePath: activePath ?? activeDatabasePath,
      fileOperations: fileOperations,
    );
  }

  test(
    'accepts a verified candidate distinct from the active database',
    () async {
      final originalCandidateBytes = await candidate.readAsBytes();

      final result = await createPreflight().inspect(candidate);

      expect(result.isEligible, isTrue);
      expect(result.failure, isNull);
      expect(result.failureReason, isNull);
      expect(result.candidateFile?.path, candidate.resolveSymbolicLinksSync());
      expect(
        result.canonicalActiveDatabasePath,
        File(activeDatabasePath).resolveSymbolicLinksSync(),
      );
      expect(result.validation?.isValid, isTrue);
      expect(result.validation?.schemaVersion, database.schemaVersion);
      expect(await candidate.readAsBytes(), originalCandidateBytes);
      expect(await File(activeDatabasePath).exists(), isTrue);
    },
  );

  test('rejects a missing candidate before database validation', () async {
    final missing = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}missing.sqlite',
    );

    final result = await createPreflight().inspect(missing);

    expect(result.isEligible, isFalse);
    expect(result.failure, DatabaseRestorePreflightFailure.candidateMissing);
    expect(result.failureReason, contains('does not exist'));
  });

  test('rejects a missing active database path', () async {
    final missingActivePath =
        '${temporaryDirectory.path}${Platform.pathSeparator}missing-active.sqlite';

    final result = await createPreflight(
      activePath: missingActivePath,
    ).inspect(candidate);

    expect(result.isEligible, isFalse);
    expect(
      result.failure,
      DatabaseRestorePreflightFailure.activeDatabaseMissing,
    );
  });

  test('rejects the active database as its own candidate', () async {
    final result = await createPreflight().inspect(File(activeDatabasePath));

    expect(result.isEligible, isFalse);
    expect(
      result.failure,
      DatabaseRestorePreflightFailure.candidateIsActiveDatabase,
    );
    expect(result.failureReason, contains('cannot be selected'));
  });

  test('rejects a candidate with no valid backup manifest', () async {
    final invalid = File(
      '${candidateDirectory.path}${Platform.pathSeparator}invalid.sqlite',
    );
    await invalid.writeAsString('not a SQLite backup');

    final result = await createPreflight().inspect(invalid);

    expect(result.isEligible, isFalse);
    expect(result.failure, DatabaseRestorePreflightFailure.candidateInvalid);
    expect(result.failureReason, contains('manifest'));
    expect(await File(activeDatabasePath).exists(), isTrue);
  });

  test('rejects a candidate when path resolution fails', () async {
    const operations = _PathResolutionFailureOperations();

    final result = await createPreflight(
      fileOperations: operations,
    ).inspect(candidate);

    expect(result.isEligible, isFalse);
    expect(
      result.failure,
      DatabaseRestorePreflightFailure.pathResolutionFailed,
    );
  });

  test('file operations copy, rename, measure, and delete files', () async {
    const operations = IoDatabaseRestoreFileOperations();
    final source = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}source.bin',
    );
    final copied = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}copied.bin',
    );
    final renamed = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}renamed.bin',
    );
    await source.writeAsBytes([1, 2, 3, 4]);

    expect(await operations.exists(source.path), isTrue);
    expect(await operations.fileLength(source.path), 4);

    await operations.copyFile(source.path, copied.path);
    expect(await copied.readAsBytes(), [1, 2, 3, 4]);

    await operations.renameFile(copied.path, renamed.path);
    expect(await operations.exists(copied.path), isFalse);
    expect(await operations.exists(renamed.path), isTrue);

    await operations.deleteFile(renamed.path);
    expect(await operations.exists(renamed.path), isFalse);
    expect(await operations.exists(source.path), isTrue);
  });
}

class _PathResolutionFailureOperations
    implements DatabaseRestoreFileOperations {
  const _PathResolutionFailureOperations();

  @override
  Future<void> copyFile(String sourcePath, String destinationPath) async {}

  @override
  Future<void> deleteFile(String path) async {}

  @override
  Future<bool> exists(String path) async => true;

  @override
  Future<int> fileLength(String path) async => 0;

  @override
  Future<bool> filesMatch(String firstPath, String secondPath) async => false;

  @override
  Future<void> renameFile(String sourcePath, String destinationPath) async {}

  @override
  Future<String> resolvePath(String path) async {
    throw FileSystemException('simulated resolution failure', path);
  }
}
