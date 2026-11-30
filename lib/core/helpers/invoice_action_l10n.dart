import 'package:arqamy/core/helpers/invoice_action.dart';
import 'package:arqamy/generated/l10n.dart';

/// Maps the canonical (stored) invoice action values to localized labels.
///
/// The canonical values are persisted in the database and must never change;
/// only their presentation is localized.
class InvoiceActionL10n {
  const InvoiceActionL10n._();

  static const String purchase = 'شراء';
  static const String sale = 'بيع';
  static const String storage = 'تخزين';
  static const String manufacture = 'تصنيع';

  static const List<String> actions = [purchase, sale, storage, manufacture];

  /// Actions shown in the order screen. Manufacturing is opt-in from invoice
  /// settings, so it is omitted unless the user enabled it.
  static List<String> visibleActions({required bool showManufacture}) => [
    purchase,
    sale,
    storage,
    if (showManufacture) manufacture,
  ];

  static String? normalize(String? action) =>
      action?.replaceAll('\u0640', '').trim();

  static String label(String? action, S strings) {
    switch (normalize(action)) {
      case purchase:
        return labelFor(InvoiceAction.purchase, strings);
      case sale:
        return labelFor(InvoiceAction.sale, strings);
      case storage:
        return labelFor(InvoiceAction.storage, strings);
      case manufacture:
        return labelFor(InvoiceAction.manufacture, strings);
      default:
        return action ?? strings.unspecified;
    }
  }

  static String labelFor(InvoiceAction action, S strings) => switch (action) {
    InvoiceAction.purchase => strings.purchase,
    InvoiceAction.sale => strings.sale,
    InvoiceAction.storage => strings.storage,
    InvoiceAction.manufacture => strings.manufacture,
  };
}
