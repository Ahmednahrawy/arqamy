import 'dart:io';

import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/data/models/product_model.dart';
import 'package:arqamy/features/payment_ledger/data/ledger_import_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

Invoice _invoice(String id) {
  return Invoice(
    id: id,
    customerName: 'منى',
    products: [
      Product(
        name: 'قمح',
        weight: 10,
        packageWeight: 0,
        numberPackage: 0,
        price: 5,
      ),
    ],
    totalCost: 50,
    paid: 20,
    rest: 30,
    formattedDate: 'Nov 21, 2026',
    formattedTime: '10:30',
    invoiceAction: 'بيع',
    invoiceSerial: id,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initializeDateFormatting);

  late Directory temporaryDirectory;
  late DatabaseSessionHost host;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'arqamy_ledger_import_service_',
    );
    host = await DatabaseSessionHost.open(
      databasePath: '${temporaryDirectory.path}/ledger.sqlite',
    );
  });

  tearDown(() async {
    await host.close();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('the preview plans saved invoices in confirmed EGP', () async {
    await host.session.invoiceRepository.upsertAll([
      _invoice('a'),
      _invoice('b'),
    ]);

    final plan = await LedgerImportService.preview(host);

    expect(plan.currency.code, 'EGP');
    expect(plan.currency.minorUnitScale, 2);
    expect(plan.ready, isEmpty);
    expect(plan.held.map((held) => held.invoiceId), ['a', 'b']);
  });

  test('the preview reads the active database session each time', () async {
    await host.session.invoiceRepository.upsertAll([_invoice('a')]);
    final first = await LedgerImportService.preview(host);

    await host.session.invoiceRepository.upsertAll([_invoice('b')]);
    final second = await LedgerImportService.preview(host);

    expect(first.held, hasLength(1));
    expect(second.held, hasLength(2));
  });
}
