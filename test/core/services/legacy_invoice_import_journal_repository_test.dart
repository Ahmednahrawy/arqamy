import 'dart:io';

import 'package:arqamy/core/database/app_database.dart' hide Invoice;
import 'package:arqamy/core/services/legacy_invoice_party_resolution_planner.dart';
import 'package:arqamy/core/services/legacy_invoice_preflight_service.dart';
import 'package:arqamy/core/services/legacy_invoice_source_occurrence_identity.dart';
import 'package:arqamy/core/services/legacy_invoice_import_journal_repository.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/data/models/product_model.dart';
import 'package:arqamy/features/payment_ledger/data/ledger_foundation.dart';
import 'package:arqamy/features/payment_ledger/data/legacy_invoice_occurrence_import_planner.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

const _snapshotHash =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _currency = LedgerCurrency(
  code: 'EGP',
  minorUnitScale: 2,
  displayName: 'Egyptian pound',
);

void main() {
  late Directory directory;
  late AppDatabase database;
  late LegacyInvoiceImportJournalRepository repository;
  late DateTime now;
  late LegacyInvoiceOccurrenceImportPlan plan;
  late String occurrenceKey;
  late String recordSha256;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'invoice_import_journal_',
    );
    database = await AppDatabase.open(
      path: '${directory.path}${Platform.pathSeparator}journal.sqlite',
    );
    now = DateTime.utc(2026, 12, 1, 10);
    repository = LegacyInvoiceImportJournalRepository(
      database,
      clock: () => now,
    );

    await database.customStatement(
      'INSERT INTO parties (party_id, display_name, created_at, updated_at) '
      'VALUES (?, ?, ?, ?)',
      ['party-1', 'Customer', 1, 1],
    );
    await database.customStatement(
      'INSERT INTO party_roles (party_id, role) VALUES (?, ?)',
      ['party-1', 'customer'],
    );

    const raw =
        '{"id":"legacy-1","customerName":"Customer","products":[{"name":"Product","weight":10.00,"packageWeight":0.00,"numberPackage":0,"price":5.00}],"totalCost":50,"paid":20,"rest":30,"formattedDate":"Nov 21, 2026","formattedTime":"10:30","invoiceAction":"بيع","invoiceSerial":"S-legacy-1","customerId":"party-1"}';
    final identity = LegacyInvoiceSourceOccurrenceIdentity.create(
      snapshotSha256: _snapshotHash,
      sourceIndex: 0,
      rawJson: raw,
    );
    occurrenceKey = identity.key;
    recordSha256 = identity.recordSha256;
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
      rawJson: raw,
      invoice: invoice,
    );
    final preflight = LegacyInvoicePreflightReport(
      snapshotSha256: _snapshotHash,
      sourceExists: true,
      occurrences: [occurrence],
    );
    final partyPlan = LegacyPartyResolutionReport(
      snapshotSha256: _snapshotHash,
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
      'INSERT INTO legacy_migration_runs (run_id, snapshot_sha256, '
      'snapshot_manifest_path, migration_version, occurrence_identity_version, '
      'preflight_version, created_at, created_by_actor_id) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'party-review-run',
        _snapshotHash,
        'snapshot.json',
        1,
        1,
        1,
        1,
        'reviewer',
      ],
    );
    await database.customStatement(
      'INSERT INTO legacy_migration_occurrences (run_id, source_occurrence_key, '
      'source_index, record_sha256, legacy_invoice_id, preflight_classification, '
      'resolution_status, expected_role, suggested_party_id, suggested_party_name, '
      'candidate_party_ids_json, findings_json) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'party-review-run',
        occurrenceKey,
        0,
        recordSha256,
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
      'INSERT INTO legacy_party_review_decisions (decision_id, run_id, '
      'source_occurrence_key, sequence, previous_decision_id, action, expected_role, '
      'resolved_party_id, resolved_party_name, resolved_party_role, reviewer_id, '
      'decided_at, review_note, idempotency_key, request_fingerprint) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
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
  });

  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  Future<void> createImportRun() => repository.createRun(
    runId: 'import-run',
    plan: plan,
    snapshotByteLength: 1024,
    snapshotVerified: true,
    partyReviewRunId: 'party-review-run',
    partyReviewDecisionIds: {occurrenceKey: 'decision-1'},
    createdByActorId: 'operator-1',
  );

  test('registers every occurrence with the effective party decision', () async {
    await createImportRun();

    final run = await database
        .customSelect(
          'SELECT status, snapshot_sha256, snapshot_byte_length, party_review_run_id '
          'FROM legacy_invoice_import_runs WHERE run_id = ?',
          variables: [Variable.withString('import-run')],
        )
        .getSingle();
    final occurrence = await database
        .customSelect(
          'SELECT execution_status, party_review_decision_id, record_sha256 '
          'FROM legacy_invoice_import_occurrences WHERE run_id = ?',
          variables: [Variable.withString('import-run')],
        )
        .getSingle();

    expect(run.read<String>('status'), 'prepared');
    expect(run.read<String>('snapshot_sha256'), _snapshotHash);
    expect(run.read<int>('snapshot_byte_length'), 1024);
    expect(run.read<String>('party_review_run_id'), 'party-review-run');
    expect(occurrence.read<String>('execution_status'), 'ready');
    expect(occurrence.read<String>('party_review_decision_id'), 'decision-1');
    expect(occurrence.read<String>('record_sha256'), recordSha256);
  });

  test(
    'returns no token for a repeated active claim and records failed attempts',
    () async {
      await createImportRun();
      final first = await repository.claimOccurrence(
        runId: 'import-run',
        sourceOccurrenceKey: occurrenceKey,
        lease: const Duration(minutes: 2),
      );
      expect(first.status, LegacyInvoiceClaimStatus.claimed);
      expect(first.claimToken, isNotEmpty);

      final repeated = await repository.claimOccurrence(
        runId: 'import-run',
        sourceOccurrenceKey: occurrenceKey,
        lease: const Duration(minutes: 2),
      );
      expect(repeated.status, LegacyInvoiceClaimStatus.alreadyClaimed);
      expect(repeated.claimToken, isNull);

      await repository.completeFailedAttempt(
        runId: 'import-run',
        sourceOccurrenceKey: occurrenceKey,
        claimToken: first.claimToken!,
        outcome: 'retryable_failure',
        workerId: 'worker-1',
        errorCode: 'temporary_io',
        diagnostic: 'Temporary failure',
      );
      final attempt = await database
          .customSelect(
            'SELECT attempt_number, outcome, worker_id, attempt_idempotency_key '
            'FROM legacy_invoice_import_attempts WHERE run_id = ?',
            variables: [Variable.withString('import-run')],
          )
          .getSingle();
      expect(attempt.read<int>('attempt_number'), 1);
      expect(attempt.read<String>('outcome'), 'retryable_failure');
      expect(attempt.read<String>('worker_id'), 'worker-1');
      expect(
        attempt.read<String>('attempt_idempotency_key'),
        'legacy-invoice-import:import-run:$occurrenceKey:1',
      );
      await repository.completeFailedAttempt(
        runId: 'import-run',
        sourceOccurrenceKey: occurrenceKey,
        claimToken: first.claimToken!,
        outcome: 'retryable_failure',
        workerId: 'worker-1',
        errorCode: 'temporary_io',
        diagnostic: 'Temporary failure',
      );
    },
  );

  test('rejects a worker that finishes after its lease has expired', () async {
    await createImportRun();
    final claim = await repository.claimOccurrence(
      runId: 'import-run',
      sourceOccurrenceKey: occurrenceKey,
      lease: const Duration(seconds: 10),
    );
    now = now.add(const Duration(seconds: 11));

    await expectLater(
      repository.completeFailedAttempt(
        runId: 'import-run',
        sourceOccurrenceKey: occurrenceKey,
        claimToken: claim.claimToken!,
        outcome: 'retryable_failure',
        workerId: 'worker-1',
        errorCode: 'late_result',
      ),
      throwsStateError,
    );
    final attempt = await database
        .customSelect(
          'SELECT outcome, error_code FROM legacy_invoice_import_attempts '
          'WHERE run_id = ?',
          variables: [Variable.withString('import-run')],
        )
        .getSingle();
    expect(attempt.read<String>('outcome'), 'abandoned');
    expect(attempt.read<String>('error_code'), 'claim_expired');
  });

  test('expires a claim as abandoned before issuing the next attempt', () async {
    await createImportRun();
    final first = await repository.claimOccurrence(
      runId: 'import-run',
      sourceOccurrenceKey: occurrenceKey,
      lease: const Duration(seconds: 30),
    );
    now = now.add(const Duration(seconds: 31));

    final second = await repository.claimOccurrence(
      runId: 'import-run',
      sourceOccurrenceKey: occurrenceKey,
      lease: const Duration(minutes: 1),
    );
    expect(second.status, LegacyInvoiceClaimStatus.claimed);
    expect(second.attemptNumber, 2);

    final attempts = await database
        .customSelect(
          'SELECT attempt_number, outcome, error_code FROM legacy_invoice_import_attempts '
          'WHERE run_id = ? ORDER BY attempt_number',
          variables: [Variable.withString('import-run')],
        )
        .get();
    expect(attempts, hasLength(1));
    expect(attempts.single.read<int>('attempt_number'), 1);
    expect(attempts.single.read<String>('outcome'), 'abandoned');
    expect(attempts.single.read<String>('error_code'), 'claim_expired');
    expect(first.claimToken, isNotNull);
  });

  test(
    'refuses a claim after a newer party-review decision supersedes the registered one',
    () async {
      await createImportRun();
      await database.customStatement(
        'INSERT INTO legacy_party_review_decisions (decision_id, run_id, '
        'source_occurrence_key, sequence, previous_decision_id, action, expected_role, '
        'resolved_party_id, resolved_party_name, resolved_party_role, reviewer_id, '
        'decided_at, review_note, idempotency_key, request_fingerprint) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'decision-2',
          'party-review-run',
          occurrenceKey,
          2,
          'decision-1',
          'keepHeld',
          'customer',
          null,
          null,
          null,
          'reviewer-2',
          2,
          'Keep held',
          'decision-key-2',
          'decision-fingerprint-2',
        ],
      );

      await expectLater(
        repository.claimOccurrence(
          runId: 'import-run',
          sourceOccurrenceKey: occurrenceKey,
          lease: const Duration(minutes: 1),
        ),
        throwsStateError,
      );
    },
  );

  test('rejects successful outcomes and invalid run transitions', () async {
    await createImportRun();
    await expectLater(
      repository.transitionRunStatus(
        runId: 'import-run',
        newStatus: 'reconciled',
      ),
      throwsStateError,
    );
    await expectLater(
      repository.completeFailedAttempt(
        runId: 'import-run',
        sourceOccurrenceKey: occurrenceKey,
        claimToken: 'not-a-real-token',
        outcome: 'imported',
        workerId: 'worker-1',
        errorCode: 'not-allowed',
      ),
      throwsArgumentError,
    );
  });

  test(
    'records operator hold, release, and exclusion transitions atomically',
    () async {
      await createImportRun();
      await repository.transitionOccurrenceStatus(
        runId: 'import-run',
        sourceOccurrenceKey: occurrenceKey,
        newStatus: 'held',
        actorSource: 'local_operator',
        actorId: 'operator-1',
        reason: 'Pause for review',
      );
      now = now.add(const Duration(milliseconds: 1));
      await repository.transitionOccurrenceStatus(
        runId: 'import-run',
        sourceOccurrenceKey: occurrenceKey,
        newStatus: 'ready',
        actorSource: 'local_operator',
        actorId: 'operator-1',
        reason: 'Review completed',
      );
      now = now.add(const Duration(milliseconds: 1));
      await repository.transitionOccurrenceStatus(
        runId: 'import-run',
        sourceOccurrenceKey: occurrenceKey,
        newStatus: 'held',
        actorSource: 'local_operator',
        actorId: 'operator-1',
        reason: 'Exclude after review',
      );
      now = now.add(const Duration(milliseconds: 1));
      await repository.transitionOccurrenceStatus(
        runId: 'import-run',
        sourceOccurrenceKey: occurrenceKey,
        newStatus: 'excluded',
        actorSource: 'local_operator',
        actorId: 'operator-1',
        reason: 'Owner-approved exclusion',
      );

      final occurrence = await database
          .customSelect(
            'SELECT execution_status, hold_or_exclusion_reason '
            'FROM legacy_invoice_import_occurrences WHERE run_id = ?',
            variables: [Variable.withString('import-run')],
          )
          .getSingle();
      final events = await database
          .customSelect(
            'SELECT event_type FROM legacy_invoice_import_events '
            'WHERE run_id = ? ORDER BY occurred_at, event_id',
            variables: [Variable.withString('import-run')],
          )
          .get();

      expect(occurrence.read<String>('execution_status'), 'excluded');
      expect(
        occurrence.read<String>('hold_or_exclusion_reason'),
        'operator:Owner-approved exclusion',
      );
      expect(events.map((row) => row.read<String>('event_type')), [
        'hold',
        'release_hold',
        'hold',
        'exclude',
      ]);
    },
  );

  test('appends idempotent audit events without rewriting history', () async {
    await createImportRun();
    final args = {
      'eventId': 'event-1',
      'runId': 'import-run',
      'eventType': 'hold',
      'actorSource': 'local_operator',
      'actorId': 'operator-1',
      'sourceOccurrenceKey': occurrenceKey,
      'reason': 'Needs review',
      'details': <String, Object?>{'before': 'ready', 'after': 'held'},
      'requestIdempotencyKey': 'hold-request-1',
    };
    await repository.recordEvent(
      eventId: args['eventId']! as String,
      runId: args['runId']! as String,
      eventType: args['eventType']! as String,
      actorSource: args['actorSource']! as String,
      actorId: args['actorId']! as String,
      sourceOccurrenceKey: args['sourceOccurrenceKey']! as String,
      reason: args['reason']! as String,
      details: args['details']! as Map<String, Object?>,
      requestIdempotencyKey: args['requestIdempotencyKey']! as String,
    );
    await repository.recordEvent(
      eventId: 'event-replay',
      runId: args['runId']! as String,
      eventType: args['eventType']! as String,
      actorSource: args['actorSource']! as String,
      actorId: args['actorId']! as String,
      sourceOccurrenceKey: args['sourceOccurrenceKey']! as String,
      reason: args['reason']! as String,
      details: args['details']! as Map<String, Object?>,
      requestIdempotencyKey: args['requestIdempotencyKey']! as String,
    );
    final rows = await database
        .customSelect(
          'SELECT event_id FROM legacy_invoice_import_events WHERE run_id = ?',
          variables: [Variable.withString('import-run')],
        )
        .get();
    expect(rows, hasLength(1));
    expect(rows.single.read<String>('event_id'), 'event-1');
  });
}
