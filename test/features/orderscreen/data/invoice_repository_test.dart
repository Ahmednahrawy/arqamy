import 'dart:io';

import 'package:arqamy/core/database/app_database.dart' hide Invoice;
import 'package:arqamy/core/helpers/invoice_action.dart';
import 'package:arqamy/core/helpers/invoice_discount.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/data/models/product_model.dart';
import 'package:arqamy/features/orderscreen/data/repositories/invoice_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  late AppDatabase database;
  late DriftInvoiceRepository repository;
  late DateTime now;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('invoice_repository_');
    database = await AppDatabase.open(
      path: '${directory.path}${Platform.pathSeparator}invoices.sqlite',
    );
    now = DateTime.utc(2026, 12, 7, 10);
    repository = DriftInvoiceRepository(
      database,
      currencyCode: 'EGP',
      clock: () => now,
    );
    await database.customStatement(
      'INSERT INTO currencies (currency_code, minor_unit_scale, display_name) '
      'VALUES (?, ?, ?)',
      ['EGP', 2, 'Egyptian pound'],
    );
  });

  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  Invoice sampleInvoice({
    String id = 'invoice-1',
    String? customerId,
    String action = 'بيع',
    double total = 48,
    double? subtotal,
    InvoiceDiscount? discount,
    double paid = 10,
    double rest = 38,
    String date = '07/12/2026',
  }) {
    final subtotalValue = subtotal ?? total;
    return Invoice(
      id: id,
      customerName: 'Customer snapshot',
      products: [
        Product(
          name: 'Product A',
          weight: (subtotalValue - 9) / 5,
          packageWeight: 0,
          numberPackage: 0,
          price: 5,
        ),
        Product(
          name: 'Product B',
          weight: 2,
          packageWeight: 0,
          numberPackage: 0,
          price: 4.5,
        ),
      ],
      totalCost: total,
      paid: paid,
      rest: rest,
      formattedDate: date,
      formattedTime: '10:15 AM',
      invoiceAction: action,
      invoiceSerial: 'SERIAL-1',
      subtotalCost: subtotal,
      discount: discount,
      customerId: customerId,
    );
  }

  Future<String> createCustomer() async {
    await database.customStatement(
      'INSERT INTO parties (party_id, display_name, created_at, updated_at) '
      'VALUES (?, ?, ?, ?)',
      ['customer-1', 'Customer', 1, 1],
    );
    await database.customStatement(
      'INSERT INTO party_roles (party_id, role) VALUES (?, ?)',
      ['customer-1', 'customer'],
    );
    return 'customer-1';
  }

  test(
    'inserts and reads invoice snapshots, totals, and ordered lines',
    () async {
      await repository.insert(sampleInvoice());

      final loaded = await repository.getById('invoice-1');
      expect(loaded, isNotNull);
      expect(loaded!.customerName, 'Customer snapshot');
      expect(loaded.formattedDate, '07/12/2026');
      expect(loaded.formattedTime, '10:15 AM');
      expect(loaded.totalCost, 48);
      expect(loaded.paid, 10);
      expect(loaded.rest, 38);
      expect(loaded.products.map((line) => line.name), [
        'Product A',
        'Product B',
      ]);
      expect(loaded.products.map((line) => line.lineTotal.toDouble()), [39, 9]);
      expect((await repository.getAll()).map((invoice) => invoice.id), [
        'invoice-1',
      ]);
    },
  );

  test('persists discount input and resolved subtotal values', () async {
    const discount = InvoiceDiscount(
      type: InvoiceDiscountType.percent,
      value: 4,
      amount: 2,
    );
    final invoice = sampleInvoice(total: 48, subtotal: 50, discount: discount);

    await repository.insert(invoice);
    final loaded = (await repository.getById(invoice.id))!;

    expect(loaded.subtotalCost, 50);
    expect(loaded.discount?.type, InvoiceDiscountType.percent);
    expect(loaded.discount?.value, 4);
    expect(loaded.discount?.amount, 2);
  });

  test('rejects duplicate invoice IDs without changing saved lines', () async {
    await repository.insert(sampleInvoice());
    await expectLater(repository.insert(sampleInvoice()), throwsA(anything));

    expect(await database.select(database.invoices).get(), hasLength(1));
    expect(await database.select(database.invoiceLines).get(), hasLength(2));
  });

  test(
    'update is strict, replaces lines atomically, and preserves order',
    () async {
      await repository.insert(sampleInvoice());
      now = now.add(const Duration(minutes: 5));
      final updated = sampleInvoice(
        total: 45,
        paid: 15,
        rest: 30,
        date: '08/12/2026',
      );

      await repository.update(updated);

      final loaded = (await repository.getById(updated.id))!;
      expect(loaded.totalCost, 45);
      expect(loaded.paid, 15);
      expect(loaded.rest, 30);
      expect(loaded.formattedDate, '08/12/2026');
      expect(await database.select(database.invoiceLines).get(), hasLength(2));
      expect(
        (await database.select(database.invoices).getSingle()).displayOrder,
        0,
      );
      await expectLater(
        repository.update(sampleInvoice(id: 'missing')),
        throwsA(isA<StateError>()),
      );
    },
  );

  test('delete removes invoice and its lines in one transaction', () async {
    await repository.insert(sampleInvoice());

    await repository.delete('invoice-1');
    await repository.delete('missing');

    expect(await database.select(database.invoices).get(), isEmpty);
    expect(await database.select(database.invoiceLines).get(), isEmpty);
  });

  test(
    'customer assignment validates role and creates one matching account',
    () async {
      final customerId = await createCustomer();
      await repository.insert(sampleInvoice());

      final linked = await repository.assignCustomerIds({
        'invoice-1': customerId,
      });

      expect(linked, 1);
      final invoice = (await database.select(database.invoices).getSingle());
      expect(invoice.partyId, customerId);
      expect(invoice.partyRole, 'customer');
      expect(invoice.financialAccountId, isNotEmpty);
      expect(
        await database.select(database.financialAccounts).get(),
        hasLength(1),
      );
      expect(await repository.assignCustomerIds({'invoice-1': customerId}), 0);
    },
  );

  test('purchase invoices are not linked to customer parties', () async {
    final customerId = await createCustomer();
    await repository.insert(
      sampleInvoice(
        id: 'purchase-1',
        action: InvoiceAction.purchase.storedValue,
      ),
    );

    expect(await repository.assignCustomerIds({'purchase-1': customerId}), 0);
    final invoice = await database.select(database.invoices).getSingle();
    expect(invoice.partyId, isNull);
  });

  test(
    'rejects unknown customer roles and unsupported currency scales',
    () async {
      await database.customStatement(
        'INSERT INTO parties (party_id, display_name, created_at, updated_at) '
        'VALUES (?, ?, ?, ?)',
        ['supplier-1', 'Supplier', 1, 1],
      );
      await database.customStatement(
        'INSERT INTO party_roles (party_id, role) VALUES (?, ?)',
        ['supplier-1', 'supplier'],
      );

      await expectLater(
        repository.insert(sampleInvoice(customerId: 'supplier-1')),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        DriftInvoiceRepository(
          database,
          currencyCode: 'USD',
        ).insert(sampleInvoice()),
        throwsA(isA<StateError>()),
      );
    },
  );

  test('rejects weight precision finer than 0.01 kg without writing', () async {
    final valid = sampleInvoice();
    final invalid = Invoice(
      id: valid.id,
      customerName: valid.customerName,
      products: [
        Product(
          name: 'Fine precision',
          weight: 7.801,
          packageWeight: 0,
          numberPackage: 0,
          price: 5,
        ),
        valid.products[1],
      ],
      totalCost: valid.totalCost,
      paid: valid.paid,
      rest: valid.rest,
      formattedDate: valid.formattedDate,
      formattedTime: valid.formattedTime,
      invoiceAction: valid.invoiceAction,
      invoiceSerial: valid.invoiceSerial,
    );

    await expectLater(
      repository.insert(invalid),
      throwsA(isA<ArgumentError>()),
    );
    expect(await database.select(database.invoices).get(), isEmpty);
    expect(await database.select(database.invoiceLines).get(), isEmpty);
  });

  test(
    'rejects a discount whose resolved amount does not match the total',
    () async {
      const discount = InvoiceDiscount(
        type: InvoiceDiscountType.amount,
        value: 2,
        amount: 2,
      );

      await expectLater(
        repository.insert(
          sampleInvoice(total: 49, subtotal: 50, discount: discount),
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(await database.select(database.invoices).get(), isEmpty);
    },
  );
}
