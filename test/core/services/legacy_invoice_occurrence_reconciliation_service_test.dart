import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/database/app_database.dart' hide Invoice;
import 'package:arqamy/core/services/legacy_invoice_atomic_importer.dart';
import 'package:arqamy/core/services/legacy_invoice_import_journal_repository.dart';
import 'package:arqamy/core/services/legacy_invoice_migration_evidence_bundle_service.dart';
import 'package:arqamy/core/services/legacy_invoice_occurrence_reconciliation_service.dart';
import 'package:arqamy/core/services/legacy_invoice_party_resolution_planner.dart';
import 'package:arqamy/core/services/legacy_invoice_preflight_service.dart';
import 'package:arqamy/core/services/legacy_invoice_source_occurrence_identity.dart';
import 'package:arqamy/core/services/legacy_invoice_snapshot_service.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/data/models/product_model.dart';
import 'package:arqamy/features/payment_ledger/data/ledger_foundation.dart';
import 'package:arqamy/features/payment_ledger/data/legacy_invoice_occurrence_import_planner.dart';
import 'package:crypto/crypto.dart';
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
  late LegacyInvoiceOccurrenceReconciliationService reconciler;
  late LegacyInvoiceOccurrenceImportPlan plan;
  late LegacyInvoicePreflightReport preflight;
  late String occurrenceKey;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('occurrence_reconcile_');
    database = await AppDatabase.open(
      path: '${directory.path}${Platform.pathSeparator}reconcile.sqlite',
    );
    journal = LegacyInvoiceImportJournalRepository(database);
    importer = LegacyInvoiceAtomicImporter(database);
    reconciler = LegacyInvoiceOccurrenceReconciliationService(database);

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
    preflight = LegacyInvoicePreflightReport(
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

  Future<String> importOne() async {
    final claim = await journal.claimOccurrence(
      runId: 'import-run',
      sourceOccurrenceKey: occurrenceKey,
      lease: const Duration(minutes: 2),
    );
    final item = plan.ready.single;
    final result = await importer.importOccurrence(
      runId: 'import-run',
      sourceOccurrenceKey: occurrenceKey,
      claimToken: claim.claimToken!,
      workerId: 'reconcile-test',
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
    return result.invoiceId;
  }

  test(
    'reports ready occurrences as unresolved without mutating the journal',
    () async {
      final beforeEvents = await database
          .select(database.legacyInvoiceImportEvents)
          .get();
      final report = await reconciler.reconcile(
        runId: 'import-run',
        snapshotFile: snapshotFile,
        plan: plan,
      );

      expect(report.sourceOccurrenceCount, 1);
      expect(report.registeredOccurrenceCount, 1);
      expect(report.importedCount, 0);
      expect(report.unresolvedCount, 1);
      expect(report.findings, isEmpty);
      expect(report.isConsistent, isTrue);
      expect(report.isComplete, isFalse);
      expect(report.passed, isFalse);
      expect(await database.select(database.invoices).get(), isEmpty);
      expect(
        await database.select(database.legacyInvoiceImportEvents).get(),
        beforeEvents,
      );
    },
  );

  test('passes after a complete source-to-destination import', () async {
    await importOne();
    final report = await reconciler.reconcile(
      runId: 'import-run',
      snapshotFile: snapshotFile,
      plan: plan,
    );

    expect(report.sourceOccurrenceCount, 1);
    expect(report.importedCount, 1);
    expect(report.heldCount, 0);
    expect(report.excludedCount, 0);
    expect(report.unresolvedCount, 0);
    expect(report.findings, isEmpty);
    expect(report.sqliteIntegrityOk, isTrue);
    expect(report.foreignKeyIntegrityOk, isTrue);
    expect(report.passed, isTrue);
  });

  test('detects altered destination line values and snapshot mismatch', () async {
    final invoiceId = await importOne();
    await database.customStatement(
      "UPDATE invoice_lines SET product_name = 'Tampered' WHERE invoice_id = ?",
      [invoiceId],
    );
    await snapshotFile.writeAsString('[]', flush: true);

    final report = await reconciler.reconcile(
      runId: 'import-run',
      snapshotFile: snapshotFile,
      plan: plan,
    );

    expect(
      report.findings.map((finding) => finding.code),
      contains('snapshot_mismatch'),
    );
    expect(
      report.findings.map((finding) => finding.code),
      contains('plan_contract_mismatch'),
    );
    expect(
      report.findings.map((finding) => finding.code),
      contains('destination_line_value_mismatch'),
    );
    expect(
      report.findings.map((finding) => finding.code),
      contains('destination_fingerprint_mismatch'),
    );
    expect(report.passed, isFalse);
  });

  test('exports and restores a complete immutable evidence bundle', () async {
    await importOne();
    final reconciliation = await reconciler.reconcile(
      runId: 'import-run',
      snapshotFile: snapshotFile,
      plan: plan,
    );
    final digest = sha256.convert(await snapshotFile.readAsBytes()).toString();
    final capturedAt = DateTime.utc(2026, 12, 4, 10);
    final snapshotManifest = File(
      directory.path + Platform.pathSeparator + 'snapshot-manifest.json',
    );
    await snapshotManifest.writeAsString(
      jsonEncode({
        'formatVersion': 1,
        'sourceKey': LegacyInvoiceSnapshotService.sourceKey,
        'sourceExists': true,
        'sha256': digest,
        'byteLength': await snapshotFile.length(),
        'capturedAt': capturedAt.toIso8601String(),
        'rawFileName': 'snapshot.raw',
      }),
    );
    final snapshot = LegacyInvoiceSnapshot(
      sourceKey: LegacyInvoiceSnapshotService.sourceKey,
      sourceExists: true,
      sha256: digest,
      byteLength: await snapshotFile.length(),
      capturedAt: capturedAt,
      rawFile: snapshotFile,
      manifestFile: snapshotManifest,
    );
    final service = LegacyInvoiceMigrationEvidenceBundleService(database);
    final beforeInvoices = await database.select(database.invoices).get();
    final beforeEvents = await database
        .select(database.legacyInvoiceImportEvents)
        .get();
    final bundle = await service.exportBundle(
      runId: 'import-run',
      snapshot: snapshot,
      preflight: preflight,
      reconciliation: reconciliation,
      destinationDirectory: Directory(
        directory.path + Platform.pathSeparator + 'bundles',
      ),
    );

    expect(bundle.componentCount, 13);
    expect(await bundle.manifestFile.exists(), isTrue);
    expect(beforeInvoices, await database.select(database.invoices).get());
    expect(
      beforeEvents,
      await database.select(database.legacyInvoiceImportEvents).get(),
    );

    final restored = await service.restoreBundle(
      manifestFile: bundle.manifestFile,
      stagingDirectory: Directory(
        directory.path + Platform.pathSeparator + 'staging',
      ),
    );
    expect(restored.runId, 'import-run');
    expect(restored.componentCount, 13);
    expect(
      await File(
        restored.bundleDirectory.path +
            Platform.pathSeparator +
            'execution' +
            Platform.pathSeparator +
            'events.json',
      ).exists(),
      isTrue,
    );
    expect(beforeInvoices, await database.select(database.invoices).get());
    expect(
      beforeEvents,
      await database.select(database.legacyInvoiceImportEvents).get(),
    );

    final tampered = File(
      bundle.bundleDirectory.path +
          Platform.pathSeparator +
          'execution' +
          Platform.pathSeparator +
          'events.json',
    );
    await tampered.writeAsString('[]');
    await expectLater(
      service.restoreBundle(
        manifestFile: bundle.manifestFile,
        stagingDirectory: Directory(
          directory.path + Platform.pathSeparator + 'tampered-stage',
        ),
      ),
      throwsStateError,
    );
  });
}
