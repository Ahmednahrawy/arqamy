import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/database/app_database.dart' hide Invoice;
import 'package:arqamy/core/services/legacy_invoice_atomic_importer.dart';
import 'package:arqamy/core/services/legacy_invoice_import_journal_repository.dart';
import 'package:arqamy/core/services/legacy_invoice_party_resolution_planner.dart';
import 'package:arqamy/core/services/legacy_invoice_preflight_service.dart';
import 'package:arqamy/core/services/legacy_invoice_source_occurrence_identity.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/data/models/product_model.dart';
import 'package:arqamy/features/payment_ledger/data/ledger_foundation.dart';
import 'package:arqamy/features/payment_ledger/data/legacy_invoice_occurrence_import_planner.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

const _currency = LedgerCurrency(
  code: 'EGP',
  minorUnitScale: 2,
  displayName: 'Egyptian pound',
);
const _raw =
    '{"id":"legacy-1","customerName":"Customer","products":[{"name":"Product","weight":10.00,"packageWeight":0.00,"numberPackage":0,"price":5.00}],"totalCost":50,"paid":20,"rest":30,"formattedDate":"Nov 21, 2026","formattedTime":"10:30","invoiceAction":"بيع","invoiceSerial":"S-legacy-1","customerId":"party-1"}';

