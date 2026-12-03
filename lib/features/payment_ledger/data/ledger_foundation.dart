import 'dart:convert';

import 'package:arqamy/features/orderscreen/data/models/invoice.dart' as legacy;
import 'package:arqamy/core/helpers/invoice_action.dart';
import 'package:uuid/uuid.dart';

enum LedgerPartyRole { customer, supplier }

enum LedgerInvoiceAction { sale, purchase, storage, unknown }

class LedgerCurrency {
  const LedgerCurrency({
    required this.code,
    required this.minorUnitScale,
    required this.displayName,
  });

  final String code;
  final int minorUnitScale;
  final String displayName;
}

class LedgerParty {
  const LedgerParty({required this.id, required this.displayName});

  final String id;
  final String displayName;
}

class LedgerFinancialAccount {
  const LedgerFinancialAccount({
    required this.id,
    required this.partyId,
    required this.role,
    required this.currencyCode,
  });

  final String id;
  final String partyId;
  final LedgerPartyRole role;
  final String currencyCode;
}

class LedgerInvoiceLineDraft {
  const LedgerInvoiceLineDraft({
    required this.id,
    required this.lineIndex,
    required this.productName,
    this.quantityDecimal,
    this.packageWeightDecimal,
    this.packageCount,
    this.unitPriceDecimal,
    this.lineTotalMinor,
    this.currencyCode,
    this.sourceJson,
  });

  final String id;
  final int lineIndex;
  final String productName;
  final String? quantityDecimal;
  final String? packageWeightDecimal;
  final int? packageCount;
  final String? unitPriceDecimal;
  final int? lineTotalMinor;
  final String? currencyCode;
  final String? sourceJson;
}

class LedgerInvoiceDraft {
  const LedgerInvoiceDraft({
    required this.id,
    required this.serial,
    required this.action,
    required this.lines,
    this.legacyRecordKey,
    this.legacyInvoiceId,
    this.sourceJson,
    this.partyId,
    this.partyRole,
    this.financialAccountId,
    this.currencyCode,
    this.legacyAction,
    this.totalMinor,
    this.legacyTotalValue,
    this.legacyPaidValue,
    this.legacyRemainingValue,
    this.issuedAt,
  });

  final String id;
  final String serial;
  final String? legacyRecordKey;
  final String? legacyInvoiceId;
  final String? sourceJson;
  final String? partyId;
  final LedgerPartyRole? partyRole;
  final String? financialAccountId;
  final String? currencyCode;
  final LedgerInvoiceAction action;
  final String? legacyAction;
  final int? totalMinor;
  final String? legacyTotalValue;
  final String? legacyPaidValue;
  final String? legacyRemainingValue;
  final DateTime? issuedAt;
  final List<LedgerInvoiceLineDraft> lines;

  /// The same draft attached to a financial account.
  LedgerInvoiceDraft withFinancialAccount(String financialAccountId) {
    return LedgerInvoiceDraft(
      id: id,
      serial: serial,
      action: action,
      lines: lines,
      legacyRecordKey: legacyRecordKey,
      legacyInvoiceId: legacyInvoiceId,
      sourceJson: sourceJson,
      partyId: partyId,
      partyRole: partyRole,
      financialAccountId: financialAccountId,
      currencyCode: currencyCode,
      legacyAction: legacyAction,
      totalMinor: totalMinor,
      legacyTotalValue: legacyTotalValue,
      legacyPaidValue: legacyPaidValue,
      legacyRemainingValue: legacyRemainingValue,
      issuedAt: issuedAt,
    );
  }


}

class LedgerInvoiceMapper {
  const LedgerInvoiceMapper({Uuid uuid = const Uuid()}) : _uuid = uuid;

  final Uuid _uuid;

