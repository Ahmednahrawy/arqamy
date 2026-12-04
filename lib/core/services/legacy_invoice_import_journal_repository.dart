import 'dart:async';
import 'dart:convert';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/features/payment_ledger/data/legacy_invoice_occurrence_import_planner.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart' show SqliteException;
import 'package:uuid/uuid.dart';

enum LegacyInvoiceClaimStatus { claimed, alreadyClaimed, mappingExists }

class LegacyInvoiceImportClaimResult {
  const LegacyInvoiceImportClaimResult({
    required this.status,
    this.claimToken,
    this.attemptNumber,
    this.expiresAtUtc,
  });

  final LegacyInvoiceClaimStatus status;
  final String? claimToken;
  final int? attemptNumber;
  final DateTime? expiresAtUtc;
}

class LegacyInvoiceImportJournalRepository {
  LegacyInvoiceImportJournalRepository(
    this._database, {
    Uuid uuid = const Uuid(),
    DateTime Function()? clock,
  }) : _uuid = uuid,
       _clock = clock ?? DateTime.now;

  final AppDatabase _database;
  final Uuid _uuid;
  final DateTime Function() _clock;
  Future<void> _mutationQueue = Future<void>.value();

  static const _runStatuses = {
    'prepared',
    'executing',
    'execution_blocked',
    'execution_complete',
    'reconciling',
    'reconciliation_failed',
    'reconciled',
    'accepted',
    'aborted',
  };

  static const _eventTypes = {
    'hold',
    'release_hold',
    'exclude',
    'retry_requested',
    'conflict_resolution',
    'reconciliation_started',
    'reconciliation_passed',
    'reconciliation_failed',
    'accepted',
    'rejected',
    'aborted',
  };

  Future<T> _serialize<T>(Future<T> Function() operation) async {
    final previous = _mutationQueue;
    final release = Completer<void>();
    _mutationQueue = release.future;
    await previous;
    try {
      return await operation();
    } finally {
      release.complete();
    }
  }

