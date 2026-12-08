import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/helpers/invoice_action.dart';
import 'package:arqamy/core/helpers/invoice_discount.dart';
import 'package:arqamy/core/helpers/money.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart' as model;
import 'package:arqamy/features/orderscreen/data/models/product_model.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

/// Persistence boundary for operational invoices.
///
/// The application provider delegates durable invoice operations through
/// this interface. App startup injects [DriftInvoiceRepository].
abstract interface class InvoiceRepository {
  Future<List<model.Invoice>> getAll();

  Future<model.Invoice?> getById(String invoiceId);

  Future<void> insert(model.Invoice invoice);

  Future<void> update(model.Invoice invoice);

  /// Inserts or replaces a batch atomically. Existing display order is kept.
  Future<void> upsertAll(List<model.Invoice> invoices);

  Future<void> delete(String invoiceId);

  Future<int> assignCustomerIds(Map<String, String> customerIdByInvoiceId);
}

/// Ephemeral repository used by draft-only providers and isolated tests.
/// The application entry point injects [DriftInvoiceRepository] instead.
class InMemoryInvoiceRepository implements InvoiceRepository {
  final Map<String, model.Invoice> _invoices = {};

  @override
  Future<List<model.Invoice>> getAll() async =>
      List.unmodifiable(_invoices.values);

  @override
  Future<model.Invoice?> getById(String invoiceId) async =>
      _invoices[invoiceId];

  @override
  Future<void> insert(model.Invoice invoice) async {
    if (_invoices.containsKey(invoice.id)) {
      throw StateError('Invoice ${invoice.id} already exists');
    }
    _invoices[invoice.id] = invoice;
  }

  @override
  Future<void> update(model.Invoice invoice) async {
    if (!_invoices.containsKey(invoice.id)) {
      throw StateError('Invoice ${invoice.id} was not found');
    }
    _invoices[invoice.id] = invoice;
  }

  @override
  Future<void> upsertAll(List<model.Invoice> invoices) async {
    final ids = <String>{};
    for (final invoice in invoices) {
      if (!ids.add(invoice.id)) {
        throw ArgumentError(
          'Invoice batch contains duplicate ID ${invoice.id}.',
        );
      }
    }
    final updated = Map<String, model.Invoice>.of(_invoices);
    for (final invoice in invoices) {
      updated[invoice.id] = invoice;
    }
    _invoices
      ..clear()
      ..addAll(updated);
  }

  @override
  Future<void> delete(String invoiceId) async {
    _invoices.remove(invoiceId);
  }

  @override
  Future<int> assignCustomerIds(
    Map<String, String> customerIdByInvoiceId,
  ) async {
    var linked = 0;
    for (final entry in customerIdByInvoiceId.entries) {
      final invoice = _invoices[entry.key];
      if (invoice == null || invoice.customerId != null) continue;
      final action = InvoiceAction.tryParse(invoice.invoiceAction);
      if (action == null || action == InvoiceAction.purchase) continue;
      _invoices[entry.key] = invoice.withCustomerId(entry.value);
      linked++;
    }
    return linked;
  }
}

/// Drift implementation of [InvoiceRepository].
///
/// This repository owns neither the database lifecycle nor provider state.
/// It requires an explicitly configured two-decimal currency; it never
/// infers a currency from locale, country, or device settings.
class DriftInvoiceRepository implements InvoiceRepository {
  DriftInvoiceRepository(
    this._database, {
    required String currencyCode,
    Uuid uuid = const Uuid(),
    DateTime Function()? clock,
  }) : _currencyCode = currencyCode.trim().toUpperCase(),
       _uuid = uuid,
       _clock = clock ?? DateTime.now {
    if (_currencyCode.isEmpty) {
      throw ArgumentError.value(currencyCode, 'currencyCode');
    }
  }

  final AppDatabase _database;
  final String _currencyCode;
  final Uuid _uuid;
  final DateTime Function() _clock;

  @override
  Future<List<model.Invoice>> getAll() async {
    final rows =
        await (_database.select(_database.invoices)..orderBy([
              (row) => OrderingTerm.asc(row.displayOrder),
              (row) => OrderingTerm.asc(row.id),
            ]))
            .get();
    final result = <model.Invoice>[];
    for (final row in rows) {
      result.add(await _toModel(row));
    }
    return result;
  }

