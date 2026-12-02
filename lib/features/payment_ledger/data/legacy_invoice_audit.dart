import 'package:arqamy/core/helpers/invoice_action.dart';
import 'package:arqamy/core/helpers/money.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/data/models/product_model.dart';
import 'package:intl/intl.dart';

/// Shared, deterministic product-weight arithmetic for audit and preflight.
class LegacyInvoiceProductMath {
  const LegacyInvoiceProductMath._();

  static const double maximumMeasurementKg = 1000000000000.0;
  static final BigInt maximumNetWeightHundredths = BigInt.from(100000000000000);
  static const double _doublePrecisionEpsilon = 1.1102230246251565e-16;

  /// Converts a kg measurement to integer hundredths without changing it.
  /// Null means non-finite, out of range, or more precise than 0.01 kg.
  static BigInt? measurementHundredths(double value) {
    if (!value.isFinite || value >= maximumMeasurementKg) return null;
    final scaled = value * 100;
    final rounded = scaled.round();
    final tolerance = value.abs() * 100 * _doublePrecisionEpsilon;
    if ((scaled - rounded).abs() > (tolerance > 1e-7 ? tolerance : 1e-7)) {
      return null;
    }
    return BigInt.from(rounded);
  }

  /// Calculates net kg exactly in integer hundredths; null means either
  /// measurement cannot be represented under the accepted 0.01 kg contract.
  static BigInt? netWeightHundredths({
    required double weight,
    required double packageWeight,
    required int numberPackage,
  }) {
    final weightValue = measurementHundredths(weight);
    final packageValue = measurementHundredths(packageWeight);
    if (weightValue == null || packageValue == null) return null;
    return weightValue - packageValue * BigInt.from(numberPackage);
  }

  static double? netWeightKg({
    required double weight,
    required double packageWeight,
    required int numberPackage,
  }) {
    final value = netWeightHundredths(
      weight: weight,
      packageWeight: packageWeight,
      numberPackage: numberPackage,
    );
    return value == null ? null : value.toDouble() / 100;
  }
}

/// Strict validation for the date and time formats written by the app.
/// Parsing is read-only: callers retain the original strings and no timezone
/// or instant is inferred from these date/time-only values.
class LegacyInvoiceDateTimeValidation {
  const LegacyInvoiceDateTimeValidation._();

  static bool isValidDate(String value) {
    if (_parsesStrictly(value, DateFormat('yyyy-MM-dd', 'en'))) return true;
    for (final locale in const ['en', 'ar']) {
      if (_parsesStrictly(value, DateFormat.yMMMd(locale))) return true;
    }
    return false;
  }

  static bool isValidTime(String value) {
    for (final locale in const ['en', 'ar']) {
      if (_parsesStrictly(value, DateFormat.Hm(locale))) return true;
    }
    return false;
  }

  static bool _parsesStrictly(String value, DateFormat format) {
    try {
      format.parseStrict(value);
      return true;
    } on FormatException {
      return false;
    }
  }
}

/// Things worth a human look before a legacy invoice is imported into the
/// ledger (Decisions 29 and 40). Nothing here is fixed automatically.
enum LegacyInvoiceIssue {
  duplicateInvoiceId,
  duplicateInvoiceSerial,
  blankInvoiceId,
  blankInvoiceSerial,
  blankCustomerName,
  blankProductName,
  unknownAction,
  noCustomerId,
  noProducts,
  amountOutOfRange,
  moreThanTwoDecimals,
  negativePaid,
  negativeTotal,
  zeroTotal,
  overpaid,
  restDiffersFromTotalMinusPaid,
  totalDiffersFromLines,
  negativeProductWeight,
  negativeProductPackageWeight,
  negativeProductPackageCount,
  negativeProductPrice,
  productPriceOutOfRange,
  productPriceMoreThanTwoDecimals,
  productWeightOutOfRange,
  productWeightMoreThanTwoDecimals,
  productPackageWeightOutOfRange,
  productPackageWeightMoreThanTwoDecimals,
  productNetWeightOutOfRange,
  negativeProductNetWeight,
  zeroProductNetWeight,
  negativeProductLineTotal,
  zeroProductLineTotal,
  invalidInvoiceDate,
  invalidInvoiceTime,
}

enum LegacyInvoiceProductField {
  weight,
  packageWeight,
  numberPackage,
  price,
  calculatedNetWeight,
  calculatedLineTotal,
}

/// A product-line finding with its zero-based source line index and field.
class LegacyInvoiceProductIssueDetail {
  const LegacyInvoiceProductIssueDetail({
    required this.issue,
    required this.productIndex,
    required this.field,
  });

  final LegacyInvoiceIssue issue;
  final int productIndex;
  final LegacyInvoiceProductField field;
}

class LegacyInvoiceFinding {
  const LegacyInvoiceFinding({
    required this.invoiceId,
    required this.serial,
    required this.issues,
  });