  Future<T> _transaction<T>(Future<T> Function() operation) async {
    const maxAttempts = 8;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        return await _database.transaction(operation);
      } on SqliteException catch (error) {
        final busy = error.resultCode == 5 || error.resultCode == 6;
        if (!busy || attempt == maxAttempts - 1) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 10 * (1 << attempt)));
      }
    }
    throw StateError('Transaction retry loop ended unexpectedly.');
  }

  /// Registers the complete plan against the effective D3 party-review run.
  ///
  /// A ready occurrence must reference that occurrence's latest resolved D3
  /// decision, and the selected party must still have the required role.
  /// Raw invoice fragments remain in the independently verified snapshot.
  Future<void> createRun({
    required String runId,
    required LegacyInvoiceOccurrenceImportPlan plan,
    required int snapshotByteLength,
    required bool snapshotVerified,
    required String partyReviewRunId,
    required Map<String, String> partyReviewDecisionIds,
    String? parentRunId,
    int snapshotFormatVersion = 1,
    String? createdByActorId,
    String createdByActorSource = 'local_operator',
  }) {
    _validateText(runId, 'runId');
    _validateText(partyReviewRunId, 'partyReviewRunId');
    _validatePositive(snapshotFormatVersion, 'snapshotFormatVersion');
    _validateNonNegative(snapshotByteLength, 'snapshotByteLength');
    if (!snapshotVerified) {
      throw ArgumentError(
        'The immutable source snapshot must be verified before registration.',
      );
    }
    if (!{
      'authenticated',
      'local_operator',
      'system',
    }.contains(createdByActorSource)) {
      throw ArgumentError.value(createdByActorSource, 'createdByActorSource');
    }
    if (createdByActorId != null) {
      _validateText(createdByActorId, 'createdByActorId');
    }
    if (createdByActorSource != 'system' && createdByActorId == null) {
      throw ArgumentError('Operator-created runs require an actor ID.');
    }
    if (parentRunId != null) _validateText(parentRunId, 'parentRunId');
    if (!_isSha256(plan.snapshotSha256) || !plan.versions.isValid) {
      throw ArgumentError(
        'Plan snapshot digest or contract versions are invalid.',
      );
    }
    if (plan.occurrences.isEmpty) {
      throw ArgumentError(
        'An import run must account for at least one source occurrence.',
      );
    }
    final keys = <String>{};
    final indexes = <int>{};
    int? identityVersion;
    for (final item in plan.occurrences) {
      identityVersion ??= item.occurrenceIdentityVersion;
      if (!keys.add(item.sourceOccurrenceKey) ||
          item.occurrenceIdentityVersion != identityVersion ||
          !indexes.add(item.sourceIndex) ||
          item.snapshotSha256 != plan.snapshotSha256 ||
          item.migrationVersion != plan.versions.migrationVersion ||
          item.preflightVersion != plan.versions.preflightVersion ||
          item.mappingContractVersion != plan.versions.mappingContractVersion ||
          item.occurrenceIdentityVersion <= 0 ||
          item.sourceIndex < 0 ||
          !_isSha256(item.recordSha256)) {
        throw ArgumentError(
          'Plan contains inconsistent occurrence identities.',
        );
      }
      if (item.isReady &&
          !partyReviewDecisionIds.containsKey(item.sourceOccurrenceKey)) {
        throw ArgumentError(
          'Ready occurrences require an effective party decision.',
        );
      }
    }
    for (final entry in partyReviewDecisionIds.entries) {
      if (!keys.contains(entry.key)) {
        throw ArgumentError(
          'Party decision references an unknown plan occurrence.',
        );
      }
      _validateText(entry.value, 'partyReviewDecisionId');
    }

    return _serialize(
      () => _transaction(() async {
        final reviewRun = await _database
            .customSelect(
              'SELECT snapshot_sha256, migration_version, occurrence_identity_version, '
              'preflight_version FROM legacy_migration_runs WHERE run_id = ?',
              variables: [Variable.withString(partyReviewRunId)],
            )
            .getSingleOrNull();
        if (reviewRun == null ||
            reviewRun.read<String>('snapshot_sha256') != plan.snapshotSha256 ||
            reviewRun.read<int>('migration_version') !=
                plan.versions.migrationVersion ||
            reviewRun.read<int>('occurrence_identity_version') !=
                identityVersion ||
            reviewRun.read<int>('preflight_version') !=
                plan.versions.preflightVersion) {
          throw ArgumentError(
            'D3 party-review run is missing or its snapshot/contract does not match the plan.',
          );
        }
        final existing = await _database
            .customSelect(
              'SELECT run_id FROM legacy_invoice_import_runs WHERE run_id = ?',
              variables: [Variable.withString(runId)],
            )
            .getSingleOrNull();
        if (existing != null) {
          throw StateError('Import run "$runId" already exists.');
        }

        final decisions = <String, Map<String, Object?>>{};
        for (final item in plan.occurrences) {
          final reviewOccurrence = await _database
              .customSelect(
                'SELECT source_index, record_sha256 FROM legacy_migration_occurrences '
                'WHERE run_id = ? AND source_occurrence_key = ?',
                variables: [
                  Variable.withString(partyReviewRunId),
                  Variable.withString(item.sourceOccurrenceKey),
                ],
              )
              .getSingleOrNull();
          if (reviewOccurrence == null ||
              reviewOccurrence.read<int>('source_index') != item.sourceIndex ||
              reviewOccurrence.read<String>('record_sha256') !=
                  item.recordSha256) {
            throw ArgumentError(
              'D3 party-review occurrence identity does not match the import plan.',
            );
          }
          final decisionId = partyReviewDecisionIds[item.sourceOccurrenceKey];
          if (decisionId == null) continue;
          final decision = await _database
              .customSelect(
                'SELECT decision_id, action, resolved_party_id, resolved_party_role, '
                'expected_role, sequence FROM legacy_party_review_decisions '
                'WHERE decision_id = ? AND run_id = ? AND source_occurrence_key = ?',
                variables: [
                  Variable.withString(decisionId),
                  Variable.withString(partyReviewRunId),
                  Variable.withString(item.sourceOccurrenceKey),
                ],
              )
              .getSingleOrNull();
          if (decision == null) {
            throw ArgumentError(
              'Party decision does not belong to its source occurrence.',
            );
          }
          final latest = await _database
              .customSelect(
                'SELECT MAX(sequence) AS latest_sequence FROM legacy_party_review_decisions '
                'WHERE run_id = ? AND source_occurrence_key = ?',
                variables: [
                  Variable.withString(partyReviewRunId),
                  Variable.withString(item.sourceOccurrenceKey),
                ],
              )
              .getSingle();
          if (decision.read<int>('sequence') !=
              latest.read<int>('latest_sequence')) {
            throw ArgumentError(
              'Only the latest effective party decision may be registered.',
            );
          }
          final row = decision.data;
          if (item.isReady) {
            final partyId = item.draft!.partyId;
            final partyRole = item.draft!.partyRole?.name;
            if (row['action'] == 'keepHeld' ||
                row['resolved_party_id'] != partyId ||
                row['resolved_party_role'] != partyRole ||
                row['expected_role'] != partyRole) {
              throw ArgumentError(
                'Effective party decision does not match the ready invoice draft.',
              );
            }
            final role = await _database
                .customSelect(
                  'SELECT 1 AS present FROM party_roles WHERE party_id = ? AND role = ?',
                  variables: [
                    Variable.withString(partyId!),
                    Variable.withString(partyRole!),
                  ],
                )
                .getSingleOrNull();
            if (role == null) {
              throw ArgumentError(
                'Resolved party no longer has the required role.',
              );
            }
          }
          decisions[item.sourceOccurrenceKey] = row;
        }

        final now = _nowMillis();
        await _database.customStatement(
          'INSERT INTO legacy_invoice_import_runs (run_id, parent_run_id, snapshot_sha256, '
          'snapshot_byte_length, snapshot_source_exists, snapshot_format_version, '
          'migration_version, occurrence_identity_version, preflight_version, '
          'mapping_contract_version, party_review_run_id, created_at, created_by_actor_id, '
          'created_by_actor_source, status, updated_at) '
          'VALUES (?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?, ?, ?, \'prepared\', ?)',
          [
            runId,
            parentRunId,
            plan.snapshotSha256,
            snapshotByteLength,
            snapshotFormatVersion,
            plan.versions.migrationVersion,
            identityVersion ?? 1,
            plan.versions.preflightVersion,
            plan.versions.mappingContractVersion,
            partyReviewRunId,
            now,
            createdByActorId,
            createdByActorSource,
            now,
          ],
        );

        for (final item in plan.occurrences) {
          final decision = decisions[item.sourceOccurrenceKey];
          final initialStatus = item.isReady ? 'ready' : 'held';
          final findings = jsonEncode({
            'preflightIssues': item.preflightIssues
                .map((issue) => issue.name)
                .toList(),
            'nonBlockingIssues': item.nonBlockingIssues
                .map((issue) => issue.name)
                .toList(),
            'holdReasons': item.holdReasons,
            'partyResolutionStatus': item.partyResolutionStatus.name,
          });
          await _database.customStatement(
            'INSERT INTO legacy_invoice_import_occurrences (run_id, source_occurrence_key, '
            'source_index, record_sha256, legacy_invoice_id, legacy_invoice_serial, '
            'preflight_classification, preflight_findings_json, party_review_run_id, '
            'party_review_decision_id, execution_status, updated_at) '
            'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [
              runId,
              item.sourceOccurrenceKey,
              item.sourceIndex,
              item.recordSha256,
              item.legacyInvoiceId,
              item.serial,
              item.preflightClassification.name,
              findings,
              partyReviewRunId,
              decision == null
                  ? null
                  : partyReviewDecisionIds[item.sourceOccurrenceKey],
              initialStatus,
              now,
            ],
          );
        }
      }),
    );
  }

  /// Acquires one time-bounded claim. Active claims are never reissued because
  /// the schema stores only a token hash; a repeated request returns no token.
  Future<LegacyInvoiceImportClaimResult> claimOccurrence({
    required String runId,
    required String sourceOccurrenceKey,
    required Duration lease,
  }) {
    _validateText(runId, 'runId');
    _validateText(sourceOccurrenceKey, 'sourceOccurrenceKey');
    if (lease <= Duration.zero) throw ArgumentError.value(lease, 'lease');
    return _serialize(
      () => _transaction(() async {
        final now = _nowMillis();
        final run = await _database
            .customSelect(
              'SELECT status FROM legacy_invoice_import_runs WHERE run_id = ?',
              variables: [Variable.withString(runId)],
            )
            .getSingleOrNull();
        if (run == null) throw StateError('Import run does not exist.');
        final runStatus = run.read<String>('status');
        if (runStatus != 'prepared' && runStatus != 'executing') {
          throw StateError('Run status "$runStatus" does not permit claims.');
        }
        final row = await _database
            .customSelect(
              'SELECT * FROM legacy_invoice_import_occurrences '
              'WHERE run_id = ? AND source_occurrence_key = ?',
              variables: [
                Variable.withString(runId),
                Variable.withString(sourceOccurrenceKey),
              ],
            )
            .getSingleOrNull();
        if (row == null) throw ArgumentError('Unknown source occurrence.');
        final status = row.read<String>('execution_status');
        if (status == 'claimed') {
          final expiresAt = row.read<int?>('active_claim_expires_at');
          if (expiresAt != null && expiresAt > now) {
            return const LegacyInvoiceImportClaimResult(
              status: LegacyInvoiceClaimStatus.alreadyClaimed,
            );
          }
          await _recordAbandonedClaim(row, now);
        } else if (status != 'ready' && status != 'retryable_failure') {
          throw StateError('Occurrence status "$status" is not claimable.');
        }

        final mapping = await _database
            .customSelect(
              'SELECT destination_invoice_id FROM legacy_invoice_occurrence_mappings '
              'WHERE source_occurrence_key = ?',
              variables: [Variable.withString(sourceOccurrenceKey)],
            )
            .getSingleOrNull();
        if (mapping != null) {
          return const LegacyInvoiceImportClaimResult(
            status: LegacyInvoiceClaimStatus.mappingExists,
          );
        }
        await _validateEffectivePartyDecision(row.data);
        final attemptNumber = row.read<int>('current_attempt_number') + 1;
        final token = _uuid.v4();
        final tokenHash = sha256.convert(utf8.encode(token)).toString();
        final expiresAt = now + lease.inMilliseconds;
        await _database.customStatement(
          'UPDATE legacy_invoice_import_occurrences SET execution_status = \'claimed\', '
          'current_attempt_number = ?, active_claim_token_hash = ?, '
          'active_claim_expires_at = ?, active_attempt_started_at = ?, '
          'last_error_code = NULL, updated_at = ? '
          'WHERE run_id = ? AND source_occurrence_key = ?',
          [
            attemptNumber,
            tokenHash,
            expiresAt,
            now,
            now,
            runId,
            sourceOccurrenceKey,
          ],
        );
        if (runStatus == 'prepared') {
          await _database.customStatement(
            'UPDATE legacy_invoice_import_runs SET status = \'executing\', updated_at = ? '
            'WHERE run_id = ?',
            [now, runId],
          );
        }
        return LegacyInvoiceImportClaimResult(
          status: LegacyInvoiceClaimStatus.claimed,
          claimToken: token,
          attemptNumber: attemptNumber,
          expiresAtUtc: DateTime.fromMillisecondsSinceEpoch(
            expiresAt,
            isUtc: true,
          ),
        );
      }),
    );
  }

  /// Completes a claimed attempt as a failure or conflict. Successful import
  /// outcomes are intentionally excluded; they require the future atomic
  /// invoice + lines + attempt + occurrence + mapping transaction.
  Future<void> completeFailedAttempt({
    required String runId,
    required String sourceOccurrenceKey,
    required String claimToken,
    required String outcome,
    required String workerId,
    required String errorCode,
    String? diagnostic,
  }) async {
    _validateText(runId, 'runId');
    _validateText(sourceOccurrenceKey, 'sourceOccurrenceKey');
    _validateText(claimToken, 'claimToken');
    _validateText(workerId, 'workerId');
    _validateText(errorCode, 'errorCode');
    if (!{
      'retryable_failure',
      'permanent_failure',
      'conflict',
    }.contains(outcome)) {
      throw ArgumentError.value(outcome, 'outcome');
    }
    return _serialize(() async {
      final completed = await _transaction(() async {
        final run = await _database
            .customSelect(
              'SELECT status FROM legacy_invoice_import_runs WHERE run_id = ?',
              variables: [Variable.withString(runId)],
            )
            .getSingleOrNull();
        if (run == null ||
            {'accepted', 'aborted'}.contains(run.read<String>('status'))) {
          throw StateError('Run status does not permit attempt completion.');
        }
        final now = _nowMillis();
        final row = await _database
            .customSelect(
              'SELECT * FROM legacy_invoice_import_occurrences '
              'WHERE run_id = ? AND source_occurrence_key = ?',
              variables: [
                Variable.withString(runId),
                Variable.withString(sourceOccurrenceKey),
              ],
            )
            .getSingleOrNull();
        if (row == null) throw ArgumentError('Unknown source occurrence.');
        final tokenHash = sha256.convert(utf8.encode(claimToken)).toString();
        final currentHash = row.read<String?>('active_claim_token_hash');
        final attemptNumber = row.read<int>('current_attempt_number');
        final startedAt = row.read<int?>('active_attempt_started_at');
        if (row.read<String>('execution_status') != 'claimed' ||
            currentHash == null ||
            currentHash != tokenHash ||
            startedAt == null) {
          final prior = await _database
              .customSelect(
                'SELECT outcome, error_code, worker_id, diagnostic FROM legacy_invoice_import_attempts '
                'WHERE run_id = ? AND source_occurrence_key = ? AND attempt_number = ? '
                'AND claim_token_hash = ?',
                variables: [
                  Variable.withString(runId),
                  Variable.withString(sourceOccurrenceKey),
                  Variable.withInt(attemptNumber),
                  Variable.withString(tokenHash),
                ],
              )
              .getSingleOrNull();
          if (prior != null &&
              prior.read<String>('outcome') == outcome &&
              prior.read<String?>('error_code') == errorCode &&
              prior.read<String>('worker_id') == workerId &&
              prior.read<String?>('diagnostic') == diagnostic) {
            return true;
          }
          throw StateError('Claim is missing, expired, or no longer current.');
        }
        if (now >= row.read<int>('active_claim_expires_at')) {
          await _recordAbandonedClaim(row, now);
          return false;
        }
        await _insertAttempt(
          runId: runId,
          sourceOccurrenceKey: sourceOccurrenceKey,
          attemptNumber: attemptNumber,
          claimTokenHash: tokenHash,
          workerId: workerId,
          startedAt: startedAt,
          completedAt: now < startedAt ? startedAt : now,
          outcome: outcome,
          errorCode: errorCode,
          diagnostic: diagnostic,
        );
        await _database.customStatement(
          'UPDATE legacy_invoice_import_occurrences SET execution_status = ?, '
          'active_claim_token_hash = NULL, active_claim_expires_at = NULL, '
          'active_attempt_started_at = NULL, last_error_code = ?, updated_at = ? '
          'WHERE run_id = ? AND source_occurrence_key = ?',
          [outcome, errorCode, now, runId, sourceOccurrenceKey],
        );
        return true;
      });
      if (!completed) {
        throw StateError(
          'Claim lease expired; attempt was recorded as abandoned.',
        );
      }
    });
  }

  /// Appends an operator/system event. Existing events are never rewritten.
  Future<void> recordEvent({
    required String eventId,
    required String runId,
    required String eventType,
    required String actorSource,
    required Map<String, Object?> details,
    String? sourceOccurrenceKey,
    String? actorId,
    String? reason,
    String? requestIdempotencyKey,
  }) {
    _validateText(eventId, 'eventId');
    _validateText(runId, 'runId');
    if (!_eventTypes.contains(eventType)) {
      throw ArgumentError.value(eventType, 'eventType');
    }
    if (!{'authenticated', 'local_operator', 'system'}.contains(actorSource)) {
      throw ArgumentError.value(actorSource, 'actorSource');
    }
    if (actorId != null) _validateText(actorId, 'actorId');
    if (reason != null) _validateText(reason, 'reason');
    if ({
          'hold',
          'release_hold',
          'exclude',
          'conflict_resolution',
          'reconciliation_failed',
          'rejected',
          'aborted',
        }.contains(eventType) &&
        reason == null) {
      throw ArgumentError('This audit event requires a reason.');
    }
    if (sourceOccurrenceKey != null) {
      _validateText(sourceOccurrenceKey, 'sourceOccurrenceKey');
    }
    if (requestIdempotencyKey != null) {
      _validateText(requestIdempotencyKey, 'requestIdempotencyKey');
    }
    final encoded = jsonEncode(details);
    return _serialize(
      () => _transaction(() async {
        if (requestIdempotencyKey != null) {
          final existing = await _database
              .customSelect(
                'SELECT event_type, run_id, source_occurrence_key, actor_id, actor_source, '
                'reason, details_json FROM legacy_invoice_import_events '
                'WHERE request_idempotency_key = ?',
                variables: [Variable.withString(requestIdempotencyKey)],
              )
              .getSingleOrNull();
          if (existing != null) {
            final same =
                existing.read<String>('event_type') == eventType &&
                existing.read<String>('run_id') == runId &&
                existing.read<String?>('source_occurrence_key') ==
                    sourceOccurrenceKey &&
                existing.read<String?>('actor_id') == actorId &&
                existing.read<String>('actor_source') == actorSource &&
                existing.read<String?>('reason') == reason &&
                existing.read<String>('details_json') == encoded;
            if (!same) {
              throw StateError(
                'Event idempotency key was reused with different data.',
              );
            }
            return;
          }
        }
        await _database.customStatement(
          'INSERT INTO legacy_invoice_import_events (event_id, run_id, source_occurrence_key, '
          'event_type, actor_id, actor_source, occurred_at, reason, details_json, '
          'request_idempotency_key) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            eventId,
            runId,
            sourceOccurrenceKey,
            eventType,
            actorId,
            actorSource,
            _nowMillis(),
            reason,
            encoded,
            requestIdempotencyKey,
          ],
        );
      }),
    );
  }

  /// Applies the operator-controlled occurrence transitions supported by
  /// schema v8. A held preflight occurrence cannot be released by changing
  /// this projection; it needs a new approved party-review/import run.
  Future<void> transitionOccurrenceStatus({
    required String runId,
    required String sourceOccurrenceKey,
    required String newStatus,
    required String actorSource,
    required String reason,
    String? actorId,
  }) {
    _validateText(runId, 'runId');
    _validateText(sourceOccurrenceKey, 'sourceOccurrenceKey');
    _validateText(reason, 'reason');
    if (!{'held', 'ready', 'excluded'}.contains(newStatus)) {
      throw ArgumentError.value(newStatus, 'newStatus');
    }
    if (!{'authenticated', 'local_operator', 'system'}.contains(actorSource)) {
      throw ArgumentError.value(actorSource, 'actorSource');
    }
    if (actorSource != 'system' && actorId == null) {
      throw ArgumentError('Operator transitions require an actor ID.');
    }
    if (actorId != null) _validateText(actorId, 'actorId');

    return _serialize(
      () => _transaction(() async {
        final run = await _database
            .customSelect(
              'SELECT status FROM legacy_invoice_import_runs WHERE run_id = ?',
              variables: [Variable.withString(runId)],
            )
            .getSingleOrNull();
        if (run == null ||
            !{
              'prepared',
              'executing',
              'execution_blocked',
            }.contains(run.read<String>('status'))) {
          throw StateError(
            'Run status does not permit operator occurrence changes.',
          );
        }
        final row = await _database
            .customSelect(
              'SELECT * FROM legacy_invoice_import_occurrences '
              'WHERE run_id = ? AND source_occurrence_key = ?',
              variables: [
                Variable.withString(runId),
                Variable.withString(sourceOccurrenceKey),
              ],
            )
            .getSingleOrNull();
        if (row == null) throw ArgumentError('Unknown source occurrence.');
        final current = row.read<String>('execution_status');
        final allowed =
            current == 'ready' && newStatus == 'held' ||
            current == 'held' && newStatus == 'excluded' ||
            current == 'held' &&
                newStatus == 'ready' &&
                (row
                        .read<String?>('hold_or_exclusion_reason')
                        ?.startsWith('operator:') ??
                    false);
        if (!allowed) {
          throw StateError(
            'Invalid occurrence transition: $current -> $newStatus.',
          );
        }
        if (newStatus == 'ready') {
          await _validateEffectivePartyDecision(row.data);
        }
        final now = _nowMillis();
        final storedReason = newStatus == 'ready' ? null : 'operator:$reason';
        await _database.customStatement(
          'UPDATE legacy_invoice_import_occurrences SET execution_status = ?, '
          'hold_or_exclusion_reason = ?, updated_at = ? '
          'WHERE run_id = ? AND source_occurrence_key = ?',
          [newStatus, storedReason, now, runId, sourceOccurrenceKey],
        );
        final eventType = switch ((current, newStatus)) {
          ('ready', 'held') => 'hold',
          ('held', 'ready') => 'release_hold',
          ('held', 'excluded') => 'exclude',
          _ => throw StateError('Unsupported occurrence transition.'),
        };
        await _database.customStatement(
          'INSERT INTO legacy_invoice_import_events (event_id, run_id, '
          'source_occurrence_key, event_type, actor_id, actor_source, occurred_at, '
          'reason, details_json) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            _uuid.v4(),
            runId,
            sourceOccurrenceKey,
            eventType,
            actorId,
            actorSource,
            now,
            reason,
            jsonEncode({'from': current, 'to': newStatus}),
          ],
        );
      }),
    );
  }

  Future<void> transitionRunStatus({
    required String runId,
    required String newStatus,
  }) {
    _validateText(runId, 'runId');
    if (!_runStatuses.contains(newStatus)) {
      throw ArgumentError.value(newStatus, 'newStatus');
    }
    return _serialize(
      () => _transaction(() async {
        final row = await _database
            .customSelect(
              'SELECT status FROM legacy_invoice_import_runs WHERE run_id = ?',
              variables: [Variable.withString(runId)],
            )
            .getSingleOrNull();
        if (row == null) throw StateError('Import run does not exist.');
        final current = row.read<String>('status');
        if (current == newStatus) return;
        const transitions = {
          'prepared': {'executing', 'execution_blocked', 'aborted'},
          'executing': {'execution_blocked', 'execution_complete', 'aborted'},
          'execution_blocked': {'executing', 'aborted'},
          'execution_complete': {'reconciling', 'aborted'},
          'reconciling': {'reconciliation_failed', 'reconciled', 'aborted'},
          'reconciliation_failed': {'reconciling', 'aborted'},
          'reconciled': {'accepted', 'aborted'},
          'accepted': <String>{},
          'aborted': <String>{},
        };
        if (!(transitions[current]?.contains(newStatus) ?? false)) {
          throw StateError('Invalid run transition: $current -> $newStatus.');
        }
        if (newStatus == 'aborted') {
          final active = await _database
              .customSelect(
                'SELECT COUNT(*) AS count FROM legacy_invoice_import_occurrences '
                'WHERE run_id = ? AND execution_status = \'claimed\'',
                variables: [Variable.withString(runId)],
              )
              .getSingle();
          if (active.read<int>('count') != 0) {
            throw StateError(
              'A run cannot be aborted while claims are active.',
            );
          }
        }
        if (newStatus == 'execution_complete') {
          final remaining = await _database
              .customSelect(
                'SELECT COUNT(*) AS count FROM legacy_invoice_import_occurrences '
                'WHERE run_id = ? AND execution_status IN '
                '(\'preflighted\', \'ready\', \'claimed\', \'retryable_failure\')',
                variables: [Variable.withString(runId)],
              )
              .getSingle();
          if (remaining.read<int>('count') != 0) {
            throw StateError('Run still has occurrences awaiting execution.');
          }
        }
        if (newStatus == 'reconciled' || newStatus == 'accepted') {
          final failures = await _database
              .customSelect(
                'SELECT COUNT(*) AS count FROM legacy_invoice_import_occurrences '
                'WHERE run_id = ? AND execution_status != \'reconciled\' '
                'AND execution_status != \'excluded\'',
                variables: [Variable.withString(runId)],
              )
              .getSingle();
          if (failures.read<int>('count') != 0) {
            throw StateError(
              'Run cannot be reconciled or accepted before every included occurrence is reconciled.',
            );
          }
        }
        await _database.customStatement(
          'UPDATE legacy_invoice_import_runs SET status = ?, updated_at = ? WHERE run_id = ?',
          [newStatus, _nowMillis(), runId],
        );
      }),
    );
  }

  Future<void> _validateEffectivePartyDecision(
    Map<String, Object?> occurrence,
  ) async {
    final runId = occurrence['party_review_run_id'] as String?;
    final decisionId = occurrence['party_review_decision_id'] as String?;
    final key = occurrence['source_occurrence_key'] as String;
    if (runId == null || decisionId == null) {
      throw StateError('Occurrence has no effective party-review decision.');
    }
    final decision = await _database
        .customSelect(
          'SELECT action, resolved_party_id, resolved_party_role, expected_role, sequence '
          'FROM legacy_party_review_decisions WHERE decision_id = ? AND run_id = ? '
          'AND source_occurrence_key = ?',
          variables: [
            Variable.withString(decisionId),
            Variable.withString(runId),
            Variable.withString(key),
          ],
        )
        .getSingleOrNull();
    if (decision == null || decision.read<String>('action') == 'keepHeld') {
      throw StateError('Effective party-review decision is no longer valid.');
    }
    final latest = await _database
        .customSelect(
          'SELECT MAX(sequence) AS latest_sequence FROM legacy_party_review_decisions '
          'WHERE run_id = ? AND source_occurrence_key = ?',
          variables: [Variable.withString(runId), Variable.withString(key)],
        )
        .getSingle();
    if (decision.read<int>('sequence') != latest.read<int>('latest_sequence')) {
      throw StateError(
        'A newer party-review decision superseded the registered decision.',
      );
    }
    final partyId = decision.read<String?>('resolved_party_id');
    final role = decision.read<String?>('resolved_party_role');
    if (partyId == null ||
        role == null ||
        role != decision.read<String?>('expected_role')) {
      throw StateError('Party-review decision has no complete party identity.');
    }
    final partyRole = await _database
        .customSelect(
          'SELECT 1 AS present FROM party_roles WHERE party_id = ? AND role = ?',
          variables: [Variable.withString(partyId), Variable.withString(role)],
        )
        .getSingleOrNull();
    if (partyRole == null) {
      throw StateError('Resolved party no longer has the required role.');
    }
  }

  Future<void> _recordAbandonedClaim(QueryRow row, int now) async {
    final runId = row.read<String>('run_id');
    final key = row.read<String>('source_occurrence_key');
    final attemptNumber = row.read<int>('current_attempt_number');
    final tokenHash = row.read<String?>('active_claim_token_hash');
    final startedAt = row.read<int?>('active_attempt_started_at');
    if (tokenHash == null || startedAt == null || attemptNumber <= 0) {
      throw StateError(
        'Claim projection is incomplete; refusing unsafe recovery.',
      );
    }
    await _insertAttempt(
      runId: runId,
      sourceOccurrenceKey: key,
      attemptNumber: attemptNumber,
      claimTokenHash: tokenHash,
      workerId: 'expired-claim-recovery',
      startedAt: startedAt,
      completedAt: now < startedAt ? startedAt : now,
      outcome: 'abandoned',
      errorCode: 'claim_expired',
      diagnostic: 'Lease expired before the attempt was completed.',
    );
    await _database.customStatement(
      'UPDATE legacy_invoice_import_occurrences SET execution_status = \'retryable_failure\', '
      'active_claim_token_hash = NULL, active_claim_expires_at = NULL, '
      'active_attempt_started_at = NULL, last_error_code = \'claim_expired\', updated_at = ? '
      'WHERE run_id = ? AND source_occurrence_key = ?',
      [now, runId, key],
    );
  }

  Future<void> _insertAttempt({
    required String runId,
    required String sourceOccurrenceKey,
    required int attemptNumber,
    required String claimTokenHash,
    required String workerId,
    required int startedAt,
    required int completedAt,
    required String outcome,
    String? errorCode,
    String? diagnostic,
  }) async {
    final attemptKey =
        'legacy-invoice-import:$runId:$sourceOccurrenceKey:$attemptNumber';
    await _database.customStatement(
      'INSERT INTO legacy_invoice_import_attempts (attempt_id, run_id, source_occurrence_key, '
      'attempt_number, attempt_idempotency_key, claim_token_hash, worker_id, started_at, '
      'completed_at, outcome, error_code, diagnostic) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        _uuid.v4(),
        runId,
        sourceOccurrenceKey,
        attemptNumber,
        attemptKey,
        claimTokenHash,
        workerId,
        startedAt,
        completedAt,
        outcome,
        errorCode,
        diagnostic,
      ],
    );
  }

  int _nowMillis() => _clock().toUtc().millisecondsSinceEpoch;

  static bool _isSha256(String value) =>
      RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(value);

  static void _validateText(String value, String name) {
    if (value.trim().isEmpty) throw ArgumentError.value(value, name);
  }

  static void _validatePositive(int value, String name) {
    if (value <= 0) throw ArgumentError.value(value, name);
  }

  static void _validateNonNegative(int value, String name) {
    if (value < 0) throw ArgumentError.value(value, name);
  }
}