  /// Creates an in-memory ledger draft; it does not persist or migrate data.
  ///
  /// When [rawInvoiceJson] is supplied, it is authoritative source evidence:
  /// each product line retains its exact JSON fragment, including unknown
  /// fields and original number formatting. The fragments are checked against
  /// the already-preflighted model before a draft is created.
  ///
  /// Without [rawInvoiceJson], this remains the compatibility mapper and
  /// serializes the decoded model. Legacy amounts stay in decimal text fields
  /// and are not converted to minor units without an explicitly resolved
  /// currency.
  LedgerInvoiceDraft fromExistingInvoice(
    legacy.Invoice invoice, {
    required String sourceRecordKey,
    String? rawInvoiceJson,
  }) {
    if (sourceRecordKey.trim().isEmpty) {
      throw ArgumentError.value(
        sourceRecordKey,
        'sourceRecordKey',
        'Must identify a specific legacy collection occurrence.',
      );
    }

    final rawProductFragments = rawInvoiceJson == null
        ? null
        : _extractAndValidateProductFragments(rawInvoiceJson, invoice);

    final legacyAction = invoice.invoiceAction;
    final action = switch (InvoiceAction.tryParse(legacyAction)) {
      InvoiceAction.sale => LedgerInvoiceAction.sale,
      InvoiceAction.purchase => LedgerInvoiceAction.purchase,
      InvoiceAction.storage => LedgerInvoiceAction.storage,
      InvoiceAction.manufacture => LedgerInvoiceAction.unknown,
      null => LedgerInvoiceAction.unknown,
    };

    return LedgerInvoiceDraft(
      id: _uuid.v4(),
      serial: invoice.invoiceSerial,
      legacyRecordKey: sourceRecordKey,
      legacyInvoiceId: invoice.id,
      sourceJson: rawInvoiceJson ?? jsonEncode(invoice.toJson()),
      action: action,
      legacyAction: legacyAction,
      legacyTotalValue: invoice.totalCost.toString(),
      legacyPaidValue: invoice.paid.toString(),
      legacyRemainingValue: invoice.rest.toString(),
      lines: [
        for (var index = 0; index < invoice.products.length; index++)
          _mapLine(invoice, index, rawProductFragments?[index]),
      ],
    );
  }

  LedgerInvoiceLineDraft _mapLine(
    legacy.Invoice invoice,
    int index,
    String? rawSourceJson,
  ) {
    final product = invoice.products[index];
    return LedgerInvoiceLineDraft(
      id: _uuid.v4(),
      lineIndex: index,
      productName: product.name,
      quantityDecimal: product.weight.toString(),
      packageWeightDecimal: product.packageWeight.toString(),
      packageCount: product.numberPackage,
      unitPriceDecimal: product.price.toString(),
      sourceJson:
          rawSourceJson ??
          jsonEncode({
            'name': product.name,
            'weight': product.weight,
            'packageWeight': product.packageWeight,
            'numberPackage': product.numberPackage,
            'price': product.price,
          }),
    );
  }

  List<String> _extractAndValidateProductFragments(
    String rawInvoiceJson,
    legacy.Invoice invoice,
  ) {
    late final Object? decoded;
    try {
      decoded = jsonDecode(rawInvoiceJson);
    } on FormatException {
      throw ArgumentError('Raw invoice source is not valid JSON.');
    }
    if (decoded is! Map || decoded['products'] is! List) {
      throw ArgumentError('Raw invoice source must contain a products array.');
    }

    final productsStart = _findTopLevelFieldValueStart(
      rawInvoiceJson,
      'products',
    );
    if (productsStart < 0 || rawInvoiceJson[productsStart] != '[') {
      throw ArgumentError('Raw invoice source is missing its products array.');
    }

    final fragments = _arrayElementFragments(rawInvoiceJson, productsStart);
    final decodedProducts = decoded['products'] as List;
    if (fragments.length != invoice.products.length ||
        decodedProducts.length != invoice.products.length) {
      throw ArgumentError(
        'Raw product fragment count does not match the preflighted invoice.',
      );
    }

    for (var index = 0; index < fragments.length; index++) {
      final rawProduct = decodedProducts[index];
      final expected = invoice.products[index];
      if (rawProduct is! Map ||
          rawProduct['name'] != expected.name ||
          rawProduct['weight'] is! num ||
          !(rawProduct['weight'] as num).isFinite ||
          (rawProduct['weight'] as num).toDouble() != expected.weight ||
          rawProduct['packageWeight'] is! num ||
          !(rawProduct['packageWeight'] as num).isFinite ||
          (rawProduct['packageWeight'] as num).toDouble() !=
              expected.packageWeight ||
          rawProduct['numberPackage'] is! int ||
          rawProduct['numberPackage'] != expected.numberPackage ||
          rawProduct['price'] is! num ||
          !(rawProduct['price'] as num).isFinite ||
          (rawProduct['price'] as num).toDouble() != expected.price) {
        throw ArgumentError(
          'Raw product fragment at index $index does not match the preflighted model.',
        );
      }
    }

    return List.unmodifiable(fragments);
  }

