import 'dart:io';

import 'package:arqamy/core/database/app_database.dart' hide Invoice;
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/data/models/product_model.dart';
import 'package:arqamy/features/orderscreen/data/repositories/invoice_repository.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late AppDatabase database;
  late DriftInvoiceRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('invoice_provider_drift_');
    database = await AppDatabase.open(
      path: '${directory.path}${Platform.pathSeparator}arqamy.sqlite',
    );
    await database.ensureInitialCurrency();
    repository = DriftInvoiceRepository(database, currencyCode: 'EGP');
  });

  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  Invoice invoice({
    String id = 'drift-invoice-1',
    double total = 20,
    double paid = 0,
    double price = 10,
    String action = 'بيع',
  }) {
    return Invoice(
      id: id,
      customerName: 'Drift customer',
      products: [
        Product(
          name: 'Rice',
          weight: 2,
          packageWeight: 0,
          numberPackage: 0,
          price: price,
        ),
      ],
      totalCost: total,
      paid: paid,
      rest: total - paid,
      formattedDate: '08/12/2026',
      formattedTime: '10:00',
      invoiceAction: action,
      invoiceSerial: 'SERIAL-$id',
    );
  }

  test('provider loads, inserts, updates, and deletes through Drift', () async {
    final provider = InvoiceProvider.withRepository(repository);
    await provider.loadInvoices();
    expect(provider.invoices, isEmpty);

    await provider.saveInvoice(invoice());
    expect(provider.invoices.single.id, 'drift-invoice-1');
    expect((await repository.getAll()).single.totalCost, 20);

    await provider.updateInvoice(invoice(total: 30, paid: 5, price: 15));
    expect(provider.invoices.single.totalCost, 30);
    expect((await repository.getById('drift-invoice-1'))!.rest, 25);

    await provider.deleteInvoice('drift-invoice-1');
    expect(provider.invoices, isEmpty);
    expect(await repository.getAll(), isEmpty);
  });

  test('invoice records survive provider recreation', () async {
    final firstProvider = InvoiceProvider.withRepository(repository);
    await firstProvider.saveInvoice(invoice());

    final secondProvider = InvoiceProvider.withRepository(repository);
    await secondProvider.loadInvoices();

    expect(secondProvider.invoices.map((item) => item.id), [
      'drift-invoice-1',
    ]);
    expect(secondProvider.invoices.single.customerName, 'Drift customer');
  });

  test('failed Drift writes do not publish an invoice in provider state', () async {
    final provider = InvoiceProvider.withRepository(repository);
    await provider.loadInvoices();

    await expectLater(
      provider.saveInvoice(
        invoice(total: 20, action: 'unsupported-action'),
      ),
      throwsA(anything),
    );

    expect(provider.invoices, isEmpty);
    expect(await repository.getAll(), isEmpty);
  });
}