  final String invoiceId;
  final String serial;
  final List<LegacyInvoiceIssue> issues;
}

class LegacyInvoiceAuditReport {
  const LegacyInvoiceAuditReport({
    required this.invoiceCount,
    required this.findings,
  });

  final int invoiceCount;

  /// Only invoices with at least one issue.
  final List<LegacyInvoiceFinding> findings;

  int get cleanCount => invoiceCount - findings.length;

  Map<LegacyInvoiceIssue, int> get countsByIssue {
    final counts = <LegacyInvoiceIssue, int>{};
    for (final finding in findings) {
      for (final issue in finding.issues) {
        counts[issue] = (counts[issue] ?? 0) + 1;
      }
    }
    return counts;
  }

  List<LegacyInvoiceFinding> findingsFor(LegacyInvoiceIssue issue) => [
    for (final finding in findings)
      if (finding.issues.contains(issue)) finding,
  ];
}

/// Read-only readiness check of saved invoices before a ledger import.
class LegacyInvoiceAudit {
  const LegacyInvoiceAudit._();

  static LegacyInvoiceAuditReport run(Iterable<Invoice> invoices) {
    final list = invoices.toList();
    final idCounts = <String, int>{};
    for (final invoice in list) {
      idCounts[invoice.id] = (idCounts[invoice.id] ?? 0) + 1;
    }

    final findings = <LegacyInvoiceFinding>[];
    for (final invoice in list) {
      final issues = _issuesOf(invoice, duplicate: idCounts[invoice.id]! > 1);
      if (issues.isEmpty) continue;
      findings.add(
        LegacyInvoiceFinding(
          invoiceId: invoice.id,
          serial: invoice.invoiceSerial,
          issues: List.unmodifiable(issues),
        ),
      );
    }
    return LegacyInvoiceAuditReport(
      invoiceCount: list.length,
      findings: List.unmodifiable(findings),
    );
  }

  static List<LegacyInvoiceIssue> _issuesOf(
    Invoice invoice, {
    required bool duplicate,
  }) {
    final issues = <LegacyInvoiceIssue>[];
    if (duplicate) issues.add(LegacyInvoiceIssue.duplicateInvoiceId);
    if (!InvoiceAction.isSupportedForLegacyMigration(invoice.invoiceAction)) {
      issues.add(LegacyInvoiceIssue.unknownAction);
    }
    if (invoice.customerId == null) issues.add(LegacyInvoiceIssue.noCustomerId);
    if (!LegacyInvoiceDateTimeValidation.isValidDate(invoice.formattedDate)) {
      issues.add(LegacyInvoiceIssue.invalidInvoiceDate);
    }
    if (!LegacyInvoiceDateTimeValidation.isValidTime(invoice.formattedTime)) {
      issues.add(LegacyInvoiceIssue.invalidInvoiceTime);
    }
    if (invoice.products.isEmpty) issues.add(LegacyInvoiceIssue.noProducts);

    final total = Money.tryFromDouble(invoice.totalCost);
    final paid = Money.tryFromDouble(invoice.paid);
    final rest = Money.tryFromDouble(invoice.rest);
    final lineTotals = [
      for (final product in invoice.products) _lineTotalForProduct(product),
    ];
    if (total == null ||
        paid == null ||
        rest == null ||
        lineTotals.contains(null)) {
      issues.add(LegacyInvoiceIssue.amountOutOfRange);
      return issues;
    }

    if (_hasExtraDecimals(invoice.totalCost) ||
        _hasExtraDecimals(invoice.paid) ||
        _hasExtraDecimals(invoice.rest)) {
      issues.add(LegacyInvoiceIssue.moreThanTwoDecimals);
    }
    if (paid.isNegative) issues.add(LegacyInvoiceIssue.negativePaid);
    if (total.isNegative) issues.add(LegacyInvoiceIssue.negativeTotal);
    if (total.isZero) issues.add(LegacyInvoiceIssue.zeroTotal);
    if (paid.compareTo(total.abs()) > 0) {
      issues.add(LegacyInvoiceIssue.overpaid);
    }
    if (rest != total.abs() - paid) {
      issues.add(LegacyInvoiceIssue.restDiffersFromTotalMinusPaid);
    }
    if (Money.sum(lineTotals.whereType<Money>()) != total) {
      issues.add(LegacyInvoiceIssue.totalDiffersFromLines);
    }
    return issues;
  }

  static Money? _lineTotalForProduct(Product product) {
    final netWeight = LegacyInvoiceProductMath.netWeightKg(
      weight: product.weight,
      packageWeight: product.packageWeight,
      numberPackage: product.numberPackage,
    );
    if (netWeight == null) return null;
    return Money.tryFromDouble(netWeight * product.price);
  }

  /// True when the stored number has more precision than 0.01 beyond
  /// floating-point noise.
  static bool _hasExtraDecimals(double value) =>
      (Money.fromDouble(value).toDouble() - value).abs() > 1e-9;
}