void main() {
  late Directory directory;
  late File snapshotFile;
  late AppDatabase database;
  late LegacyInvoiceImportJournalRepository journal;
  late LegacyInvoiceAtomicImporter importer;
  late DateTime now;
  late LegacyInvoiceOccurrenceImportPlan plan;
  late String occurrenceKey;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('atomic_import_');
    database = await AppDatabase.open(
      path: '${directory.path}${Platform.pathSeparator}atomic.sqlite',
    );
    now = DateTime.utc(2026, 12, 2, 10);
    journal = LegacyInvoiceImportJournalRepository(database, clock: () => now);
    importer = LegacyInvoiceAtomicImporter(database, clock: () => now);

    const snapshot = '[$_raw]';
    final bytes = utf8.encode(snapshot);
    final digest = sha256.convert(bytes).toString();
    snapshotFile = File(
      '${directory.path}${Platform.pathSeparator}snapshot.raw',
    );
    await snapshotFile.writeAsBytes(bytes, flush: true);
    final identity = LegacyInvoiceSourceOccurrenceIdentity.create(
      snapshotSha256: digest,
      sourceIndex: 0,
      rawJson: _raw,
    );
    occurrenceKey = identity.key;

    final invoice = Invoice(
      id: 'legacy-1',
      customerName: 'Customer',
      products: [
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
      invoiceSerial: 'S-legacy-1',
      customerId: 'party-1',
    );
    final occurrence = LegacyInvoicePreflightOccurrence(
      sourceIndex: 0,
      sourceOccurrenceIdentity: identity,
      classification: LegacyInvoicePreflightClassification.ready,
      invoiceId: invoice.id,
      serial: invoice.invoiceSerial,
      issues: const [],
      malformedReasons: const [],
      rawJson: _raw,
      invoice: invoice,
    );
    final preflight = LegacyInvoicePreflightReport(
      snapshotSha256: digest,
      sourceExists: true,
      occurrences: [occurrence],
    );
    final partyPlan = LegacyPartyResolutionReport(
      snapshotSha256: digest,
      resolutions: [
        LegacyPartyOccurrenceResolution(
          sourceOccurrenceKey: occurrenceKey,
          sourceIndex: 0,
          invoiceId: invoice.id,
          status: LegacyPartyResolutionStatus.resolvedByExistingId,
          expectedRole: LedgerPartyRole.customer,
          partyId: 'party-1',
          partyDisplayName: 'Customer',
        ),
      ],
    );
    plan = LegacyInvoiceOccurrenceImportPlanner(
      currency: _currency,
    ).plan(preflight: preflight, partyResolutions: partyPlan);

    await database.customStatement(
      'INSERT INTO parties (party_id, display_name, created_at, updated_at) VALUES (?, ?, ?, ?)',
      ['party-1', 'Customer', 1, 1],
    );
    await database.customStatement(
      'INSERT INTO party_roles (party_id, role) VALUES (?, ?)',
      ['party-1', 'customer'],
    );
    await database.customStatement(
      'INSERT INTO legacy_migration_runs (run_id, snapshot_sha256, snapshot_manifest_path, migration_version, occurrence_identity_version, preflight_version, created_at, created_by_actor_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      ['party-review-run', digest, 'snapshot.json', 1, 1, 1, 1, 'reviewer'],
    );
    await database.customStatement(
      'INSERT INTO legacy_migration_occurrences (run_id, source_occurrence_key, source_index, record_sha256, legacy_invoice_id, preflight_classification, resolution_status, expected_role, suggested_party_id, suggested_party_name, candidate_party_ids_json, findings_json) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'party-review-run',
        occurrenceKey,
        0,
        identity.recordSha256,
        'legacy-1',
        'ready',
        'resolvedByExistingId',
        'customer',
        'party-1',
        'Customer',
        '["party-1"]',
        '{}',
      ],
    );
    await database.customStatement(
      'INSERT INTO legacy_party_review_decisions (decision_id, run_id, source_occurrence_key, sequence, previous_decision_id, action, expected_role, resolved_party_id, resolved_party_name, resolved_party_role, reviewer_id, decided_at, review_note, idempotency_key, request_fingerprint) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'decision-1',
        'party-review-run',
        occurrenceKey,
        1,
        null,
        'selectParty',
        'customer',
        'party-1',
        'Customer',
        'customer',
        'reviewer',
        1,
        null,
        'decision-key-1',
        'decision-fingerprint-1',
      ],
    );
    await journal.createRun(
      runId: 'import-run',
      plan: plan,
      snapshotByteLength: bytes.length,
      snapshotVerified: true,
      partyReviewRunId: 'party-review-run',
      partyReviewDecisionIds: {occurrenceKey: 'decision-1'},
      createdByActorId: 'operator-1',
    );
  });

  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  Future<String> claim() async {
    final result = await journal.claimOccurrence(
      runId: 'import-run',
      sourceOccurrenceKey: occurrenceKey,
      lease: const Duration(minutes: 2),
    );
    expect(result.status, LegacyInvoiceClaimStatus.claimed);
    return result.claimToken!;
  }

  Future<LegacyInvoiceAtomicImportResult> runImport(String token) {
    final item = plan.ready.single;
    return importer.importOccurrence(
      runId: 'import-run',
      sourceOccurrenceKey: occurrenceKey,
      claimToken: token,
      workerId: 'worker-1',
      snapshotFile: snapshotFile,
      rawOccurrenceJson: item.rawJson,
      sourceIndex: item.sourceIndex,
      recordSha256: item.recordSha256,
      occurrenceIdentityVersion: item.occurrenceIdentityVersion,
      migrationVersion: item.migrationVersion,
      preflightVersion: item.preflightVersion,
      mappingContractVersion: item.mappingContractVersion,
      currency: plan.currency,
      draft: item.draft!,
    );
  }

  test(
    'commits invoice, lines, attempt, occurrence and mapping atomically',
    () async {
      final result = await runImport(await claim());
      expect(result.status, LegacyInvoiceAtomicImportStatus.imported);
      expect(await database.select(database.invoices).get(), hasLength(1));
      expect(await database.select(database.invoiceLines).get(), hasLength(1));
      expect(await database.select(database.currencies).get(), hasLength(1));
      expect(
        await database.select(database.financialAccounts).get(),
        hasLength(1),
      );
      expect(
        await database.select(database.legacyInvoiceImportAttempts).get(),
        hasLength(1),
      );
      expect(
        await database.select(database.legacyInvoiceOccurrenceMappings).get(),
        hasLength(1),
      );
      final attempt = await database
          .customSelect(
            'SELECT outcome, destination_fingerprint FROM legacy_invoice_import_attempts WHERE run_id = ?',
            variables: [Variable.withString('import-run')],
          )
          .getSingle();
      expect(attempt.read<String>('outcome'), 'imported');
      expect(
        attempt.read<String>('destination_fingerprint'),
        result.destinationFingerprint,
      );
      expect(await database.select(database.cashEvents).get(), isEmpty);
      expect(await database.select(database.invoiceAllocations).get(), isEmpty);
    },
  );

  test(
    'a replay verifies the destination and does not duplicate rows',
    () async {
      final token = await claim();
      final first = await runImport(token);
      final replay = await runImport(token);
      expect(replay.status, LegacyInvoiceAtomicImportStatus.alreadyImported);
      expect(replay.invoiceId, first.invoiceId);
      expect(await database.select(database.invoices).get(), hasLength(1));
      expect(await database.select(database.invoiceLines).get(), hasLength(1));
      expect(
        await database.select(database.legacyInvoiceImportAttempts).get(),
        hasLength(1),
      );
    },
  );

  test(
    'line insert failure rolls back invoice, currency, account and journal writes',
    () async {
      final token = await claim();
      await database.customStatement('''
      CREATE TRIGGER fail_atomic_import_line
      BEFORE INSERT ON invoice_lines BEGIN
        SELECT RAISE(ABORT, 'injected line failure');
      END
    ''');
      await expectLater(runImport(token), throwsA(anything));
      expect(await database.select(database.invoices).get(), isEmpty);
      expect(await database.select(database.invoiceLines).get(), isEmpty);
      expect(await database.select(database.currencies).get(), isEmpty);
      expect(await database.select(database.financialAccounts).get(), isEmpty);
      expect(
        await database.select(database.legacyInvoiceImportAttempts).get(),
        isEmpty,
      );
      expect(
        await database.select(database.legacyInvoiceOccurrenceMappings).get(),
        isEmpty,
      );
      await database.customStatement('DROP TRIGGER fail_atomic_import_line');
      expect(
        (await runImport(token)).status,
        LegacyInvoiceAtomicImportStatus.imported,
      );
    },
  );

  test('snapshot mismatch and expired claims cannot commit', () async {
    final token = await claim();
    await snapshotFile.writeAsString('[]', flush: true);
    await expectLater(runImport(token), throwsStateError);
    expect(await database.select(database.invoices).get(), isEmpty);

    await snapshotFile.writeAsString('[$_raw]', flush: true);
    now = now.add(const Duration(minutes: 3));
    await expectLater(runImport(token), throwsStateError);
    expect(await database.select(database.invoices).get(), isEmpty);
    expect(
      await database.select(database.legacyInvoiceImportAttempts).get(),
      isEmpty,
    );
  });
}
