import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/services/legacy_invoice_preflight_service.dart';
import 'package:arqamy/core/services/legacy_invoice_snapshot_service.dart';
import 'package:arqamy/features/payment_ledger/data/legacy_invoice_audit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';

Map<String, Object?> _invoice({
  String id = 'invoice-1',
  String? serial,
  String customerName = 'عميل',
  String productName = 'قمح',
  double total = 50,
  double paid = 20,
  double rest = 30,
  String action = 'بيع',
  String formattedDate = 'Nov 25, 2026',
  String formattedTime = '10:30',
  List<Map<String, Object?>>? products,
}) => {
  'id': id,
  'customerName': customerName,
  'products':
      products ??
      [
        {
          'name': productName,
          'weight': 10,
          'packageWeight': 0,
          'numberPackage': 0,
          'price': 5,
        },
      ],
  'totalCost': total,
  'paid': paid,
  'rest': rest,
  'formattedDate': formattedDate,
  'formattedTime': formattedTime,
  'invoiceAction': action,
  'invoiceSerial': serial ?? 'S-$id',
  'customerId': 'customer-1',
};

void main() {
  setUpAll(initializeDateFormatting);
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'arqamy_legacy_preflight_test_',
    );
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  Future<LegacyInvoiceSnapshot> snapshotFor(Object? value) {
    final raw = value is String ? value : jsonEncode(value);
    return LegacyInvoiceSnapshotService(
      readSource: () async => raw,
      directory: directory,
      clock: () => DateTime.utc(2026, 11, 25),
    ).capture();
  }

  const service = LegacyInvoicePreflightService();

  test(
    'accepts English, Arabic, and ISO legacy date/time formats unchanged',
    () async {
      final arabicDate = DateFormat.yMMMd('ar').format(DateTime(2026, 10, 28));
      final arabicTime = DateFormat.Hm(
        'ar',
      ).format(DateTime(1970, 1, 1, 12, 34));
      final records = [
        _invoice(),
        _invoice(
          id: 'arabic',
          formattedDate: arabicDate,
          formattedTime: arabicTime,
        ),
        _invoice(
          id: 'iso',
          formattedDate: '2026-10-28',
          formattedTime: '08:00',
        ),
      ];
      final snapshot = await snapshotFor(records);

      final report = await service.inspect(snapshot);

      expect(report.count(LegacyInvoicePreflightClassification.ready), 3);
      for (var i = 0; i < records.length; i++) {
        expect(
          report.occurrences[i].invoice!.formattedDate,
          records[i]['formattedDate'],
        );
        expect(
          report.occurrences[i].invoice!.formattedTime,
          records[i]['formattedTime'],
        );
      }
    },
  );

  test(
    'holds invalid dates and times without changing their source strings',
    () async {
      final records = [
        _invoice(id: 'bad-date', formattedDate: 'Feb 30, 2026'),
        _invoice(id: 'bad-time', formattedTime: '24:01'),
        _invoice(
          id: 'both-bad',
          formattedDate: '2026-02-30',
          formattedTime: '12:60',
        ),
      ];
      final snapshot = await snapshotFor(records);

      final report = await service.inspect(snapshot);
      final dateIssue = report.occurrences[0];
      final timeIssue = report.occurrences[1];
      final bothIssues = report.occurrences[2];

      expect(
        dateIssue.classification,
        LegacyInvoicePreflightClassification.needsReview,
      );
      expect(dateIssue.issues, [LegacyInvoiceIssue.invalidInvoiceDate]);
      expect(
        timeIssue.classification,
        LegacyInvoicePreflightClassification.needsReview,
      );
      expect(timeIssue.issues, [LegacyInvoiceIssue.invalidInvoiceTime]);
      expect(
        bothIssues.issues,
        containsAll([
          LegacyInvoiceIssue.invalidInvoiceDate,
          LegacyInvoiceIssue.invalidInvoiceTime,
        ]),
      );
      for (var i = 0; i < records.length; i++) {
        expect(
          report.occurrences[i].invoice!.formattedDate,
          records[i]['formattedDate'],
        );
        expect(
          report.occurrences[i].invoice!.formattedTime,
          records[i]['formattedTime'],
        );
      }
    },
  );

  test(
    'classifies a structurally and financially valid invoice as ready',
    () async {
      final record = jsonEncode(_invoice()).replaceFirst('"id":', '"id" : ');
      final snapshot = await snapshotFor('[  $record  ]');

      final report = await service.inspect(snapshot);

      expect(report.isComplete, isTrue);
      expect(report.totalOccurrences, 1);
      expect(report.count(LegacyInvoicePreflightClassification.ready), 1);
      expect(report.occurrences.single.sourceIndex, 0);
      expect(
        report.occurrences.single.sourceOccurrenceIdentity.snapshotSha256,
        snapshot.sha256,
      );
      expect(
        report.occurrences.single.sourceOccurrenceIdentity.recordSha256,
        isNotEmpty,
      );
      expect(report.occurrences.single.invoice?.id, 'invoice-1');
      expect(report.occurrences.single.rawJson, record);
      expect(report.occurrences.single.issues, isEmpty);
    },
  );

  test(
    'isolates malformed records and continues inspecting other records',
    () async {
      final snapshot = await snapshotFor([
        _invoice(),
        {'id': 'broken', 'products': 'not-a-list'},
        'not-an-invoice-object',
      ]);

      final report = await service.inspect(snapshot);

      expect(report.isComplete, isTrue);
      expect(report.totalOccurrences, 3);
      expect(report.count(LegacyInvoicePreflightClassification.ready), 1);
      expect(
        report.count(LegacyInvoicePreflightClassification.malformedRecord),
        2,
      );
      expect(report.occurrences[1].sourceIndex, 1);
      expect(report.occurrences[1].invoiceId, 'broken');
      expect(report.occurrences[1].malformedReasons, isNotEmpty);
      expect(report.occurrences[2].sourceIndex, 2);
    },
  );

  test(
    'allows distinct source occurrences with duplicate invoice ids',
    () async {
      final snapshot = await snapshotFor([
        _invoice(id: 'duplicate'),
        _invoice(id: 'duplicate'),
        _invoice(id: 'unique'),
      ]);

      final report = await service.inspect(snapshot);

      expect(report.count(LegacyInvoicePreflightClassification.ready), 3);
      expect(
        report.count(LegacyInvoicePreflightClassification.duplicateIdentity),
        0,
      );

      final first = report.occurrences[0];
      final second = report.occurrences[1];

      expect(first.invoiceId, 'duplicate');
      expect(second.invoiceId, 'duplicate');
      expect(first.issues, isEmpty);
      expect(second.issues, isEmpty);
      expect(
        first.nonBlockingIssues,
        contains(LegacyInvoiceIssue.duplicateInvoiceId),
      );
      expect(
        second.nonBlockingIssues,
        contains(LegacyInvoiceIssue.duplicateInvoiceId),
      );
      expect(
        report.occurrences[2].nonBlockingIssues,
        isNot(contains(LegacyInvoiceIssue.duplicateInvoiceId)),
      );

      expect(
        first.sourceOccurrenceIdentity.key,
        isNot(second.sourceOccurrenceIdentity.key),
      );
      expect(
        first.sourceOccurrenceIdentity.recordSha256,
        second.sourceOccurrenceIdentity.recordSha256,
      );
    },
  );

  test(
    'reports duplicate invoice ids non-blockingly without masking other holds',
    () async {
      final snapshot = await snapshotFor([
        _invoice(id: 'SHARED-ID'),
        _invoice(
          id: 'SHARED-ID',
          total: 50,
          paid: 60,
          rest: -10,
        ),
        _invoice(id: 'UNIQUE-ID'),
      ]);

      final report = await service.inspect(snapshot);
      final first = report.occurrences[0];
      final second = report.occurrences[1];
      final third = report.occurrences[2];

      expect(first.classification, LegacyInvoicePreflightClassification.ready);
      expect(
        second.classification,
        LegacyInvoicePreflightClassification.needsReview,
      );
      expect(third.classification, LegacyInvoicePreflightClassification.ready);
      expect(
        first.nonBlockingIssues,
        contains(LegacyInvoiceIssue.duplicateInvoiceId),
      );
      expect(
        second.nonBlockingIssues,
        contains(LegacyInvoiceIssue.duplicateInvoiceId),
      );
      expect(
        third.nonBlockingIssues,
        isNot(contains(LegacyInvoiceIssue.duplicateInvoiceId)),
      );
      expect(first.issues, isEmpty);
      expect(second.issues, contains(LegacyInvoiceIssue.overpaid));
      expect(
        first.sourceOccurrenceIdentity.key,
        isNot(second.sourceOccurrenceIdentity.key),
      );
      expect(first.invoiceId, 'SHARED-ID');
      expect(second.invoiceId, 'SHARED-ID');
    },
  );

  test(
    'reports duplicate invoice serials without holding or merging occurrences',
    () async {
      final snapshot = await snapshotFor([
        _invoice(id: 'first', serial: 'SHARED-001'),
        _invoice(id: 'second', serial: 'SHARED-001'),
        _invoice(id: 'third', serial: 'UNIQUE-003'),
      ]);

      final report = await service.inspect(snapshot);
      final first = report.occurrences[0];
      final second = report.occurrences[1];
      final third = report.occurrences[2];

      expect(first.classification, LegacyInvoicePreflightClassification.ready);
      expect(second.classification, LegacyInvoicePreflightClassification.ready);
      expect(third.classification, LegacyInvoicePreflightClassification.ready);
      expect(first.serial, 'SHARED-001');
      expect(second.serial, 'SHARED-001');
      expect(first.issues, isEmpty);
      expect(second.issues, isEmpty);
      expect(
        first.nonBlockingIssues,
        contains(LegacyInvoiceIssue.duplicateInvoiceSerial),
      );
      expect(
        second.nonBlockingIssues,
        contains(LegacyInvoiceIssue.duplicateInvoiceSerial),
      );
      expect(third.nonBlockingIssues, isEmpty);
      expect(
        first.sourceOccurrenceIdentity.key,
        isNot(second.sourceOccurrenceIdentity.key),
      );
      expect(report.occurrences, hasLength(3));
    },
  );

  test(
    'duplicate serial finding does not mask an independent blocking issue',
    () async {
      final snapshot = await snapshotFor([
        _invoice(id: 'first', serial: 'SHARED-002'),
        _invoice(
          id: 'second',
          serial: 'SHARED-002',
          total: 50,
          paid: 60,
          rest: -10,
        ),
      ]);

      final report = await service.inspect(snapshot);
      final first = report.occurrences[0];
      final second = report.occurrences[1];

      expect(first.classification, LegacyInvoicePreflightClassification.ready);
      expect(
        second.classification,
        LegacyInvoicePreflightClassification.needsReview,
      );
      expect(
        first.nonBlockingIssues,
        contains(LegacyInvoiceIssue.duplicateInvoiceSerial),
      );
      expect(
        second.nonBlockingIssues,
        contains(LegacyInvoiceIssue.duplicateInvoiceSerial),
      );
      expect(second.issues, contains(LegacyInvoiceIssue.overpaid));
    },
  );

  test(
    'holds empty and whitespace-only required text fields for review',
    () async {
      final snapshot = await snapshotFor([
        _invoice(id: ''),
        _invoice(id: 'serial-blank', serial: '   '),
        _invoice(customerName: ''),
        _invoice(productName: ' \t '),
      ]);

      final report = await service.inspect(snapshot);

      expect(report.count(LegacyInvoicePreflightClassification.needsReview), 4);
      expect(report.count(LegacyInvoicePreflightClassification.ready), 0);
      expect(
        report.occurrences[0].issues,
        contains(LegacyInvoiceIssue.blankInvoiceId),
      );
      expect(
        report.occurrences[1].issues,
        contains(LegacyInvoiceIssue.blankInvoiceSerial),
      );
      expect(
        report.occurrences[2].issues,
        contains(LegacyInvoiceIssue.blankCustomerName),
      );
      expect(
        report.occurrences[3].issues,
        contains(LegacyInvoiceIssue.blankProductName),
      );

      // Detection must not normalize or replace the original values.
      expect(report.occurrences[0].invoice!.id, '');
      expect(report.occurrences[1].invoice!.invoiceSerial, '   ');
      expect(report.occurrences[2].invoice!.customerName, '');
      expect(report.occurrences[3].invoice!.products.single.name, ' \t ');
    },
  );

  test('reports all blank required text findings on one occurrence', () async {
    final snapshot = await snapshotFor([
      _invoice(id: ' ', serial: '', customerName: '  ', productName: ''),
    ]);

    final occurrence = (await service.inspect(snapshot)).occurrences.single;

    expect(
      occurrence.classification,
      LegacyInvoicePreflightClassification.needsReview,
    );
    expect(
      occurrence.issues,
      containsAll([
        LegacyInvoiceIssue.blankInvoiceId,
        LegacyInvoiceIssue.blankInvoiceSerial,
        LegacyInvoiceIssue.blankCustomerName,
        LegacyInvoiceIssue.blankProductName,
      ]),
    );
  });

  test(
    'classifies structurally valid records with audit findings for review',
    () async {
      final snapshot = await snapshotFor([
        _invoice(total: 50, paid: 60, rest: -10),
      ]);

      final report = await service.inspect(snapshot);

      expect(
        report.occurrences.single.classification,
        LegacyInvoicePreflightClassification.needsReview,
      );
      expect(
        report.occurrences.single.issues,
        contains(LegacyInvoiceIssue.overpaid),
      );
    },
  );

  test(
    'flags each negative product field and preserves its original value',
    () async {
      final snapshot = await snapshotFor([
        _invoice(
          products: [
            {
              'name': 'Line one',
              'weight': -1,
              'packageWeight': -2,
              'numberPackage': -3,
              'price': -4,
            },
            {
              'name': 'Line two',
              'weight': -5,
              'packageWeight': 0,
              'numberPackage': 2,
              'price': 6,
            },
          ],
        ),
      ]);

      final occurrence = (await service.inspect(snapshot)).occurrences.single;

      expect(
        occurrence.classification,
        LegacyInvoicePreflightClassification.needsReview,
      );
      expect(
        occurrence.issues,
        containsAll([
          LegacyInvoiceIssue.negativeProductWeight,
          LegacyInvoiceIssue.negativeProductPackageWeight,
          LegacyInvoiceIssue.negativeProductPackageCount,
          LegacyInvoiceIssue.negativeProductPrice,
          LegacyInvoiceIssue.negativeProductNetWeight,
          LegacyInvoiceIssue.negativeProductLineTotal,
        ]),
      );
      expect(
        occurrence.productIssueDetails
            .map((detail) => (detail.productIndex, detail.field))
            .toList(),
        [
          (0, LegacyInvoiceProductField.weight),
          (0, LegacyInvoiceProductField.packageWeight),
          (0, LegacyInvoiceProductField.numberPackage),
          (0, LegacyInvoiceProductField.price),
          (0, LegacyInvoiceProductField.calculatedNetWeight),
          (1, LegacyInvoiceProductField.weight),
          (1, LegacyInvoiceProductField.calculatedNetWeight),
          (1, LegacyInvoiceProductField.calculatedLineTotal),
        ],
      );
      expect(occurrence.invoice!.products[0].weight, -1);
      expect(occurrence.invoice!.products[0].packageWeight, -2);
      expect(occurrence.invoice!.products[0].numberPackage, -3);
      expect(occurrence.invoice!.products[0].price, -4);
      expect(occurrence.invoice!.products[1].weight, -5);
      expect(occurrence.invoice!.products[1].packageWeight, 0);
      expect(occurrence.invoice!.products[1].numberPackage, 2);
      expect(occurrence.invoice!.products[1].price, 6);
    },
  );

  test(
    'holds non-negative product prices outside Money range or precision',
    () async {
      final snapshot = await snapshotFor([
        _invoice(
          id: 'over-precision',
          total: 12.34,
          paid: 0,
          rest: 12.34,
          products: [
            {
              'name': 'Over-precision price',
              'weight': 10,
              'packageWeight': 0,
              'numberPackage': 0,
              'price': 1.234,
            },
          ],
        ),
        _invoice(
          id: 'out-of-range',
          total: 1000000000000,
          paid: 0,
          rest: 1000000000000,
          products: [
            {
              'name': 'Out-of-range price',
              'weight': 1,
              'packageWeight': 0,
              'numberPackage': 0,
              'price': 1000000000000,
            },
          ],
        ),
        _invoice(
          id: 'negative-price',
          total: 10,
          paid: 0,
          rest: 10,
          products: [
            {
              'name': 'Negative price',
              'weight': 1,
              'packageWeight': 0,
              'numberPackage': 0,
              'price': -1,
            },
          ],
        ),
      ]);

      final report = await service.inspect(snapshot);
      final overPrecision = report.occurrences[0];
      final outOfRange = report.occurrences[1];
      final negative = report.occurrences[2];

      expect(
        overPrecision.classification,
        LegacyInvoicePreflightClassification.needsReview,
      );
      expect(
        overPrecision.issues,
        contains(LegacyInvoiceIssue.productPriceMoreThanTwoDecimals),
      );
      expect(
        overPrecision.productIssueDetails,
        contains(
          isA<LegacyInvoiceProductIssueDetail>()
              .having((detail) => detail.productIndex, 'productIndex', 0)
              .having(
                (detail) => detail.field,
                'field',
                LegacyInvoiceProductField.price,
              )
              .having(
                (detail) => detail.issue,
                'issue',
                LegacyInvoiceIssue.productPriceMoreThanTwoDecimals,
              ),
        ),
      );
      expect(overPrecision.invoice!.products.single.price, 1.234);

      expect(
        outOfRange.issues,
        contains(LegacyInvoiceIssue.productPriceOutOfRange),
      );
      expect(
        outOfRange.productIssueDetails,
        contains(
          isA<LegacyInvoiceProductIssueDetail>()
              .having((detail) => detail.productIndex, 'productIndex', 0)
              .having(
                (detail) => detail.field,
                'field',
                LegacyInvoiceProductField.price,
              )
              .having(
                (detail) => detail.issue,
                'issue',
                LegacyInvoiceIssue.productPriceOutOfRange,
              ),
        ),
      );
      expect(outOfRange.invoice!.products.single.price, 1000000000000);

      expect(
        negative.issues,
        contains(LegacyInvoiceIssue.negativeProductPrice),
      );
      expect(
        negative.issues,
        isNot(contains(LegacyInvoiceIssue.productPriceOutOfRange)),
      );
      expect(
        negative.issues,
        isNot(contains(LegacyInvoiceIssue.productPriceMoreThanTwoDecimals)),
      );
      expect(negative.invoice!.products.single.price, -1);
    },
  );

  test(
    'leaves zero and positive product values ready for review purposes',
    () async {
      final snapshot = await snapshotFor([
        _invoice(
          total: 5,
          paid: 0,
          rest: 5,
          products: [
            {
              // Zero package values are acceptable while calculated values stay positive.
              'name': 'Line one',
              'weight': 1,
              'packageWeight': 0,
              'numberPackage': 0,
              'price': 1,
            },
            {
              'name': 'Line two',
              'weight': 7,
              'packageWeight': 2,
              'numberPackage': 3,
              'price': 4,
            },
          ],
        ),
      ]);

      final occurrence = (await service.inspect(snapshot)).occurrences.single;

      expect(
        occurrence.classification,
        LegacyInvoicePreflightClassification.ready,
      );
      expect(occurrence.productIssueDetails, isEmpty);
      expect(
        occurrence.issues,
        isNot(contains(LegacyInvoiceIssue.negativeProductWeight)),
      );
      expect(
        occurrence.issues,
        isNot(contains(LegacyInvoiceIssue.negativeProductPackageWeight)),
      );
      expect(
        occurrence.issues,
        isNot(contains(LegacyInvoiceIssue.negativeProductPackageCount)),
      );
      expect(
        occurrence.issues,
        isNot(contains(LegacyInvoiceIssue.negativeProductPrice)),
      );
    },
  );

  test(
    'holds negative and zero calculated net weights with line details',
    () async {
      final snapshot = await snapshotFor([
        _invoice(
          total: 0,
          paid: 0,
          rest: 0,
          products: [
            {
              'name': 'Negative net weight',
              'weight': 1,
              'packageWeight': 2,
              'numberPackage': 1,
              'price': 5,
            },
            {
              'name': 'Zero net weight',
              'weight': 2,
              'packageWeight': 1,
              'numberPackage': 2,
              'price': 5,
            },
            {
              'name': 'Positive net weight',
              'weight': 7,
              'packageWeight': 2,
              'numberPackage': 3,
              'price': 5,
            },
          ],
        ),
      ]);

      final occurrence = (await service.inspect(snapshot)).occurrences.single;

      expect(
        occurrence.classification,
        LegacyInvoicePreflightClassification.needsReview,
      );
      expect(
        occurrence.issues,
        containsAll([
          LegacyInvoiceIssue.negativeProductNetWeight,
          LegacyInvoiceIssue.zeroProductNetWeight,
          LegacyInvoiceIssue.negativeProductLineTotal,
          LegacyInvoiceIssue.zeroProductLineTotal,
        ]),
      );
      expect(
        occurrence.productIssueDetails
            .map((detail) => (detail.productIndex, detail.field, detail.issue))
            .toList(),
        [
          (
            0,
            LegacyInvoiceProductField.calculatedNetWeight,
            LegacyInvoiceIssue.negativeProductNetWeight,
          ),
          (
            0,
            LegacyInvoiceProductField.calculatedLineTotal,
            LegacyInvoiceIssue.negativeProductLineTotal,
          ),
          (
            1,
            LegacyInvoiceProductField.calculatedNetWeight,
            LegacyInvoiceIssue.zeroProductNetWeight,
          ),
          (
            1,
            LegacyInvoiceProductField.calculatedLineTotal,
            LegacyInvoiceIssue.zeroProductLineTotal,
          ),
        ],
      );

      // Findings do not rewrite the original product measurements.
      expect(occurrence.invoice!.products[0].weight, 1);
      expect(occurrence.invoice!.products[0].packageWeight, 2);
      expect(occurrence.invoice!.products[0].numberPackage, 1);
      expect(occurrence.invoice!.products[1].weight, 2);
      expect(occurrence.invoice!.products[1].packageWeight, 1);
      expect(occurrence.invoice!.products[1].numberPackage, 2);
      expect(occurrence.invoice!.products[2].weight, 7);
      expect(occurrence.invoice!.products[2].packageWeight, 2);
      expect(occurrence.invoice!.products[2].numberPackage, 3);
    },
  );

  test(
    'holds negative and zero calculated product line totals with line details',
    () async {
      final snapshot = await snapshotFor([
        _invoice(
          products: [
            {
              'name': 'Negative line total',
              'weight': 1,
              'packageWeight': 2,
              'numberPackage': 1,
              'price': 5,
            },
            {
              'name': 'Zero line total',
              'weight': 3,
              'packageWeight': 1,
              'numberPackage': 1,
              'price': 0,
            },
            {
              'name': 'Positive line total',
              'weight': 7,
              'packageWeight': 2,
              'numberPackage': 3,
              'price': 4,
            },
          ],
        ),
      ]);

      final occurrence = (await service.inspect(snapshot)).occurrences.single;

      expect(
        occurrence.classification,
        LegacyInvoicePreflightClassification.needsReview,
      );
      expect(
        occurrence.issues,
        containsAll([
          LegacyInvoiceIssue.negativeProductLineTotal,
          LegacyInvoiceIssue.zeroProductLineTotal,
        ]),
      );
      expect(
        occurrence.productIssueDetails
            .map((detail) => (detail.productIndex, detail.field, detail.issue))
            .where(
              (detail) =>
                  detail.$3 == LegacyInvoiceIssue.negativeProductLineTotal ||
                  detail.$3 == LegacyInvoiceIssue.zeroProductLineTotal,
            )
            .toList(),
        [
          (
            0,
            LegacyInvoiceProductField.calculatedLineTotal,
            LegacyInvoiceIssue.negativeProductLineTotal,
          ),
          (
            1,
            LegacyInvoiceProductField.calculatedLineTotal,
            LegacyInvoiceIssue.zeroProductLineTotal,
          ),
        ],
      );

      // Preflight findings never rewrite the original source values.
      expect(occurrence.invoice!.products[0].weight, 1);
      expect(occurrence.invoice!.products[0].packageWeight, 2);
      expect(occurrence.invoice!.products[0].numberPackage, 1);
      expect(occurrence.invoice!.products[0].price, 5);
      expect(occurrence.invoice!.products[1].weight, 3);
      expect(occurrence.invoice!.products[1].packageWeight, 1);
      expect(occurrence.invoice!.products[1].numberPackage, 1);
      expect(occurrence.invoice!.products[1].price, 0);
      expect(occurrence.invoice!.products[2].weight, 7);
      expect(occurrence.invoice!.products[2].packageWeight, 2);
      expect(occurrence.invoice!.products[2].numberPackage, 3);
      expect(occurrence.invoice!.products[2].price, 4);
    },
  );

  test('stops when the top-level JSON is invalid or not a list', () async {
    final invalidJson = await snapshotFor('[{"id":');
    final wrongShape = await snapshotFor({'invoice': _invoice()});

    final invalidReport = await service.inspect(invalidJson);
    final shapeReport = await service.inspect(wrongShape);

    expect(
      invalidReport.fatalIssue,
      LegacyInvoicePreflightFatalIssue.invalidJson,
    );
    expect(
      shapeReport.fatalIssue,
      LegacyInvoicePreflightFatalIssue.invalidTopLevelShape,
    );
    expect(invalidReport.occurrences, isEmpty);
    expect(shapeReport.occurrences, isEmpty);
  });

  test(
    'stops if the snapshot bytes no longer match its recorded digest',
    () async {
      final snapshot = await snapshotFor([_invoice()]);
      await snapshot.rawFile.writeAsString('[]');

      final report = await service.inspect(snapshot);

      expect(
        report.fatalIssue,
        LegacyInvoicePreflightFatalIssue.snapshotIntegrityFailure,
      );
      expect(report.occurrences, isEmpty);
    },
  );

  test(
    'distinguishes an absent source preference from an empty JSON value',
    () async {
      final snapshot = await LegacyInvoiceSnapshotService(
        readSource: () async => null,
        directory: directory,
      ).capture();

      final report = await service.inspect(snapshot);

      expect(report.sourceExists, isFalse);
      expect(report.fatalIssue, LegacyInvoicePreflightFatalIssue.sourceMissing);
    },
  );
  test(
    'assigns stable but distinct identities to identical duplicate records',
    () async {
      final record = _invoice(id: 'duplicate');
      final snapshot = await snapshotFor([record, record]);

      final firstReport = await service.inspect(snapshot);
      final repeatedReport = await service.inspect(snapshot);

      final firstIdentity = firstReport.occurrences[0].sourceOccurrenceIdentity;
      final secondIdentity =
          firstReport.occurrences[1].sourceOccurrenceIdentity;

      expect(firstIdentity.key, isNot(secondIdentity.key));
      expect(firstIdentity.sourceIndex, 0);
      expect(secondIdentity.sourceIndex, 1);
      expect(firstIdentity.recordSha256, secondIdentity.recordSha256);
      expect(
        firstReport.occurrences.map(
          (item) => item.sourceOccurrenceIdentity.key,
        ),
        repeatedReport.occurrences.map(
          (item) => item.sourceOccurrenceIdentity.key,
        ),
      );
    },
  );

  test(
    'changes occurrence identity when the immutable snapshot changes',
    () async {
      final firstSnapshot = await snapshotFor([_invoice(id: 'same')]);
      final secondSnapshot = await snapshotFor([
        _invoice(id: 'same'),
        _invoice(id: 'additional'),
      ]);

      final first = (await service.inspect(
        firstSnapshot,
      )).occurrences.single.sourceOccurrenceIdentity;
      final second = (await service.inspect(
        secondSnapshot,
      )).occurrences.first.sourceOccurrenceIdentity;

      expect(first.sourceIndex, second.sourceIndex);
      expect(first.recordSha256, second.recordSha256);
      expect(first.snapshotSha256, isNot(second.snapshotSha256));
      expect(first.key, isNot(second.key));
    },
  );

  test('assigns an occurrence identity to malformed records', () async {
    final snapshot = await snapshotFor([
      {'id': 'malformed'},
    ]);

    final report = await service.inspect(snapshot);
    final occurrence = report.occurrences.single;

    expect(
      occurrence.classification,
      LegacyInvoicePreflightClassification.malformedRecord,
    );
    expect(occurrence.sourceOccurrenceIdentity.sourceIndex, 0);
    expect(occurrence.sourceOccurrenceIdentity.snapshotSha256, snapshot.sha256);
  });

  test(
    'enforces 0.01 kg precision and the technical measurement range',
    () async {
      final snapshot = await snapshotFor([
        _invoice(
          id: 'accepted-precision',
          total: 12.34,
          paid: 0,
          rest: 12.34,
          products: [
            {
              'name': 'Two decimal places',
              'weight': 12.34,
              'packageWeight': 0.01,
              'numberPackage': 0,
              'price': 1,
            },
          ],
        ),
        _invoice(
          id: 'weight-over-precision',
          total: 12.345,
          paid: 0,
          rest: 12.345,
          products: [
            {
              'name': 'Over-precision weight',
              'weight': 12.345,
              'packageWeight': 0,
              'numberPackage': 0,
              'price': 1,
            },
          ],
        ),
        _invoice(
          id: 'package-over-precision',
          total: 12.34,
          paid: 0,
          rest: 12.34,
          products: [
            {
              'name': 'Over-precision package weight',
              'weight': 12.34,
              'packageWeight': 0.001,
              'numberPackage': 0,
              'price': 1,
            },
          ],
        ),
        _invoice(
          id: 'weight-out-of-range',
          total: 1000000000000,
          paid: 0,
          rest: 1000000000000,
          products: [
            {
              'name': 'Out-of-range weight',
              'weight': 1000000000000,
              'packageWeight': 0,
              'numberPackage': 0,
              'price': 1,
            },
          ],
        ),
      ]);

      final report = await service.inspect(snapshot);
      final accepted = report.occurrences[0];
      final weightPrecision = report.occurrences[1];
      final packagePrecision = report.occurrences[2];
      final outOfRange = report.occurrences[3];

      expect(
        accepted.classification,
        LegacyInvoicePreflightClassification.ready,
      );
      expect(
        weightPrecision.issues,
        contains(LegacyInvoiceIssue.productWeightMoreThanTwoDecimals),
      );
      expect(
        packagePrecision.issues,
        contains(LegacyInvoiceIssue.productPackageWeightMoreThanTwoDecimals),
      );
      expect(
        outOfRange.issues,
        contains(LegacyInvoiceIssue.productWeightOutOfRange),
      );
      expect(weightPrecision.invoice!.products.single.weight, 12.345);
      expect(packagePrecision.invoice!.products.single.packageWeight, 0.001);
      expect(outOfRange.invoice!.products.single.weight, 1000000000000);
      expect(
        weightPrecision.productIssueDetails.map((detail) => detail.field),
        contains(LegacyInvoiceProductField.weight),
      );
      expect(
        packagePrecision.productIssueDetails.map((detail) => detail.field),
        contains(LegacyInvoiceProductField.packageWeight),
      );
    },
  );

  test('calculates net weight exactly in integer hundredths of kg', () async {
    final snapshot = await snapshotFor([
      _invoice(
        total: 0.05,
        paid: 0,
        rest: 0.05,
        products: [
          {
            'name': 'Exact hundredths',
            'weight': 0.31,
            'packageWeight': 0.10,
            'numberPackage': 3,
            'price': 5,
          },
        ],
      ),
    ]);

    final occurrence = (await service.inspect(snapshot)).occurrences.single;

    expect(
      occurrence.classification,
      LegacyInvoicePreflightClassification.ready,
    );
    expect(occurrence.issues, isEmpty);
  });

  test(
    'does not misclassify decimal arithmetic residue as negative net weight',
    () async {
      final snapshot = await snapshotFor([
        _invoice(
          total: 0,
          paid: 0,
          rest: 0,
          products: [
            {
              'name': 'Exact zero net',
              'weight': 0.30,
              'packageWeight': 0.10,
              'numberPackage': 3,
              'price': 5,
            },
          ],
        ),
      ]);

      final occurrence = (await service.inspect(snapshot)).occurrences.single;

      expect(
        occurrence.issues,
        contains(LegacyInvoiceIssue.zeroProductNetWeight),
      );
      expect(
        occurrence.issues,
        isNot(contains(LegacyInvoiceIssue.negativeProductNetWeight)),
      );
      expect(
        occurrence.productIssueDetails.map((detail) => detail.issue),
        contains(LegacyInvoiceIssue.zeroProductNetWeight),
      );
    },
  );

  test(
    'reconciles multiple lines with the same exact net-weight math as preflight',
    () async {
      final snapshot = await snapshotFor([
        _invoice(
          total: 0.76,
          paid: 0,
          rest: 0.76,
          products: [
            {
              'name': 'Boundary line',
              'weight': 0.31,
              'packageWeight': 0.10,
              'numberPackage': 3,
              'price': 0.5,
            },
            {
              'name': 'Second line',
              'weight': 1,
              'packageWeight': 0.20,
              'numberPackage': 2,
              'price': 1.25,
            },
          ],
        ),
      ]);

      final occurrence = (await service.inspect(snapshot)).occurrences.single;

      expect(
        occurrence.classification,
        LegacyInvoicePreflightClassification.ready,
      );
      expect(
        occurrence.issues,
        isNot(contains(LegacyInvoiceIssue.totalDiffersFromLines)),
      );
    },
  );
}
