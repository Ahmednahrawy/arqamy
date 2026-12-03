import 'package:arqamy/core/services/legacy_invoice_party_resolution_planner.dart';
import 'package:arqamy/core/services/legacy_invoice_preflight_service.dart';
import 'package:arqamy/core/services/legacy_invoice_source_occurrence_identity.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/data/models/product_model.dart';
import 'package:arqamy/features/payment_ledger/data/ledger_foundation.dart';
import 'package:arqamy/features/payment_ledger/data/legacy_invoice_audit.dart';
import 'package:arqamy/features/payment_ledger/data/legacy_invoice_occurrence_import_planner.dart';
import 'package:flutter_test/flutter_test.dart';

const _snapshotHash =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _currency = LedgerCurrency(
  code: 'EGP',
  minorUnitScale: 2,
  displayName: 'Egyptian pound',
);

Invoice _invoice({
  String id = 'legacy-id',
  List<Product>? products,
}) => Invoice(
  id: id,
  customerName: 'Customer',
  products:
      products ??
      [
        Product(
          name: 'Product',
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
  invoiceSerial: 'S-$id',
  customerId: 'party-1',
);

LegacyInvoicePreflightOccurrence _occurrence(
  int index, {
  String id = 'legacy-id',
  LegacyInvoicePreflightClassification classification =
      LegacyInvoicePreflightClassification.ready,
  List<LegacyInvoiceIssue> issues = const [],
  List<LegacyInvoiceIssue> nonBlockingIssues = const [],
  List<Product>? products,
  String? rawJson,
}) {
  final invoice = _invoice(id: id, products: products);
  final productFragments = [
    for (var productIndex = 0;
        productIndex < invoice.products.length;
        productIndex++)
      () {
        final product = invoice.products[productIndex];
        return '{"name" : "${product.name}", "weight" : ${product.weight.toStringAsFixed(2)}, "packageWeight" : ${product.packageWeight.toStringAsFixed(2)}, "numberPackage" : ${product.numberPackage}, "price" : ${product.price.toStringAsFixed(1)}, "legacyLineIndex" : $productIndex, "legacyExtra" : {"keep" : true}}';
      }(),
  ];
  final raw = rawJson ??
      '{"id":"$id","customerName":"Customer","products":[${productFragments.join(',')}],"totalCost":50,"paid":20,"rest":30,"formattedDate":"Nov 21, 2026","formattedTime":"10:30","invoiceAction":"بيع","invoiceSerial":"S-$id","customerId":"party-1","sourceIndex":$index,"unknownField":"preserve-me"}';
  return LegacyInvoicePreflightOccurrence(
    sourceIndex: index,
    sourceOccurrenceIdentity: LegacyInvoiceSourceOccurrenceIdentity.create(
      snapshotSha256: _snapshotHash,
      sourceIndex: index,
      rawJson: raw,
    ),
    classification: classification,
    invoiceId: id,
    serial: 'S-$id',
    issues: issues,
    malformedReasons: const [],
    rawJson: raw,
    invoice: invoice,
    nonBlockingIssues: nonBlockingIssues,
  );
}

LegacyInvoicePreflightReport _preflight(
  List<LegacyInvoicePreflightOccurrence> occurrences,
) => LegacyInvoicePreflightReport(
  snapshotSha256: _snapshotHash,
  sourceExists: true,
  occurrences: occurrences,
);

LegacyPartyResolutionReport _resolutions(
  List<LegacyInvoicePreflightOccurrence> occurrences, {
  LegacyPartyResolutionStatus status =
      LegacyPartyResolutionStatus.resolvedByExistingId,
}) => LegacyPartyResolutionReport(
  snapshotSha256: _snapshotHash,
  resolutions: [
    for (final occurrence in occurrences)
      LegacyPartyOccurrenceResolution(
        sourceOccurrenceKey: occurrence.sourceOccurrenceIdentity.key,
        sourceIndex: occurrence.sourceIndex,
        invoiceId: occurrence.invoiceId,
        status: status,
        expectedRole: LedgerPartyRole.customer,
        partyId: status == LegacyPartyResolutionStatus.resolvedByExistingId
            ? 'party-1'
            : null,
        partyDisplayName:
            status == LegacyPartyResolutionStatus.resolvedByExistingId
            ? 'Customer'
            : null,
      ),
  ],
);

void main() {
  test('keeps duplicate legacy IDs as separate ready source occurrences', () {
    final occurrences = [_occurrence(0), _occurrence(1)];
    final plan = LegacyInvoiceOccurrenceImportPlanner(currency: _currency).plan(
      preflight: _preflight(occurrences),
      partyResolutions: _resolutions(occurrences),
    );

    expect(plan.ready, hasLength(2));
    expect(plan.held, isEmpty);
    expect(
      plan.ready.map((item) => item.sourceOccurrenceKey).toSet(),
      hasLength(2),
    );
    expect(
      plan.ready.map((item) => item.draft!.legacyRecordKey).toSet(),
      hasLength(2),
    );
    expect(plan.ready.map((item) => item.legacyInvoiceId), [
      'legacy-id',
      'legacy-id',
    ]);
  });

  test(
    'retains occurrence identity, processing versions and exact raw JSON',
    () {
      final occurrence = _occurrence(4);
      final plan =
          LegacyInvoiceOccurrenceImportPlanner(
            currency: _currency,
            versions: const LegacyInvoiceImportContractVersions(
              migrationVersion: 2,
              preflightVersion: 3,
              mappingContractVersion: 4,
            ),
          ).plan(
            preflight: _preflight([occurrence]),
            partyResolutions: _resolutions([occurrence]),
          );

      final item = plan.ready.single;
      expect(item.sourceIndex, 4);
      expect(item.snapshotSha256, _snapshotHash);
      expect(
        item.recordSha256,
        occurrence.sourceOccurrenceIdentity.recordSha256,
      );
      expect(item.occurrenceIdentityVersion, 1);
      expect(item.migrationVersion, 2);
      expect(item.preflightVersion, 3);
      expect(item.mappingContractVersion, 4);
      expect(item.rawJson, contains('"unknownField":"preserve-me"'));
      expect(item.draft!.sourceJson, item.rawJson);
      expect(item.draft!.legacyRecordKey, item.sourceOccurrenceKey);
      expect(item.draft!.sourceJson, isNot(contains('saved_invoices/')));
    },
  );

  test(
    'preserves exact product JSON, unknown fields, numeric spelling and order',
    () {
      final products = [
        Product(
          name: 'First',
          weight: 10,
          packageWeight: 0,
          numberPackage: 0,
          price: 5,
        ),
        Product(
          name: 'Second',
          weight: 2.5,
          packageWeight: 0.5,
          numberPackage: 1,
          price: 7.25,
        ),
      ];
      final occurrence = _occurrence(2, products: products);
      final plan = LegacyInvoiceOccurrenceImportPlanner(currency: _currency)
          .plan(
            preflight: _preflight([occurrence]),
            partyResolutions: _resolutions([occurrence]),
          );
      final lines = plan.ready.single.draft!.lines;

      expect(lines.map((line) => line.productName), ['First', 'Second']);
      expect(lines.map((line) => line.lineIndex), [0, 1]);
      expect(lines[0].sourceJson, contains('"weight" : 10.00'));
      expect(lines[0].sourceJson, contains('"price" : 5.0'));
      expect(lines[0].sourceJson, contains('"legacyExtra" : {"keep" : true}'));
      expect(
        (jsonDecode(lines[0].sourceJson!) as Map)['legacyLineIndex'],
        0,
      );
      expect(
        (jsonDecode(lines[1].sourceJson!) as Map)['legacyLineIndex'],
        1,
      );
    },
  );

  test('rejects malformed, missing, or model-mismatched raw product fragments', () {
    final invoice = _invoice();
    final rawVariants = [
      '{"id":"legacy-id","products":[{broken}]}',
      '{"id":"legacy-id","products":[]}',
      '{"id":"legacy-id","products":[{"name":"Different","weight":10,"packageWeight":0,"numberPackage":0,"price":5}]}',
    ];

    for (final raw in rawVariants) {
      final occurrence = _occurrence(0, rawJson: raw);
      expect(
        () => LegacyInvoiceOccurrenceImportPlanner(currency: _currency).plan(
          preflight: _preflight([occurrence]),
          partyResolutions: _resolutions([occurrence]),
        ),
        throwsArgumentError,
      );
    }
    expect(invoice.products, hasLength(1));
  });

  test('holds a preflight occurrence and preserves its findings', () {
    final occurrence = _occurrence(
      0,
      classification: LegacyInvoicePreflightClassification.needsReview,
      issues: [LegacyInvoiceIssue.overpaid],
      nonBlockingIssues: [LegacyInvoiceIssue.duplicateInvoiceId],
    );
    final plan = LegacyInvoiceOccurrenceImportPlanner(currency: _currency).plan(
      preflight: _preflight([occurrence]),
      partyResolutions: _resolutions([occurrence]),
    );

    expect(plan.ready, isEmpty);
    expect(plan.held, hasLength(1));
    expect(plan.held.single.draft, isNull);
    expect(plan.held.single.preflightIssues, [LegacyInvoiceIssue.overpaid]);
    expect(plan.held.single.nonBlockingIssues, [
      LegacyInvoiceIssue.duplicateInvoiceId,
    ]);
    expect(plan.held.single.holdReasons, contains('preflight:needsReview'));
  });

  test('holds an occurrence without a resolved party decision', () {
    final occurrence = _occurrence(0);
    final plan = LegacyInvoiceOccurrenceImportPlanner(currency: _currency).plan(
      preflight: _preflight([occurrence]),
      partyResolutions: _resolutions([
        occurrence,
      ], status: LegacyPartyResolutionStatus.missingParty),
    );

    expect(plan.ready, isEmpty);
    expect(
      plan.held.single.holdReasons,
      contains('partyResolution:missingParty'),
    );
    expect(plan.held.single.draft, isNull);
  });

  test('rejects party decisions from a different occurrence order', () {
    final occurrences = [_occurrence(0), _occurrence(1)];
    final resolutions = _resolutions(occurrences);
    final reversed = LegacyPartyResolutionReport(
      snapshotSha256: _snapshotHash,
      resolutions: resolutions.resolutions.reversed.toList(),
    );

    expect(
      () => LegacyInvoiceOccurrenceImportPlanner(
        currency: _currency,
      ).plan(preflight: _preflight(occurrences), partyResolutions: reversed),
      throwsArgumentError,
    );
  });

  test('rejects party decisions from a different snapshot', () {
    final occurrence = _occurrence(0);
    final resolutions = LegacyPartyResolutionReport(
      snapshotSha256:
          'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      resolutions: _resolutions([occurrence]).resolutions,
    );

    expect(
      () => LegacyInvoiceOccurrenceImportPlanner(currency: _currency).plan(
        preflight: _preflight([occurrence]),
        partyResolutions: resolutions,
      ),
      throwsArgumentError,
    );
  });
}