  @override
  Future<model.Invoice?> getById(String invoiceId) async {
    final row = await (_database.select(
      _database.invoices,
    )..where((invoice) => invoice.id.equals(invoiceId))).getSingleOrNull();
    return row == null ? null : _toModel(row);
  }

  @override
  Future<void> insert(model.Invoice invoice) async {
    await _database.transaction(() async {
      await _validateCurrency();
      final now = _clock();
      final party = await _resolveCustomerParty(invoice);
      final maxDisplayOrder = _database.invoices.displayOrder.max();
      final lastOrder = await (_database.selectOnly(
        _database.invoices,
      )..addColumns([maxDisplayOrder])).getSingle();
      final displayOrder = (lastOrder.read(maxDisplayOrder) ?? -1) + 1;

      await _database
          .into(_database.invoices)
          .insert(
            _invoiceCompanion(
              invoice,
              party: party,
              displayOrder: displayOrder,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _insertLines(invoice);
    });
  }

  @override
  Future<void> update(model.Invoice invoice) async {
    await _database.transaction(() async {
      await _validateCurrency();
      final existing = await (_database.select(
        _database.invoices,
      )..where((row) => row.id.equals(invoice.id))).getSingleOrNull();
      if (existing == null) {
        throw StateError('Invoice ${invoice.id} was not found');
      }

      final party = await _resolveCustomerParty(invoice);
      await _database
          .into(_database.invoices)
          .insertOnConflictUpdate(
            _invoiceCompanion(
              invoice,
              party: party,
              displayOrder: existing.displayOrder ?? 0,
              createdAt: existing.createdAt,
              updatedAt: _clock(),
            ),
          );
      await (_database.delete(
        _database.invoiceLines,
      )..where((line) => line.invoiceId.equals(invoice.id))).go();
      await _insertLines(invoice);
    });
  }

  @override
  Future<void> upsertAll(List<model.Invoice> invoices) async {
    final ids = <String>{};
    for (final invoice in invoices) {
      if (!ids.add(invoice.id)) {
        throw ArgumentError(
          'Invoice batch contains duplicate ID ${invoice.id}.',
        );
      }
    }
    await _database.transaction(() async {
      await _validateCurrency();
      final maxDisplayOrder = _database.invoices.displayOrder.max();
      final lastOrder = await (_database.selectOnly(
        _database.invoices,
      )..addColumns([maxDisplayOrder])).getSingle();
      var nextDisplayOrder = (lastOrder.read(maxDisplayOrder) ?? -1) + 1;

      for (final invoice in invoices) {
        final existing = await (_database.select(
          _database.invoices,
        )..where((row) => row.id.equals(invoice.id))).getSingleOrNull();
        final now = _clock();
        final party = await _resolveCustomerParty(invoice);
        final displayOrder = existing?.displayOrder ?? nextDisplayOrder++;
        await _database
            .into(_database.invoices)
            .insertOnConflictUpdate(
              _invoiceCompanion(
                invoice,
                party: party,
                displayOrder: displayOrder,
                createdAt: existing?.createdAt ?? now,
                updatedAt: now,
              ),
            );
        if (existing != null) {
          await (_database.delete(
            _database.invoiceLines,
          )..where((line) => line.invoiceId.equals(invoice.id))).go();
        }
        await _insertLines(invoice);
      }
    });
  }

  @override
  Future<void> delete(String invoiceId) async {
    await _database.transaction(() async {
      final existing = await (_database.select(
        _database.invoices,
      )..where((row) => row.id.equals(invoiceId))).getSingleOrNull();
      if (existing == null) return;

      await (_database.delete(
        _database.invoiceLines,
      )..where((line) => line.invoiceId.equals(invoiceId))).go();
      await (_database.delete(
        _database.invoices,
      )..where((row) => row.id.equals(invoiceId))).go();
    });
  }

  @override
  Future<int> assignCustomerIds(
    Map<String, String> customerIdByInvoiceId,
  ) async {
    for (final entry in customerIdByInvoiceId.entries) {
      if (entry.key.trim().isEmpty || entry.value.trim().isEmpty) {
        throw ArgumentError.value(
          customerIdByInvoiceId,
          'customerIdByInvoiceId',
          'Invoice and customer IDs must not be empty.',
        );
      }
    }

    return _database.transaction(() async {
      await _validateCurrency();
      var linked = 0;
      for (final entry in customerIdByInvoiceId.entries) {
        final row = await (_database.select(
          _database.invoices,
        )..where((invoice) => invoice.id.equals(entry.key))).getSingleOrNull();
        if (row == null || row.partyId != null) continue;

        final action = _actionFromStorage(row.action);
        if (action == null || action == InvoiceAction.purchase) continue;

        final party = await _resolvePartyAndAccount(entry.value);
        await (_database.update(
          _database.invoices,
        )..where((invoice) => invoice.id.equals(entry.key))).write(
          row.copyWith(
            partyId: Value(entry.value),
            partyRole: const Value('customer'),
            financialAccountId: Value(party.accountId),
            currencyCode: Value(_currencyCode),
            updatedAt: _clock(),
          ),
        );
        linked++;
      }
      return linked;
    });
  }

  Future<void> _validateCurrency() async {
    final currency = await (_database.select(
      _database.currencies,
    )..where((row) => row.code.equals(_currencyCode))).getSingleOrNull();
    if (currency == null) {
      throw StateError(
        'Currency $_currencyCode is not configured in the database.',
      );
    }
    if (currency.minorUnitScale != 2) {
      throw StateError(
        'Operational invoices currently require a two-decimal currency.',
      );
    }
  }

  Future<_ResolvedParty?> _resolveCustomerParty(model.Invoice invoice) async {
    final customerId = invoice.customerId?.trim();
    if (customerId == null || customerId.isEmpty) return null;

    final action = InvoiceAction.tryParse(invoice.invoiceAction);
    if (action == null || action == InvoiceAction.purchase) {
      throw ArgumentError(
        'Only sale, storage, and manufacture invoices can be linked to a customer.',
      );
    }
    return _resolvePartyAndAccount(customerId);
  }

  Future<_ResolvedParty> _resolvePartyAndAccount(String partyId) async {
    final role =
        await (_database.select(_database.partyRoles)..where(
              (row) =>
                  row.partyId.equals(partyId) & row.role.equals('customer'),
            ))
            .getSingleOrNull();
    if (role == null) {
      throw StateError('Party $partyId does not have the customer role.');
    }

    final accounts =
        await (_database.select(_database.financialAccounts)..where(
              (row) =>
                  row.partyId.equals(partyId) &
                  row.role.equals('customer') &
                  row.currencyCode.equals(_currencyCode),
            ))
            .get();
    if (accounts.length > 1) {
      throw StateError(
        'Party $partyId has multiple customer accounts in $_currencyCode.',
      );
    }
    if (accounts.length == 1) {
      return _ResolvedParty(partyId, accounts.single.id);
    }

    final accountId = _uuid.v4();
    await _database
        .into(_database.financialAccounts)
        .insert(
          FinancialAccountsCompanion.insert(
            id: accountId,
            partyId: partyId,
            role: 'customer',
            currencyCode: _currencyCode,
            createdAt: _clock(),
          ),
        );
    return _ResolvedParty(partyId, accountId);
  }

  InvoicesCompanion _invoiceCompanion(
    model.Invoice invoice, {
    required _ResolvedParty? party,
    required int displayOrder,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) {
    final action = InvoiceAction.tryParse(invoice.invoiceAction);
    if (action == null) {
      throw ArgumentError.value(
        invoice.invoiceAction,
        'invoice.invoiceAction',
        'A known invoice action is required.',
      );
    }

    for (var index = 0; index < invoice.products.length; index++) {
      _validateProduct(invoice.products[index], index);
    }

    final total = _money(invoice.totalCost, 'invoice.totalCost');
    final subtotal = _money(
      invoice.subtotalCost ?? invoice.totalCost,
      'invoice.subtotalCost',
    );
    final discount = invoice.discount;
    final discountAmount = _money(
      discount?.amount ?? 0,
      'invoice.discount.amount',
    );
    if (total.isNegative || subtotal.isNegative || discountAmount.isNegative) {
      throw ArgumentError('Invoice totals and discount must not be negative.');
    }
    final lineSubtotal = Money.sum(
      invoice.products.map((product) => product.lineTotal),
    );
    if (lineSubtotal != subtotal) {
      throw ArgumentError(
        'Invoice subtotal must equal the sum of its stored product lines.',
      );
    }
    if (subtotal - discountAmount != total) {
      throw ArgumentError(
        'Invoice total must equal subtotal minus the resolved discount.',
      );
    }
    _money(invoice.paid, 'invoice.paid');
    _money(invoice.rest, 'invoice.rest');
    if (invoice.id.trim().isEmpty || invoice.invoiceSerial.trim().isEmpty) {
      throw ArgumentError('Invoice ID and serial must not be empty.');
    }

    return InvoicesCompanion.insert(
      id: invoice.id,
      serial: invoice.invoiceSerial,
      action: action.name,
      legacyAction: Value(invoice.invoiceAction),
      customerNameSnapshot: Value(invoice.customerName),
      formattedDateSnapshot: Value(invoice.formattedDate),
      formattedTimeSnapshot: Value(invoice.formattedTime),
      partyId: Value(party?.partyId),
      partyRole: Value(party == null ? null : 'customer'),
      financialAccountId: Value(party?.accountId),
      currencyCode: Value(_currencyCode),
      totalMinor: Value(total.minorUnits),
      subtotalMinor: Value(subtotal.minorUnits),
      discountType: Value(discount?.type.storageValue),
      discountInputValueDecimal: Value(discount?.value.toString()),
      discountAmountMinor: Value(
        discount == null ? null : discountAmount.minorUnits,
      ),
      displayOrder: Value(displayOrder),
      legacyTotalValue: Value(invoice.totalCost.toString()),
      legacyPaidValue: Value(invoice.paid.toString()),
      legacyRemainingValue: Value(invoice.rest.toString()),
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  Future<void> _insertLines(model.Invoice invoice) async {
    for (var index = 0; index < invoice.products.length; index++) {
      final product = invoice.products[index];
      _validateProduct(product, index);
      final lineTotal = product.lineTotal;
      if (lineTotal.isNegative) {
        throw ArgumentError('Invoice line $index has a negative total.');
      }
      await _database
          .into(_database.invoiceLines)
          .insert(
            InvoiceLinesCompanion.insert(
              id: _uuid.v4(),
              invoiceId: invoice.id,
              lineIndex: index,
              productName: product.name,
              quantityDecimal: Value(product.weight.toString()),
              packageWeightDecimal: Value(product.packageWeight.toString()),
              packageCount: Value(product.numberPackage),
              unitPriceDecimal: Value(product.price.toString()),
              lineTotalMinor: Value(lineTotal.minorUnits),
              currencyCode: Value(_currencyCode),
            ),
          );
    }
  }

  void _validateProduct(Product product, int index) {
    if (product.name.trim().isEmpty) {
      throw ArgumentError('Invoice line $index requires a product name.');
    }
    _validateWeight(product.weight, 'invoice line $index weight');
    _validateWeight(
      product.packageWeight,
      'invoice line $index package weight',
    );
    if (product.numberPackage < 0) {
      throw ArgumentError('Invoice line $index has an invalid package count.');
    }
    final packedWeight = product.packageWeight * product.numberPackage;
    if (!packedWeight.isFinite || packedWeight > product.weight) {
      throw ArgumentError(
        'Invoice line $index has invalid package quantities.',
      );
    }
    _money(product.price, 'invoice line $index price');
    _money(product.lineTotal.toDouble(), 'invoice line $index total');
  }

  Future<model.Invoice> _toModel(dynamic row) async {
    final lines =
        await (_database.select(_database.invoiceLines)
              ..where((line) => line.invoiceId.equals(row.id))
              ..orderBy([(line) => OrderingTerm.asc(line.lineIndex)]))
            .get();

    final products = <Product>[];
    for (final line in lines) {
      final weight = _parseDecimal(line.quantityDecimal, 'line quantity');
      final packageWeight = _parseDecimal(
        line.packageWeightDecimal,
        'line package weight',
      );
      final packageCount = line.packageCount;
      final price = _parseDecimal(line.unitPriceDecimal, 'line unit price');
      final totalMinor = line.lineTotalMinor;
      products.add(
        Product(
          name: line.productName,
          weight: weight,
          packageWeight: packageWeight,
          numberPackage: packageCount ?? 0,
          price: price,
          lineTotalOverride: totalMinor == null
              ? null
              : Money.fromMinorUnits(totalMinor),
        ),
      );
    }

    final action = _actionFromStorage(row.action);
    final hasDiscountData =
        row.discountType != null ||
        row.discountInputValueDecimal != null ||
        row.discountAmountMinor != null;
    InvoiceDiscount? discount;
    if (hasDiscountData) {
      if (row.discountType == null ||
          row.discountInputValueDecimal == null ||
          row.discountAmountMinor == null) {
        throw const FormatException(
          'Stored invoice discount data is incomplete.',
        );
      }
      discount = InvoiceDiscount(
        type: InvoiceDiscountTypeStorage.fromStorage(row.discountType),
        value: _parseDecimal(
          row.discountInputValueDecimal,
          'invoice discount input',
        ),
        amount: Money.fromMinorUnits(row.discountAmountMinor as int).toDouble(),
      );
    }

    return model.Invoice(
      id: row.id as String,
      customerName: (row.customerNameSnapshot as String?) ?? '',
      products: products,
      totalCost: _storedMoney(row.totalMinor, row.legacyTotalValue),
      paid: _parseLegacyMoney(row.legacyPaidValue),
      rest: _parseLegacyMoney(row.legacyRemainingValue),
      formattedDate: (row.formattedDateSnapshot as String?) ?? '',
      formattedTime: (row.formattedTimeSnapshot as String?) ?? '',
      invoiceAction: (row.legacyAction as String?) ?? action?.storedValue,
      invoiceSerial: row.serial as String,
      subtotalCost: row.subtotalMinor == null
          ? null
          : Money.fromMinorUnits(row.subtotalMinor as int).toDouble(),
      discount: discount,
      customerId: row.partyRole == 'customer' ? row.partyId as String? : null,
    );
  }

  static void _validateWeight(double value, String field) {
    if (!value.isFinite || value < 0 || value >= 1e12) {
      throw ArgumentError.value(
        value,
        field,
        'Must be finite, non-negative, and within the supported safety limit.',
      );
    }
    final hundredths = value * 100;
    if (!hundredths.isFinite ||
        (hundredths - hundredths.roundToDouble()).abs() > 1e-6) {
      throw ArgumentError.value(
        value,
        field,
        'Weight must be representable to 0.01 kg without rounding.',
      );
    }
  }

  static InvoiceAction? _actionFromStorage(String value) {
    for (final action in InvoiceAction.values) {
      if (action.name == value) return action;
    }
    return null;
  }

  static Money _money(double value, String field) {
    final money = Money.tryFromDouble(value);
    if (money == null) {
      throw ArgumentError.value(
        value,
        field,
        'Must be a finite supported amount.',
      );
    }
    return money;
  }

  static double _parseDecimal(String? value, String field) {
    final parsed = value == null ? null : double.tryParse(value);
    if (parsed == null || !parsed.isFinite) {
      throw FormatException('Invalid stored $field.');
    }
    return parsed;
  }

  static double _parseLegacyMoney(String? value) {
    if (value == null) {
      throw const FormatException(
        'A required stored legacy invoice amount is missing.',
      );
    }
    final parsed = double.tryParse(value);
    if (parsed == null || !parsed.isFinite) {
      throw const FormatException('Invalid stored legacy invoice amount.');
    }
    return parsed;
  }

  static double _storedMoney(int? minorUnits, String? legacyValue) {
    if (minorUnits != null) {
      return Money.fromMinorUnits(minorUnits).toDouble();
    }
    return _parseLegacyMoney(legacyValue);
  }
}

class _ResolvedParty {
  const _ResolvedParty(this.partyId, this.accountId);

  final String partyId;
  final String accountId;
}
