import 'dart:async';
import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  late Directory temporaryDirectory;
  late String databasePath;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'arqamy_database_session_host_',
    );
    databasePath = '${temporaryDirectory.path}/ledger.sqlite';
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test(
    'opens one owned database session with consistent dependencies',
    () async {
      final host = await DatabaseSessionHost.open(databasePath: databasePath);

      expect(host.state, DatabaseSessionState.ready);
      expect(host.generation, 0);
      expect(host.session.database, isNotNull);
      expect(host.session.invoiceProvider, isNotNull);
      expect(host.session.invoiceRepository, isNotNull);
      expect(host.session.backupService, isNotNull);

      final currencyCount = await host.session.database
          .customSelect('SELECT COUNT(*) AS count FROM currencies')
          .getSingle();
      expect(currencyCount.read<int>('count'), 1);
      await host.session.invoiceProvider.loadInvoices();

      await host.close();

      expect(host.state, DatabaseSessionState.closed);
    },
  );

  test(
    'recovery session can be rebuilt after a failed unpublished attempt',
    () async {
      var initializationCount = 0;
      Future<void> initializer(AppDatabase database) async {
        initializationCount++;
        await database.ensureInitialCurrency();
        if (initializationCount == 2) {
          throw StateError('first recovery initialization failed');
        }
      }

      final host = await DatabaseSessionHost.open(
        databasePath: databasePath,
        sessionInitializer: initializer,
      );
      final original = await host.beginRestoreRecovery();
      await host.closeSessionForRestore();

      expect(host.state, DatabaseSessionState.recovering);
      expect(() => host.session, throwsStateError);

      await expectLater(
        host.buildRecoverySession(),
        throwsA(isA<StateError>()),
      );
      expect(host.state, DatabaseSessionState.recovering);
      expect(() => host.session, throwsStateError);

      final replacement = await host.buildRecoverySession();
      expect(host.state, DatabaseSessionState.recovering);
      expect(() => host.session, throwsStateError);
      expect(replacement.database, isNot(same(original.database)));

      host.publishRecoverySession(replacement);

      expect(host.state, DatabaseSessionState.ready);
      expect(host.generation, 1);
      expect(host.session, same(replacement));
      expect(host.session.database, isNot(same(original.database)));

      await host.close();
    },
  );

  test('close is idempotent', () async {
    final host = await DatabaseSessionHost.open(databasePath: databasePath);

    await host.close();
    await host.close();

    expect(host.state, DatabaseSessionState.closed);
  });

  test(
    'replacement publishes fresh dependencies and increments generation',
    () async {
      final host = await DatabaseSessionHost.open(databasePath: databasePath);
      final previous = host.session;
      var notifications = 0;
      host.addListener(() => notifications++);

      await host.replaceSession();

      expect(host.state, DatabaseSessionState.ready);
      expect(host.generation, 1);
      expect(notifications, 1);
      expect(host.session.database, isNot(same(previous.database)));
      await expectLater(
        previous.database.customSelect('SELECT 1').get(),
        throwsA(anything),
      );
      expect(
        host.session.invoiceRepository,
        isNot(same(previous.invoiceRepository)),
      );
      expect(
        host.session.invoiceProvider,
        isNot(same(previous.invoiceProvider)),
      );
      expect(host.session.backupService, isNot(same(previous.backupService)));
      expect(host.databasePath, databasePath);

      await host.close();
    },
  );

  test(
    'replacement waits for admitted work and rejects new top-level work',
    () async {
      final host = await DatabaseSessionHost.open(databasePath: databasePath);
      final started = Completer<void>();
      final release = Completer<void>();

      final originalSession = host.session;
      final admittedOperation = host.coordinator.run(() async {
        started.complete();
        await release.future;
        expect(host.session, same(originalSession));
      });
      await started.future;

      final replacement = host.replaceSession();
      await Future<void>.delayed(Duration.zero);

      expect(host.state, DatabaseSessionState.recovering);
      await expectLater(host.coordinator.run(() async {}), throwsStateError);

      release.complete();
      await admittedOperation;
      await replacement;

      expect(host.state, DatabaseSessionState.ready);
      expect(host.generation, 1);
      await host.close();
    },
  );

  test(
    'replacement open failure leaves host failed with no usable session',
    () async {
      var openCount = 0;
      Future<AppDatabase> opener(String path) async {
        openCount++;
        if (openCount == 2) throw StateError('replacement open failed');
        return AppDatabase.open(path: path);
      }

      final host = await DatabaseSessionHost.open(
        databasePath: databasePath,
        databaseOpener: opener,
      );

      await expectLater(host.replaceSession(), throwsStateError);

      expect(host.state, DatabaseSessionState.failed);
      expect(host.generation, 0);
      expect(() => host.session, throwsStateError);
      await expectLater(host.coordinator.run(() async {}), throwsStateError);
    },
  );

  test('replacement initialization failure leaves host failed', () async {
    var initializationCount = 0;
    Future<void> initializer(AppDatabase database) async {
      initializationCount++;
      await database.ensureInitialCurrency();
      if (initializationCount == 2) {
        throw StateError('replacement initialization failed');
      }
    }

    final host = await DatabaseSessionHost.open(
      databasePath: databasePath,
      sessionInitializer: initializer,
    );

    await expectLater(host.replaceSession(), throwsStateError);

    expect(host.state, DatabaseSessionState.failed);
    expect(host.generation, 0);
    expect(() => host.session, throwsStateError);
  });

  testWidgets(
    'session scope rebuilds its dependent subtree after replacement',
    (tester) async {
      final host = (await tester.runAsync(
        () => DatabaseSessionHost.open(databasePath: databasePath),
      ))!;
      var buildCount = 0;
      AppDatabase? observedDatabase;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: DatabaseSessionScope(
            host: host,
            child: Builder(
              builder: (context) {
                buildCount++;
                observedDatabase = Provider.of<AppDatabase>(context);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      final initialBuildCount = buildCount;
      final previousDatabase = observedDatabase;

      await tester.runAsync(() => host.replaceSession());
      await tester.pump();

      expect(buildCount, greaterThan(initialBuildCount));
      expect(observedDatabase, isNot(same(previousDatabase)));
      expect(observedDatabase, same(host.session.database));

      await tester.runAsync(host.close);
    },
  );
}
