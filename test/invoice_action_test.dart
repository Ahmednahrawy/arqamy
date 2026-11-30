import 'package:arqamy/core/helpers/invoice_action.dart';
import 'package:arqamy/core/helpers/invoice_action_l10n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stored values never change', () {
    expect(InvoiceAction.purchase.storedValue, 'شراء');
    expect(InvoiceAction.sale.storedValue, 'بيع');
    expect(InvoiceAction.storage.storedValue, 'تخزين');
    expect(InvoiceAction.manufacture.storedValue, 'تصنيع');
  });

  test('storedValues keeps the selector order used today', () {
    expect(InvoiceAction.storedValues, ['شراء', 'بيع', 'تخزين', 'تصنيع']);
    expect(InvoiceAction.storedValues, InvoiceActionL10n.actions);
  });

  test('visibleActions only includes manufacture when enabled', () {
    expect(InvoiceActionL10n.visibleActions(showManufacture: false), [
      'شراء',
      'بيع',
      'تخزين',
    ]);
    expect(InvoiceActionL10n.visibleActions(showManufacture: true), [
      'شراء',
      'بيع',
      'تخزين',
      'تصنيع',
    ]);
  });

  test('tryParse ignores tatweel and surrounding spaces', () {
    expect(InvoiceAction.tryParse('بي\u0640ع'), InvoiceAction.sale);
    expect(InvoiceAction.tryParse('  شراء '), InvoiceAction.purchase);
    expect(InvoiceAction.tryParse('تخزين'), InvoiceAction.storage);
  });

  test('tryParse returns null for unknown, empty or missing values', () {
    expect(InvoiceAction.tryParse('other'), isNull);
    expect(InvoiceAction.tryParse(''), isNull);
    expect(InvoiceAction.tryParse(null), isNull);
  });
  test('InvoiceActionL10n constants match the enum', () {
    expect(InvoiceActionL10n.purchase, InvoiceAction.purchase.storedValue);
    expect(InvoiceActionL10n.sale, InvoiceAction.sale.storedValue);
    expect(InvoiceActionL10n.storage, InvoiceAction.storage.storedValue);
    expect(
      InvoiceActionL10n.manufacture,
      InvoiceAction.manufacture.storedValue,
    );
  });
}
