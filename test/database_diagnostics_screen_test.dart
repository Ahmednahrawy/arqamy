import 'dart:async';
import 'dart:io';

import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/core/services/database_restore_file_replacement_service.dart';
import 'package:arqamy/core/services/database_restore_journal_service.dart';
import 'package:arqamy/core/services/database_restore_preflight_service.dart';
import 'package:arqamy/core/services/database_restore_recovery_service.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:arqamy/features/settingscreen/ui/pages/database_diagnostics_screen.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _MemoryFile implements File {
  _MemoryFile(this.path, {this.bytes = 128});

  @override
  final String path;

  final int bytes;

  @override
  Uri get uri => Uri.file(path);

  @override
  Future<int> length() async => bytes;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFullDatabaseBackupService extends FullDatabaseBackupService {
  _FakeFullDatabaseBackupService({
    required super.database,
    required super.sourceDatabasePath,
  });

  List<DatabaseBackupCatalogEntry> entries = const [];
  final Map<String, DatabaseRestoreCandidateValidationResult> eligibility = {};
  Future<List<DatabaseBackupCatalogEntry>> Function(int call)?
  listBackupsOverride;
  Future<File> Function()? createBackupOverride;
  int listCalls = 0;
  int createCalls = 0;

  @override
  Future<List<DatabaseBackupCatalogEntry>> listBackups({
    Directory? sourceDirectory,
  }) async {
    listCalls++;
    final list = listBackupsOverride;
    if (list != null) return list(listCalls);
    return List.of(entries);
  }

  @override
  Future<DatabaseRestoreCandidateValidationResult> validateRestoreCandidate(
    File backupFile,
  ) async =>
      eligibility[backupFile.path] ??
      const DatabaseRestoreCandidateValidationResult.failure(
        'Restore candidate is incompatible.',
      );

  @override
  Future<File> createBackup({
    Directory? destinationDirectory,
    File? destinationFile,
    DateTime? now,
  }) async {
    createCalls++;
    final create = createBackupOverride;
    if (create == null) throw StateError('No backup result was configured.');
    return create();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temporaryDirectory;
  late DatabaseSessionHost host;
  late DatabaseSession session;
  late String databasePath;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'arqamy_database_diagnostics_',
    );
    databasePath =
        '${temporaryDirectory.path}${Platform.pathSeparator}database.sqlite';
    host = await DatabaseSessionHost.open(databasePath: databasePath);
    session = host.session;
  });

  tearDown(() async {
    if (host.state == DatabaseSessionState.failed) {
      session.invoiceProvider.dispose();
      await session.database.close();
    } else {
      if (host.state == DatabaseSessionState.recovering) {
        host.cancelRestoreRecovery();
      }
      await host.close();
    }
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  Future<void> pumpDiagnostics(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<DatabaseSessionHost>.value(
        value: host,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: const DatabaseDiagnosticsScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  _FakeFullDatabaseBackupService fakeService() =>
      _FakeFullDatabaseBackupService(
        database: session.database,
        sourceDatabasePath: databasePath,
      );

  File createRestoreCandidate() => File(
    '${temporaryDirectory.path}${Platform.pathSeparator}'
    'arqamy-full-database-backup-20261216-100000.sqlite',
  );

  DatabaseBackupCatalogEntry catalogEntry({
    required File? backupFile,
    required File manifestFile,
    DateTime? createdAt,
    int? schemaVersion = 9,
    int? fileSizeBytes = 512,
    BackupVerificationResult? verification,
  }) => DatabaseBackupCatalogEntry(
    backupFile: backupFile,
    manifestFile: manifestFile,
    createdAt: createdAt,
    databaseSchemaVersion: schemaVersion,
    fileSizeBytes: fileSizeBytes,
    verification:
        verification ??
        const BackupVerificationResult.success(
          fileSizeBytes: 512,
          checksum:
              'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        ),
  );

  _FakeFullDatabaseBackupService serviceWithEligibleBackup(File backup) {
    final service = fakeService()
      ..entries = [
        catalogEntry(
          backupFile: backup,
          manifestFile: FullDatabaseBackupService.manifestFileFor(backup),
        ),
      ];
    service.eligibility[backup
        .path] = const DatabaseRestoreCandidateValidationResult.success(
      schemaVersion: 9,
      fileSizeBytes: 512,
      checksum:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    return service;
  }

  Future<void> pumpWithService(
    WidgetTester tester,
    _FakeFullDatabaseBackupService service, {
    DatabaseRestoreReplacementServiceBuilder? replacementServiceBuilder,
    DatabaseRestoreRecoveryServiceBuilder? recoveryServiceBuilder,
  }) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<DatabaseSessionHost>.value(
        value: host,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: DatabaseDiagnosticsScreen(
            backupService: service,
            restoreFileReplacementServiceBuilder: replacementServiceBuilder,
            restoreRecoveryServiceBuilder: recoveryServiceBuilder,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('shows ready session diagnostics without throwing', (
    WidgetTester tester,
  ) async {
    await pumpDiagnostics(tester);

    expect(find.text('Ready'), findsOneWidget);
    expect(find.text(databasePath), findsOneWidget);
    expect(find.text('0'), findsNWidgets(2));
    expect(find.text('Yes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders recovering and failed states without reading session', (
    WidgetTester tester,
  ) async {
    await pumpDiagnostics(tester);

    await host.beginRestoreRecovery();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Recovering'), findsOneWidget);
    expect(find.text('No'), findsOneWidget);
    expect(tester.takeException(), isNull);

    host.failRestoreRecovery();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Failed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders the closed state', (WidgetTester tester) async {
    await pumpDiagnostics(tester);

    await host.close();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Closed'), findsOneWidget);
    expect(find.text(databasePath), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows an empty catalog', (WidgetTester tester) async {
    final service = fakeService();
    await pumpWithService(tester, service);

    expect(find.text('No database backups found'), findsOneWidget);
    expect(service.listCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('displays verified backup metadata', (WidgetTester tester) async {
    final backup = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}report.sqlite',
    );
    final manifest = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}report.json',
    );
    final service = fakeService()
      ..entries = [
        catalogEntry(
          backupFile: backup,
          manifestFile: manifest,
          createdAt: DateTime(2026, 12, 8, 3, 15, 20),
          fileSizeBytes: 2048,
        ),
      ];
    service.eligibility[backup
        .path] = const DatabaseRestoreCandidateValidationResult.success(
      schemaVersion: 9,
      fileSizeBytes: 2048,
      checksum:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );

    await pumpWithService(tester, service);

    expect(find.text('report.sqlite'), findsOneWidget);
    expect(find.textContaining('2026-12-08 03:15:20'), findsOneWidget);
    expect(find.textContaining('2.0 KB'), findsOneWidget);
    expect(find.textContaining('Database schema version: 9'), findsOneWidget);
    expect(find.textContaining('Checksum: Verified'), findsOneWidget);
    expect(
      find.textContaining('Restore eligibility: Restore eligible'),
      findsOneWidget,
    );
  });

  testWidgets('shows unverified missing-manifest and orphan entries', (
    WidgetTester tester,
  ) async {
    final missingDatabase = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}missing.sqlite',
    );
    final missingManifest = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}missing.json',
    );
    final orphanManifest = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}orphan.json',
    );
    final service = fakeService()
      ..entries = [
        catalogEntry(
          backupFile: missingDatabase,
          manifestFile: missingManifest,
          verification: const BackupVerificationResult.failure(
            'Backup manifest does not exist.',
          ),
        ),
        catalogEntry(
          backupFile: null,
          manifestFile: orphanManifest,
          createdAt: DateTime(2026, 12, 9),
          verification: const BackupVerificationResult.failure(
            'The corresponding SQLite backup file is missing.',
          ),
        ),
      ];

    await pumpWithService(tester, service);

    expect(find.text('missing.sqlite'), findsOneWidget);
    expect(
      find.textContaining('Backup manifest does not exist'),
      findsOneWidget,
    );
    expect(find.text('orphan.json'), findsOneWidget);
    expect(
      find.textContaining('corresponding SQLite backup file is missing'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Restore eligibility: Not restore eligible'),
      findsNWidgets(2),
    );
    expect(service.eligibility, isEmpty);
  });

  testWidgets('shows verified backup rejected for restore with its reason', (
    WidgetTester tester,
  ) async {
    final backup = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}old_schema.sqlite',
    );
    final service = fakeService()
      ..entries = [
        catalogEntry(
          backupFile: backup,
          manifestFile: File(
            '${temporaryDirectory.path}${Platform.pathSeparator}old_schema.json',
          ),
        ),
      ];
    service.eligibility[backup.path] =
        const DatabaseRestoreCandidateValidationResult.failure(
          'Unsupported backup schema version 8.',
        );

    await pumpWithService(tester, service);

    expect(find.textContaining('Checksum: Verified'), findsOneWidget);
    expect(
      find.textContaining('Restore eligibility: Not restore eligible'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Unsupported backup schema version 8'),
      findsOneWidget,
    );
  });

  testWidgets('orders catalog entries newest first', (
    WidgetTester tester,
  ) async {
    final older = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}older.sqlite',
    );
    final newer = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}newer.sqlite',
    );
    final service = fakeService()
      ..entries = [
        catalogEntry(
          backupFile: older,
          manifestFile: File(
            '${temporaryDirectory.path}${Platform.pathSeparator}older.json',
          ),
          createdAt: DateTime(2026, 12, 7),
        ),
        catalogEntry(
          backupFile: newer,
          manifestFile: File(
            '${temporaryDirectory.path}${Platform.pathSeparator}newer.json',
          ),
          createdAt: DateTime(2026, 12, 8),
        ),
      ];
    for (final backup in [older, newer]) {
      service.eligibility[backup
          .path] = const DatabaseRestoreCandidateValidationResult.success(
        schemaVersion: 9,
        fileSizeBytes: 512,
        checksum:
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      );
    }

    await pumpWithService(tester, service);

    expect(
      tester.getTopLeft(find.text('newer.sqlite')).dy,
      lessThan(tester.getTopLeft(find.text('older.sqlite')).dy),
    );
  });

  testWidgets('successful creation displays details and refreshes catalog', (
    WidgetTester tester,
  ) async {
    final backup = _MemoryFile(
      '${temporaryDirectory.path}${Platform.pathSeparator}created.sqlite',
      bytes: 321,
    );
    final refreshCompleter = Completer<List<DatabaseBackupCatalogEntry>>();
    final service = fakeService();
    service.listBackupsOverride = (call) async {
      if (call == 2) return refreshCompleter.future;
      return List.of(service.entries);
    };
    service.createBackupOverride = () async {
      service.entries = [
        catalogEntry(
          backupFile: backup,
          manifestFile: FullDatabaseBackupService.manifestFileFor(backup),
          fileSizeBytes: 321,
        ),
      ];
      service.eligibility[backup
          .path] = const DatabaseRestoreCandidateValidationResult.success(
        schemaVersion: 9,
        fileSizeBytes: 321,
        checksum:
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      );
      return backup;
    };

    await pumpWithService(tester, service);
    await tester.tap(
      find.byKey(const ValueKey('database-diagnostics-create-backup')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(service.createCalls, 1);
    expect(service.listCalls, 2);
    expect(host.coordinator.activeOperations, 0);
    expect(find.text('Creating database backup...'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('database-diagnostics-create-backup')),
          )
          .onPressed,
      isNull,
    );
    refreshCompleter.complete(List.of(service.entries));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.text('Database backup created'), findsOneWidget);
    expect(find.text('Creating database backup...'), findsNothing);
    expect(find.text('created.sqlite'), findsOneWidget);
    expect(find.textContaining('Filename: created.sqlite'), findsOneWidget);
    expect(find.textContaining(backup.path), findsOneWidget);
    expect(
      find.textContaining(
        FullDatabaseBackupService.manifestFileFor(backup).path,
      ),
      findsOneWidget,
    );
    expect(find.textContaining('321 bytes'), findsNWidgets(2));
    expect(find.textContaining('Creation duration:'), findsOneWidget);
  });

  testWidgets('creation failure reports error and clears busy operation', (
    WidgetTester tester,
  ) async {
    final service = fakeService()
      ..createBackupOverride = () async {
        throw StateError('test backup failure');
      };

    await pumpWithService(tester, service);
    await tester.tap(
      find.byKey(const ValueKey('database-diagnostics-create-backup')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Database backup failed:'), findsOneWidget);
    expect(find.textContaining('test backup failure'), findsOneWidget);
    expect(host.coordinator.activeOperations, 0);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('database-diagnostics-create-backup')),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('repeated taps do not start concurrent creation operations', (
    WidgetTester tester,
  ) async {
    final completer = Completer<File>();
    final service = fakeService()
      ..createBackupOverride = () => completer.future;

    await pumpWithService(tester, service);
    final button = find.byKey(
      const ValueKey('database-diagnostics-create-backup'),
    );
    await tester.tap(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();

    expect(service.createCalls, 1);
    expect(host.coordinator.activeOperations, 1);

    completer.complete(
      _MemoryFile(
        '${temporaryDirectory.path}${Platform.pathSeparator}once.sqlite',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(host.coordinator.activeOperations, 0);
  });

  testWidgets('create button is disabled while coordinator is recovering', (
    WidgetTester tester,
  ) async {
    await pumpDiagnostics(tester);
    await host.beginRestoreRecovery();
    await tester.pump();

    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('database-diagnostics-create-backup')),
          )
          .onPressed,
      isNull,
    );

    host.cancelRestoreRecovery();
    await tester.pump();
  });

  testWidgets('recovery does not clear busy state before backup completes', (
    WidgetTester tester,
  ) async {
    final completer = Completer<File>();
    final service = fakeService()
      ..createBackupOverride = () => completer.future;
    await pumpWithService(tester, service);
    await tester.tap(
      find.byKey(const ValueKey('database-diagnostics-create-backup')),
    );
    await tester.pump();

    final recovery = host.beginRestoreRecovery();
    await tester.pump();

    expect(find.text('Creating database backup...'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('database-diagnostics-create-backup')),
          )
          .onPressed,
      isNull,
    );
    expect(host.coordinator.activeOperations, 1);

    completer.complete(
      _MemoryFile(
        '${temporaryDirectory.path}${Platform.pathSeparator}during_recovery.sqlite',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await recovery;
    await tester.pump();

    expect(host.coordinator.activeOperations, 0);
    expect(find.text('Creating database backup...'), findsNothing);
    host.cancelRestoreRecovery();
    await tester.pump();
  });

  testWidgets('navigation away during creation avoids post-disposal updates', (
    WidgetTester tester,
  ) async {
    final completer = Completer<File>();
    final service = fakeService()
      ..createBackupOverride = () => completer.future;
    await pumpWithService(tester, service);
    await tester.tap(
      find.byKey(const ValueKey('database-diagnostics-create-backup')),
    );
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());

    completer.complete(
      _MemoryFile(
        '${temporaryDirectory.path}${Platform.pathSeparator}after_dispose.sqlite',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(host.coordinator.activeOperations, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows Restore only for checksum and schema eligible backups', (
    WidgetTester tester,
  ) async {
    final backup = createRestoreCandidate();
    final service = serviceWithEligibleBackup(backup);
    final invalid = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}invalid.sqlite',
    );
    service.entries = [
      ...service.entries,
      catalogEntry(
        backupFile: invalid,
        manifestFile: FullDatabaseBackupService.manifestFileFor(invalid),
        verification: const BackupVerificationResult.failure(
          'Invalid checksum.',
        ),
      ),
    ];
    final incompatible = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}incompatible.sqlite',
    );
    service.entries.add(
      catalogEntry(
        backupFile: incompatible,
        manifestFile: FullDatabaseBackupService.manifestFileFor(incompatible),
      ),
    );
    service.eligibility[incompatible.path] =
        const DatabaseRestoreCandidateValidationResult.failure(
          'Unsupported database schema.',
        );
    await pumpWithService(tester, service);

    expect(
      find.byKey(ValueKey('database-diagnostics-restore-${backup.path}')),
      findsOneWidget,
    );
    expect(find.text('invalid.sqlite'), findsOneWidget);
    expect(find.text('incompatible.sqlite'), findsOneWidget);

    expect(
      find.byKey(ValueKey('database-diagnostics-restore-${invalid.path}')),
      findsNothing,
    );
    expect(
      find.byKey(ValueKey('database-diagnostics-restore-${incompatible.path}')),
      findsNothing,
    );
  });

  testWidgets(
    'confirmation identifies backup and cancellation leaves host unchanged',
    (WidgetTester tester) async {
      final backup = createRestoreCandidate();
      final service = serviceWithEligibleBackup(backup);
      final replacement = _FakeRestoreReplacementService(host);
      final recovery = _FakeRestoreRecoveryService(host);
      final generation = host.generation;
      await pumpWithService(
        tester,
        service,
        replacementServiceBuilder: (_) => replacement,
        recoveryServiceBuilder: (_, _) => recovery,
      );

      await tester.tap(
        find.byKey(ValueKey('database-diagnostics-restore-${backup.path}')),
      );
      await tester.pump();

      expect(find.text('Restore database backup?'), findsOneWidget);
      expect(
        find.textContaining(backup.uri.pathSegments.last),
        findsNWidgets(2),
      );
      expect(
        find.textContaining('active database will be replaced'),
        findsOneWidget,
      );
      expect(find.textContaining('safety backup is created'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('database-diagnostics-restore-cancel')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(host.state, DatabaseSessionState.ready);
      expect(host.generation, generation);
      expect(replacement.calls, 0);
      expect(recovery.calls, 0);
    },
  );

  testWidgets('Restore is disabled while host is not accepting operations', (
    WidgetTester tester,
  ) async {
    final backup = createRestoreCandidate();
    final service = serviceWithEligibleBackup(backup);
    await pumpWithService(tester, service);

    await host.beginRestoreRecovery();
    await tester.pump();

    expect(
      tester
          .widget<FilledButton>(
            find.byKey(ValueKey('database-diagnostics-restore-${backup.path}')),
          )
          .onPressed,
      isNull,
    );
    host.cancelRestoreRecovery();
    await tester.pump();
  });

  testWidgets('restore progress blocks duplicate and conflicting actions', (
    WidgetTester tester,
  ) async {
    final backup = createRestoreCandidate();
    final service = serviceWithEligibleBackup(backup);
    final replacement = _FakeRestoreReplacementService(
      host,
      preparationCompleter: Completer<DatabaseRestorePreparationResult>(),
    );
    final recovery = _FakeRestoreRecoveryService(
      host,
      resultCompleter: Completer<DatabaseRestoreResult>(),
    );
    await pumpWithService(
      tester,
      service,
      replacementServiceBuilder: (_) => replacement,
      recoveryServiceBuilder: (_, _) => recovery,
    );

    await tester.tap(
      find.byKey(ValueKey('database-diagnostics-restore-${backup.path}')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('database-diagnostics-restore-confirm')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.textContaining('Restoring ${backup.uri.pathSegments.last}'),
      findsOneWidget,
    );
    expect(replacement.calls, 1);
    expect(recovery.calls, 0);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('database-diagnostics-create-backup')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(ValueKey('database-diagnostics-restore-${backup.path}')),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(
      find.byKey(ValueKey('database-diagnostics-restore-${backup.path}')),
    );
    await tester.pump();
    expect(replacement.calls, 1);

    replacement.preparationCompleter!.complete(_preparationFor(host, backup));
    recovery.resultCompleter!.complete(
      DatabaseRestoreResult(
        outcome: DatabaseRestoreOutcome.restored,
        candidatePath: backup.path,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(host.state, DatabaseSessionState.ready);
    expect(recovery.calls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'unexpected preparation exception fails a recovering host closed',
    (WidgetTester tester) async {
      final backup = createRestoreCandidate();
      final service = serviceWithEligibleBackup(backup);
      final replacement = _FakeRestoreReplacementService(
        host,
        preparationError: StateError('unexpected preparation exception'),
      );
      await pumpWithService(
        tester,
        service,
        replacementServiceBuilder: (_) => replacement,
      );

      await _confirmRestore(tester, backup);

      expect(host.state, DatabaseSessionState.failed);
      expect(() => host.session, throwsStateError);
      expect(
        find.textContaining('unexpected preparation exception'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Current database state: Failed'),
        findsOneWidget,
      );
    },
  );

  testWidgets('unexpected recovery exception fails a recovering host closed', (
    WidgetTester tester,
  ) async {
    final backup = createRestoreCandidate();
    final service = serviceWithEligibleBackup(backup);
    final replacement = _FakeRestoreReplacementService(host);
    final recovery = _FakeRestoreRecoveryService(
      host,
      recoveryError: StateError('unexpected recovery exception'),
    );
    await pumpWithService(
      tester,
      service,
      replacementServiceBuilder: (_) => replacement,
      recoveryServiceBuilder: (_, _) => recovery,
    );

    await _confirmRestore(tester, backup);

    expect(host.state, DatabaseSessionState.failed);
    expect(() => host.session, throwsStateError);
    expect(
      find.textContaining('unexpected recovery exception'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Current database state: Failed'),
      findsOneWidget,
    );
  });

  testWidgets('successful restore reports outcome and refreshes catalog', (
    WidgetTester tester,
  ) async {
    final backup = createRestoreCandidate();
    final service = serviceWithEligibleBackup(backup);
    final replacement = _FakeRestoreReplacementService(host);
    final recovery = _FakeRestoreRecoveryService(
      host,
      result: DatabaseRestoreResult(
        outcome: DatabaseRestoreOutcome.restored,
        candidatePath: backup.path,
      ),
    );
    await pumpWithService(
      tester,
      service,
      replacementServiceBuilder: (_) => replacement,
      recoveryServiceBuilder: (_, _) => recovery,
    );

    await tester.tap(
      find.byKey(ValueKey('database-diagnostics-restore-${backup.path}')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('database-diagnostics-restore-confirm')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('was restored successfully'), findsOneWidget);
    expect(find.textContaining(backup.uri.pathSegments.last), findsWidgets);
    expect(service.listCalls, greaterThan(1));
    expect(host.state, DatabaseSessionState.ready);
  });

  testWidgets('reports rollback and original recovery failures', (
    WidgetTester tester,
  ) async {
    final backup = createRestoreCandidate();
    final service = serviceWithEligibleBackup(backup);
    final replacement = _FakeRestoreReplacementService(host);
    final recovery = _FakeRestoreRecoveryService(
      host,
      result: DatabaseRestoreResult(
        outcome: DatabaseRestoreOutcome.rolledBack,
        candidatePath: backup.path,
        failureReason: 'candidate could not be opened',
      ),
    );
    await pumpWithService(
      tester,
      service,
      replacementServiceBuilder: (_) => replacement,
      recoveryServiceBuilder: (_, _) => recovery,
    );
    await _confirmRestore(tester, backup);

    expect(
      find.textContaining('original database was recovered'),
      findsOneWidget,
    );
    expect(
      find.textContaining('candidate could not be opened'),
      findsOneWidget,
    );
    expect(host.state, DatabaseSessionState.ready);
  });

  testWidgets('reports recovery through the verified safety backup', (
    WidgetTester tester,
  ) async {
    final backup = createRestoreCandidate();
    final service = serviceWithEligibleBackup(backup);
    final recovery = _FakeRestoreRecoveryService(
      host,
      result: DatabaseRestoreResult(
        outcome: DatabaseRestoreOutcome.recoveredFromSafetyBackup,
        candidatePath: backup.path,
        failureReason: 'candidate invalid',
        rollbackFailureReason: 'original could not be reopened',
      ),
    );
    await pumpWithService(
      tester,
      service,
      replacementServiceBuilder: (_) => _FakeRestoreReplacementService(host),
      recoveryServiceBuilder: (_, _) => recovery,
    );
    await _confirmRestore(tester, backup);

    expect(
      find.textContaining('verified safety backup was recovered'),
      findsOneWidget,
    );
    expect(find.textContaining('candidate invalid'), findsOneWidget);
    expect(
      find.textContaining('original could not be reopened'),
      findsOneWidget,
    );
    expect(host.state, DatabaseSessionState.ready);
  });

  testWidgets('recovery failure remains blocked and reports all reasons', (
    WidgetTester tester,
  ) async {
    final backup = createRestoreCandidate();
    final service = serviceWithEligibleBackup(backup);
    final recovery = _FakeRestoreRecoveryService(
      host,
      result: DatabaseRestoreResult(
        outcome: DatabaseRestoreOutcome.recoveryFailed,
        candidatePath: backup.path,
        failureReason: 'candidate invalid',
        rollbackFailureReason: 'original invalid',
        safetyBackupFailureReason: 'safety backup invalid',
      ),
    );
    await pumpWithService(
      tester,
      service,
      replacementServiceBuilder: (_) => _FakeRestoreReplacementService(host),
      recoveryServiceBuilder: (_, _) => recovery,
    );
    await _confirmRestore(tester, backup);

    expect(
      find.textContaining('Normal database access remains blocked'),
      findsOneWidget,
    );
    expect(find.textContaining('candidate invalid'), findsOneWidget);
    expect(find.textContaining('original invalid'), findsOneWidget);
    expect(find.textContaining('safety backup invalid'), findsOneWidget);
    expect(host.state, DatabaseSessionState.failed);
    expect(() => host.session, throwsStateError);
  });

  testWidgets('restore recovery continues after navigating away', (
    WidgetTester tester,
  ) async {
    final backup = createRestoreCandidate();
    final service = serviceWithEligibleBackup(backup);
    final replacement = _FakeRestoreReplacementService(
      host,
      preparationCompleter: Completer<DatabaseRestorePreparationResult>(),
    );
    final recovery = _FakeRestoreRecoveryService(
      host,
      resultCompleter: Completer<DatabaseRestoreResult>(),
    );
    await pumpWithService(
      tester,
      service,
      replacementServiceBuilder: (_) => replacement,
      recoveryServiceBuilder: (_, _) => recovery,
    );
    await tester.tap(
      find.byKey(ValueKey('database-diagnostics-restore-${backup.path}')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('database-diagnostics-restore-confirm')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox.shrink());

    replacement.preparationCompleter!.complete(_preparationFor(host, backup));
    await tester.pump();
    expect(recovery.calls, 1);
    recovery.resultCompleter!.complete(
      DatabaseRestoreResult(
        outcome: DatabaseRestoreOutcome.restored,
        candidatePath: backup.path,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(host.state, DatabaseSessionState.ready);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _confirmRestore(WidgetTester tester, File backup) async {
  await tester.tap(
    find.byKey(ValueKey('database-diagnostics-restore-${backup.path}')),
  );
  await tester.pump();
  await tester.tap(
    find.byKey(const ValueKey('database-diagnostics-restore-confirm')),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

DatabaseRestorePreparationResult _preparationFor(
  DatabaseSessionHost host,
  File backup,
) => DatabaseRestorePreparationResult(
  candidatePath: backup.path,
  activeDatabasePath: host.databasePath,
  safetyBackupPath: '${host.databasePath}.safety.sqlite',
  rollbackDatabasePath: '${host.databasePath}.rollback.sqlite',
  stagingDirectoryPath: '${host.databasePath}.restore-stage',
  stagedManifestPath: '${host.databasePath}.restore-stage\\candidate.json',
  preservedSidecarPaths: const [],
  journal: DatabaseRestoreJournal(
    formatVersion: 4,
    transactionId: '00000000-0000-4000-8000-000000000001',
    activeDatabasePath: host.databasePath,
    selectedBackupPath: backup.path,
    safetyBackupPath: '${host.databasePath}.safety.sqlite',
    safetyBackupVerified: true,
    originalRollbackDatabasePath: '${host.databasePath}.rollback.sqlite',
    transactionDirectoryPath: '${host.databasePath}.restore-stage',
    stagingDirectoryPath: '${host.databasePath}.restore-stage',
    stagedCandidatePath: '${host.databasePath}.restore-stage\\candidate.sqlite',
    stagedManifestPath: '${host.databasePath}.restore-stage\\candidate.json',
    originalSidecars: const [],
    phase: DatabaseRestoreJournalPhase.candidateInstalled,
    pendingOperation: null,
    completedRestorationOperations: const [],
    completedOperations: const [],
    candidateSidecars: const [],
    unresolvedOperations: const [],
    reconciledOperations: const [],
    revision: 1,
    updatedAt: DateTime.utc(2026),
  ),
);

class _FakeRestoreReplacementService
    extends DatabaseRestoreFileReplacementService {
  _FakeRestoreReplacementService(
    this.host, {
    this.preparationCompleter,
    this.preparationError,
  }) : super(sessionHost: host);

  final DatabaseSessionHost host;
  final Completer<DatabaseRestorePreparationResult>? preparationCompleter;
  final Object? preparationError;
  int calls = 0;

  @override
  Future<DatabaseRestorePreparationResult> prepareAndReplace({
    required File candidate,
    Directory? safetyBackupDirectory,
    DateTime? now,
  }) async {
    calls++;
    await host.beginRestoreRecovery();
    if (preparationError != null) throw preparationError!;
    return preparationCompleter?.future ?? _preparationFor(host, candidate);
  }
}

class _FakeRestoreRecoveryService extends DatabaseRestoreRecoveryService {
  _FakeRestoreRecoveryService(
    this.host, {
    this.result,
    this.resultCompleter,
    this.recoveryError,
  }) : super(sessionHost: host, backupService: host.session.backupService);

  final DatabaseSessionHost host;
  final DatabaseRestoreResult? result;
  final Completer<DatabaseRestoreResult>? resultCompleter;
  final Object? recoveryError;
  int calls = 0;

  @override
  Future<DatabaseRestoreResult> completeRestore(
    DatabaseRestorePreparationResult preparation,
  ) async {
    calls++;
    if (recoveryError != null) throw recoveryError!;
    final restoreResult =
        await resultCompleter?.future ??
        result ??
        DatabaseRestoreResult(
          outcome: DatabaseRestoreOutcome.restored,
          candidatePath: preparation.candidatePath,
        );
    if (host.state == DatabaseSessionState.recovering) {
      if (restoreResult.outcome == DatabaseRestoreOutcome.recoveryFailed) {
        host.failRestoreRecovery();
      } else {
        host.cancelRestoreRecovery();
      }
    }
    return restoreResult;
  }
}
