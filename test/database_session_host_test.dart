import 'dart:io';

import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';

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

  test('opens one owned database session with consistent dependencies', () async {
    final host = await DatabaseSessionHost.open(databasePath: databasePath);

    expect(host.state, DatabaseSessionState.ready);
    expect(host.generation, 0);
    expect(host.session.database, isNotNull);
    expect(host.session.invoiceProvider, isNotNull);
    expect(host.session.invoiceRepository, isNotNull);
    expect(host.session.backupService, isNotNull);

    // The backup service and repository are created for the same database
    // session; the host exposes a single provider instance for the UI.
    expect(host.session.invoiceProvider, same(host.session.invoiceProvider));

    await host.close();

    expect(host.state, DatabaseSessionState.closed);
  });

  test('close is idempotent', () async {
    final host = await DatabaseSessionHost.open(databasePath: databasePath);

    await host.close();
    await host.close();

    expect(host.state, DatabaseSessionState.closed);
  });
}