  int _findTopLevelFieldValueStart(String raw, String fieldName) {
    var index = _skipWhitespace(raw, 0);
    if (index >= raw.length || raw[index] != '{') return -1;
    index++;

    while (index < raw.length) {
      index = _skipWhitespace(raw, index);
      if (index >= raw.length || raw[index] == '}') return -1;
      if (raw[index] != '"') return -1;

      final keyEnd = _scanStringEnd(raw, index);
      final key = jsonDecode(raw.substring(index, keyEnd));
      index = _skipWhitespace(raw, keyEnd);
      if (index >= raw.length || raw[index] != ':') return -1;
      final valueStart = _skipWhitespace(raw, index + 1);
      final valueEnd = _scanValueEnd(raw, valueStart);
      if (key == fieldName) return valueStart;

      index = _skipWhitespace(raw, valueEnd);
      if (index < raw.length && raw[index] == ',') {
        index++;
      } else {
        return -1;
      }
    }
    return -1;
  }

  List<String> _arrayElementFragments(String raw, int arrayStart) {
    final arrayEnd = _scanCompositeEnd(raw, arrayStart);
    if (arrayEnd < 0) {
      throw ArgumentError('Raw products array is malformed.');
    }

    final fragments = <String>[];
    var index = arrayStart + 1;
    while (index < arrayEnd - 1) {
      index = _skipWhitespace(raw, index);
      if (index >= arrayEnd - 1) break;

      final valueEnd = _scanValueEnd(raw, index);
      var fragmentEnd = valueEnd;
      while (fragmentEnd > index &&
          _isWhitespace(raw.codeUnitAt(fragmentEnd - 1))) {
        fragmentEnd--;
      }
      if (fragmentEnd <= index) {
        throw ArgumentError('Raw product fragment is empty.');
      }
      fragments.add(raw.substring(index, fragmentEnd));

      index = _skipWhitespace(raw, valueEnd);
      if (index < arrayEnd - 1 && raw[index] == ',') {
        index++;
      } else if (index < arrayEnd - 1) {
        throw ArgumentError('Raw products array has invalid separators.');
      }
    }
    return fragments;
  }

  int _scanValueEnd(String raw, int start) {
    if (start >= raw.length) {
      throw ArgumentError('Unexpected end of raw JSON.');
    }
    if (raw[start] == '"') return _scanStringEnd(raw, start);
    if (raw[start] == '{' || raw[start] == '[') {
      final end = _scanCompositeEnd(raw, start);
      if (end < 0) throw ArgumentError('Raw JSON value is malformed.');
      return end;
    }

    var index = start;
    while (index < raw.length &&
        raw[index] != ',' &&
        raw[index] != ']' &&
        raw[index] != '}' &&
        !_isWhitespace(raw.codeUnitAt(index))) {
      index++;
    }
    return index;
  }

  int _scanStringEnd(String raw, int start) {
    var index = start + 1;
    var escaped = false;
    while (index < raw.length) {
      final character = raw[index];
      if (escaped) {
        escaped = false;
      } else if (character.codeUnitAt(0) == 0x5C) {
        escaped = true;
      } else if (character == '"') {
        return index + 1;
      }
      index++;
    }
    throw ArgumentError('Raw JSON string is unterminated.');
  }

  int _scanCompositeEnd(String raw, int start) {
    final stack = <String>[];
    var inString = false;
    var escaped = false;
    for (var index = start; index < raw.length; index++) {
      final character = raw[index];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (character.codeUnitAt(0) == 0x5C) {
          escaped = true;
        } else if (character == '"') {
          inString = false;
        }
        continue;
      }

      if (character == '"') {
        inString = true;
      } else if (character == '{' || character == '[') {
        stack.add(character);
      } else if (character == '}' || character == ']') {
        if (stack.isEmpty) return -1;
        final opening = stack.removeLast();
        if ((opening == '{' && character != '}') ||
            (opening == '[' && character != ']')) {
          return -1;
        }
        if (stack.isEmpty) return index + 1;
      }
    }
    return -1;
  }

  int _skipWhitespace(String raw, int start) {
    var index = start;
    while (index < raw.length && _isWhitespace(raw.codeUnitAt(index))) {
      index++;
    }
    return index;
  }

  bool _isWhitespace(int codeUnit) =>
      codeUnit == 0x20 ||
      codeUnit == 0x0A ||
      codeUnit == 0x0D ||
      codeUnit == 0x09;
}
