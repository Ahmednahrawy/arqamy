import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/features/payment_ledger/data/legacy_invoice_occurrence_import_planner.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

enum LegacyInvoiceOccurrenceReconciliationDisposition {
  imported,
  held,
  excluded,
  unresolved,
}

class LegacyInvoiceReconciliationFinding {
  const LegacyInvoiceReconciliationFinding({
    required this.code,
    required this.message,
    this.sourceOccurrenceKey,
    this.destinationInvoiceId,
  });

  final String code;
  final String message;
  final String? sourceOccurrenceKey;
  final String? destinationInvoiceId;
}

class LegacyInvoiceOccurrenceReconciliationReport {
  const LegacyInvoiceOccurrenceReconciliationReport({
    required this.runId,
    required this.snapshotSha256,
    required this.sourceOccurrenceCount,
    required this.registeredOccurrenceCount,
    required this.importedCount,
    required this.heldCount,
    required this.excludedCount,
    required this.unresolvedCount,
    required this.findings,
    required this.sqliteIntegrityOk,
    required this.foreignKeyIntegrityOk,
  });

  final String runId;
  final String snapshotSha256;
  final int sourceOccurrenceCount;
  final int registeredOccurrenceCount;
  final int importedCount;
  final int heldCount;
  final int excludedCount;
  final int unresolvedCount;
  final List<LegacyInvoiceReconciliationFinding> findings;
  final bool sqliteIntegrityOk;
  final bool foreignKeyIntegrityOk;

  bool get isConsistent =>
      findings.isEmpty && sqliteIntegrityOk && foreignKeyIntegrityOk;

  /// A clean report can still be incomplete while ready or failed occurrences
  /// remain unresolved. Held and excluded occurrences are accounted for.
  bool get isComplete => unresolvedCount == 0;

  bool get passed => isConsistent && isComplete;
}

/// Read-only reconciliation of one registered D4 run against its immutable
/// raw snapshot, occurrence plan, journal state, and Drift destinations.
///
/// This service never changes run/occurrence status, writes audit events,
/// mutates SharedPreferences, or creates accounting/ledger records.
class LegacyInvoiceOccurrenceReconciliationService {
  LegacyInvoiceOccurrenceReconciliationService(this._database);

  final AppDatabase _database;

  Future<LegacyInvoiceOccurrenceReconciliationReport> reconcile({
    required String runId,
    required File snapshotFile,
    required LegacyInvoiceOccurrenceImportPlan plan,
  }) async {
    if (runId.trim().isEmpty) throw ArgumentError.value(runId, 'runId');
    final findings = <LegacyInvoiceReconciliationFinding>[];
    void add(String code, String message, {String? key, String? invoiceId}) {
      findings.add(
        LegacyInvoiceReconciliationFinding(
          code: code,
          message: message,
          sourceOccurrenceKey: key,
          destinationInvoiceId: invoiceId,
        ),
      );
    }

    final bytes = await snapshotFile.readAsBytes();
    final snapshotDigest = sha256.convert(bytes).toString();
    final snapshotText = utf8.decode(bytes, allowMalformed: false);
    final rawRecords = _extractTopLevelArrayRecords(snapshotText);

    final run = await _database
        .customSelect(
          'SELECT * FROM legacy_invoice_import_runs WHERE run_id = ?',
          variables: [Variable.withString(runId)],
        )
        .getSingleOrNull();
    if (run == null) throw StateError('Import run does not exist.');

    final registeredSnapshotSha256 = run.read<String>('snapshot_sha256');
    if (registeredSnapshotSha256 != snapshotDigest ||
        run.read<int>('snapshot_byte_length') != bytes.length ||
        run.read<int>('snapshot_source_exists') != 1) {
      add(
        'snapshot_mismatch',
        'The supplied raw snapshot does not match the run digest, byte length, or source-exists flag.',
      );
    }
    if (plan.snapshotSha256 != snapshotDigest ||
        plan.versions.migrationVersion != run.read<int>('migration_version') ||
        plan.versions.preflightVersion != run.read<int>('preflight_version') ||
        plan.versions.mappingContractVersion !=
            run.read<int>('mapping_contract_version')) {
      add(
        'plan_contract_mismatch',
        'The occurrence plan does not match the registered snapshot and processing contract.',
      );
    }
    if (rawRecords.length != plan.occurrences.length) {
      add(
        'plan_source_count_mismatch',
        'The plan occurrence count differs from the raw snapshot occurrence count.',
      );
    }

    final registered = await _database
        .customSelect(
          'SELECT * FROM legacy_invoice_import_occurrences '
          'WHERE run_id = ? ORDER BY source_index',
          variables: [Variable.withString(runId)],
        )
        .get();
    final registeredByKey = <String, QueryRow>{};
    final registeredIndexes = <int>{};
    for (final row in registered) {
      final key = row.read<String>('source_occurrence_key');
      final sourceIndex = row.read<int>('source_index');
      if (registeredByKey.containsKey(key)) {
        add(
          'duplicate_registered_key',
          'A source occurrence key is registered more than once.',
          key: key,
        );
      }
      if (!registeredIndexes.add(sourceIndex)) {
        add(
          'duplicate_source_index',
          'A source index is registered more than once.',
          key: key,
        );
      }
      registeredByKey[key] = row;
    }

    final planByKey = <String, LegacyInvoiceOccurrencePlanItem>{};
    for (final item in plan.occurrences) {
      if (planByKey.containsKey(item.sourceOccurrenceKey)) {
        add(
          'duplicate_plan_key',
          'The plan contains a duplicate source occurrence key.',
          key: item.sourceOccurrenceKey,
        );
      }
      planByKey[item.sourceOccurrenceKey] = item;
      final index = item.sourceIndex;
      if (index < 0 || index >= rawRecords.length) {
        add(
          'source_index_out_of_range',
          'The plan source index is outside the raw snapshot.',
          key: item.sourceOccurrenceKey,
        );
        continue;
      }
      final raw = rawRecords[index];
      final digest = sha256.convert(utf8.encode(raw)).toString();
      final expectedKey =
          'v${item.occurrenceIdentityVersion}:$snapshotDigest:$index:$digest';
      if (raw != item.rawJson ||
          digest != item.recordSha256 ||
          expectedKey != item.sourceOccurrenceKey) {
        add(
          'source_occurrence_identity_mismatch',
          'The raw source fragment does not match the planned occurrence identity.',
          key: item.sourceOccurrenceKey,
        );
      }
    }

    var importedCount = 0;
    var heldCount = 0;
    var excludedCount = 0;
    var unresolvedCount = 0;
    final importedInvoiceIds = <String>{};

    for (final entry in planByKey.entries) {
      final key = entry.key;
      final item = entry.value;
      final occurrence = registeredByKey[key];
      if (occurrence == null) {
        add(
          'missing_registered_occurrence',
          'A source occurrence has no journal registration.',
          key: key,
        );
        unresolvedCount++;
        continue;
      }
      if (occurrence.read<int>('source_index') != item.sourceIndex ||
          occurrence.read<String>('record_sha256') != item.recordSha256 ||
          occurrence.read<String?>('legacy_invoice_id') !=
              item.legacyInvoiceId ||
          occurrence.read<String?>('legacy_invoice_serial') != item.serial) {
        add(
          'registered_occurrence_mismatch',
          'Registered occurrence identity or legacy metadata differs from the plan.',
          key: key,
        );
      }

      final status = occurrence.read<String>('execution_status');
      final attempts = await _database
          .customSelect(
            'SELECT attempt_number, outcome, attempt_idempotency_key '
            'FROM legacy_invoice_import_attempts '
            'WHERE run_id = ? AND source_occurrence_key = ? ORDER BY attempt_number',
            variables: [Variable.withString(runId), Variable.withString(key)],
          )
          .get();
      final currentAttemptNumber = occurrence.read<int>(
        'current_attempt_number',
      );
      if (attempts.length != currentAttemptNumber) {
        add(
          'attempt_count_mismatch',
          'The attempt history length differs from the occurrence attempt counter.',
          key: key,
        );
      }
      for (
        var attemptIndex = 0;
        attemptIndex < attempts.length;
        attemptIndex++
      ) {
        final attempt = attempts[attemptIndex];
        final attemptNumber = attempt.read<int>('attempt_number');
        final expectedIdempotencyKey =
            'legacy-invoice-import:$runId:$key:$attemptNumber';
        if (attemptNumber != attemptIndex + 1 ||
            attempt.read<String>('attempt_idempotency_key') !=
                expectedIdempotencyKey) {
          add(
            'attempt_history_mismatch',
            'Attempt numbering or idempotency identity is not a contiguous, occurrence-scoped sequence.',
            key: key,
          );
        }
      }
      final mapping = await _database
          .customSelect(
            'SELECT * FROM legacy_invoice_occurrence_mappings WHERE source_occurrence_key = ?',
            variables: [Variable.withString(key)],
          )
          .getSingleOrNull();
      final destinationId = occurrence.read<String?>('destination_invoice_id');

      if (status == 'imported') {
        importedCount++;
        if (mapping == null) {
          add(
            'imported_without_mapping',
            'The occurrence is marked imported but has no unique occurrence mapping.',
            key: key,
            invoiceId: destinationId,
          );
          continue;
        }
        final mappedInvoiceId = mapping.read<String>('destination_invoice_id');
        importedInvoiceIds.add(mappedInvoiceId);
        if (destinationId != mappedInvoiceId ||
            mapping.read<String>('import_run_id') != runId ||
            mapping.read<String>('source_snapshot_sha256') !=
                registeredSnapshotSha256 ||
            mapping.read<int>('occurrence_identity_version') !=
                item.occurrenceIdentityVersion ||
            mapping.read<int>('source_index') != item.sourceIndex ||
            mapping.read<String>('record_sha256') != item.recordSha256 ||
            mapping.read<int>('migration_version') != item.migrationVersion ||
            mapping.read<int>('mapping_contract_version') !=
                item.mappingContractVersion) {
          add(
            'mapping_metadata_mismatch',
            'The occurrence mapping metadata does not match the registered source occurrence.',
            key: key,
            invoiceId: mappedInvoiceId,
          );
          continue;
        }
        if (item.draft == null) {
          add(
            'imported_without_ready_draft',
            'An imported occurrence has no ready destination draft in the supplied plan.',
            key: key,
            invoiceId: mappedInvoiceId,
          );
          continue;
        }
        await _verifyDestination(
          invoiceId: mappedInvoiceId,
          key: key,
          item: item,
          mapping: mapping,
          findings: findings,
        );
      } else if (status == 'held') {
        heldCount++;
        if (mapping != null || destinationId != null) {
          add(
            'held_occurrence_has_destination',
            'A held occurrence unexpectedly has a destination mapping or invoice ID.',
            key: key,
            invoiceId: destinationId,
          );
        }
        final invoice = await _database
            .customSelect(
              'SELECT invoice_id FROM invoices WHERE legacy_record_key = ?',
              variables: [Variable.withString(key)],
            )
            .getSingleOrNull();
        if (invoice != null) {
          add(
            'held_occurrence_has_invoice',
            'A held occurrence has a destination invoice without an imported state.',
            key: key,
            invoiceId: invoice.read<String>('invoice_id'),
          );
        }
      } else if (status == 'excluded') {
        excludedCount++;
        if (mapping != null || destinationId != null) {
          add(
            'excluded_occurrence_has_destination',
            'An excluded occurrence unexpectedly has a destination mapping or invoice ID.',
            key: key,
            invoiceId: destinationId,
          );
        }
        final invoice = await _database
            .customSelect(
              'SELECT invoice_id FROM invoices WHERE legacy_record_key = ?',
              variables: [Variable.withString(key)],
            )
            .getSingleOrNull();
        if (invoice != null) {
          add(
            'excluded_occurrence_has_invoice',
            'An excluded occurrence has a destination invoice.',
            key: key,
            invoiceId: invoice.read<String>('invoice_id'),
          );
        }
      } else {
        unresolvedCount++;
        if (mapping != null || destinationId != null) {
          add(
            'unresolved_occurrence_has_mapping',
            'An unresolved occurrence unexpectedly has a completed destination mapping.',
            key: key,
            invoiceId: destinationId,
          );
        }
        final invoice = await _database
            .customSelect(
              'SELECT invoice_id FROM invoices WHERE legacy_record_key = ?',
              variables: [Variable.withString(key)],
            )
            .getSingleOrNull();
        if (invoice != null) {
          add(
            'unresolved_occurrence_has_invoice',
            'An unresolved occurrence has a destination invoice without a verified imported mapping.',
            key: key,
            invoiceId: invoice.read<String>('invoice_id'),
          );
        }
      }
    }

    for (final key in registeredByKey.keys) {
      if (!planByKey.containsKey(key)) {
        add(
          'unplanned_registered_occurrence',
          'The journal contains an occurrence absent from the supplied plan.',
          key: key,
        );
      }
    }
    if (registered.length != rawRecords.length ||
        registeredByKey.length != rawRecords.length) {
      add(
        'registered_source_count_mismatch',
        'The registered journal occurrence count does not equal the raw snapshot occurrence count.',
      );
    }
    for (var i = 0; i < rawRecords.length; i++) {
      if (!registeredIndexes.contains(i)) {
        add(
          'unregistered_source_index',
          'The raw snapshot contains a source index with no registered occurrence.',
        );
      }
    }

    final mappedOutsideRun = await _database
        .customSelect(
          'SELECT source_occurrence_key, import_run_id, destination_invoice_id '
          'FROM legacy_invoice_occurrence_mappings WHERE import_run_id = ?',
          variables: [Variable.withString(runId)],
        )
        .get();
    if (mappedOutsideRun.length != importedCount) {
      add(
        'mapping_count_mismatch',
        'The run mapping count differs from the number of imported occurrences.',
      );
    }

    for (final invoiceId in importedInvoiceIds) {
      final allocation = await _database
          .customSelect(
            'SELECT allocation_id FROM invoice_allocations WHERE invoice_id = ? LIMIT 1',
            variables: [Variable.withString(invoiceId)],
          )
          .getSingleOrNull();
      if (allocation != null) {
        add(
          'unexpected_invoice_allocation',
          'An imported historical invoice has an allocation; historical payment aggregates must not be converted into allocations.',
          invoiceId: invoiceId,
        );
      }
    }

    final integrityRows = await _database
        .customSelect('PRAGMA integrity_check')
        .get();
    final integrityMessages = integrityRows
        .map((row) => row.read<String>('integrity_check'))
        .toList(growable: false);
    final integrityOk =
        integrityMessages.length == 1 && integrityMessages.single == 'ok';
    if (!integrityOk) {
      add(
        'sqlite_integrity_failure',
        'SQLite integrity_check did not return exactly one ok result.',
      );
    }
    final foreignKeyRows = await _database
        .customSelect('PRAGMA foreign_key_check')
        .get();
    final foreignKeysOk = foreignKeyRows.isEmpty;
    if (!foreignKeysOk) {
      add(
        'foreign_key_integrity_failure',
        'SQLite foreign_key_check returned one or more violations.',
      );
    }

    return LegacyInvoiceOccurrenceReconciliationReport(
      runId: runId,
      snapshotSha256: snapshotDigest,
      sourceOccurrenceCount: rawRecords.length,
      registeredOccurrenceCount: registered.length,
      importedCount: importedCount,
      heldCount: heldCount,
      excludedCount: excludedCount,
      unresolvedCount: unresolvedCount,
      findings: List.unmodifiable(findings),
      sqliteIntegrityOk: integrityOk,
      foreignKeyIntegrityOk: foreignKeysOk,
    );
  }

  Future<void> _verifyDestination({
    required String invoiceId,
    required String key,
    required LegacyInvoiceOccurrencePlanItem item,
    required QueryRow mapping,
    required List<LegacyInvoiceReconciliationFinding> findings,
  }) async {
    void add(String code, String message) {
      findings.add(
        LegacyInvoiceReconciliationFinding(
          code: code,
          message: message,
          sourceOccurrenceKey: key,
          destinationInvoiceId: invoiceId,
        ),
      );
    }

    final draft = item.draft!;
    final invoice = await _database
        .customSelect(
          'SELECT * FROM invoices WHERE invoice_id = ?',
          variables: [Variable.withString(invoiceId)],
        )
        .getSingleOrNull();
    if (invoice == null) {
      add(
        'mapped_invoice_missing',
        'The mapped destination invoice does not exist.',
      );
      return;
    }
    if (invoice.read<String?>('legacy_record_key') != key ||
        invoice.read<String?>('legacy_invoice_id') != draft.legacyInvoiceId ||
        invoice.read<String?>('source_json') != item.rawJson ||
        invoice.read<String>('invoice_serial') != draft.serial ||
        invoice.read<String?>('party_id') != draft.partyId ||
        invoice.read<String?>('party_role') != draft.partyRole?.name ||
        invoice.read<String?>('currency_code') != draft.currencyCode ||
        invoice.read<String>('action') != draft.action.name ||
        invoice.read<String?>('legacy_action') != draft.legacyAction ||
        invoice.read<int?>('total_minor') != draft.totalMinor ||
        invoice.read<String?>('legacy_total_value') != draft.legacyTotalValue ||
        invoice.read<String?>('legacy_paid_value') != draft.legacyPaidValue ||
        invoice.read<String?>('legacy_remaining_value') !=
            draft.legacyRemainingValue ||
        invoice.read<int?>('issued_at') !=
            draft.issuedAt?.toUtc().millisecondsSinceEpoch) {
      add(
        'destination_invoice_value_mismatch',
        'Stored invoice fields differ from the planned source-to-destination mapping.',
      );
    }

    final lines = await _database
        .customSelect(
          'SELECT * FROM invoice_lines WHERE invoice_id = ? ORDER BY line_index',
          variables: [Variable.withString(invoiceId)],
        )
        .get();
    if (lines.length != draft.lines.length) {
      add(
        'destination_line_count_mismatch',
        'The destination invoice line count differs from the planned source.',
      );
    }
    final count = lines.length < draft.lines.length
        ? lines.length
        : draft.lines.length;
    for (var index = 0; index < count; index++) {
      final stored = lines[index];
      final expected = draft.lines[index];
      if (stored.read<String>('invoice_id') != invoiceId ||
          stored.read<int>('line_index') != expected.lineIndex ||
          stored.read<String>('product_name') != expected.productName ||
          stored.read<String?>('quantity_decimal') !=
              expected.quantityDecimal ||
          stored.read<String?>('package_weight_decimal') !=
              expected.packageWeightDecimal ||
          stored.read<int?>('package_count') != expected.packageCount ||
          stored.read<String?>('unit_price_decimal') !=
              expected.unitPriceDecimal ||
          stored.read<int?>('line_total_minor') != expected.lineTotalMinor ||
          stored.read<String?>('currency_code') != expected.currencyCode ||
          stored.read<String?>('source_json') != expected.sourceJson) {
        add(
          'destination_line_value_mismatch',
          'Destination invoice line $index differs from its exact planned source fragment or mapped values.',
        );
      }
    }

    final accountId = invoice.read<String?>('financial_account_id');
    if (accountId == null) {
      add(
        'destination_account_missing',
        'The imported invoice has no financial account.',
      );
    } else {
      final account = await _database
          .customSelect(
            'SELECT party_id, role, currency_code FROM financial_accounts WHERE account_id = ?',
            variables: [Variable.withString(accountId)],
          )
          .getSingleOrNull();
      if (account == null ||
          account.read<String>('party_id') != draft.partyId ||
          account.read<String>('role') != draft.partyRole?.name ||
          account.read<String>('currency_code') != draft.currencyCode) {
        add(
          'destination_account_mismatch',
          'The invoice financial account does not match its resolved party role and currency.',
        );
      }
    }

    final role = await _database
        .customSelect(
          'SELECT 1 AS present FROM party_roles WHERE party_id = ? AND role = ?',
          variables: [
            Variable.withString(draft.partyId!),
            Variable.withString(draft.partyRole!.name),
          ],
        )
        .getSingleOrNull();
    if (role == null) {
      add(
        'destination_party_role_missing',
        'The resolved party no longer has the required role.',
      );
    }

    final fingerprint = _storedFingerprint(invoice.data, lines);
    if (fingerprint != mapping.read<String>('destination_fingerprint')) {
      add(
        'destination_fingerprint_mismatch',
        'The destination invoice and ordered lines do not match the immutable mapping fingerprint.',
      );
    }
    final attempts = await _database
        .customSelect(
          'SELECT attempt_number, outcome, destination_invoice_id, destination_fingerprint, attempt_idempotency_key '
          'FROM legacy_invoice_import_attempts '
          'WHERE run_id = ? AND source_occurrence_key = ? ORDER BY attempt_number',
          variables: [
            Variable.withString(mapping.read<String>('import_run_id')),
            Variable.withString(key),
          ],
        )
        .get();
    final successful = attempts
        .where(
          (row) => {
            'imported',
            'already_imported',
          }.contains(row.read<String>('outcome')),
        )
        .toList(growable: false);
    if (successful.length != 1 ||
        successful.single.read<String?>('destination_invoice_id') !=
            invoiceId ||
        successful.single.read<String?>('destination_fingerprint') !=
            fingerprint) {
      add(
        'successful_attempt_mismatch',
        'The occurrence must have exactly one successful attempt matching its mapped destination.',
      );
    }
    for (final attempt in attempts) {
      final number = attempt.read<int>('attempt_number');
      final expectedKey =
          'legacy-invoice-import:${mapping.read<String>('import_run_id')}:$key:$number';
      if (attempt.read<String>('attempt_idempotency_key') != expectedKey) {
        add(
          'attempt_idempotency_mismatch',
          'An attempt idempotency key does not match its run, occurrence, and attempt number.',
        );
      }
    }
  }

  String _storedFingerprint(
    Map<String, Object?> invoice,
    List<QueryRow> lines,
  ) {
    final payload = <String, Object?>{
      'serial': invoice['invoice_serial'],
      'legacyRecordKey': invoice['legacy_record_key'],
      'legacyInvoiceId': invoice['legacy_invoice_id'],
      'sourceJson': invoice['source_json'],
      'partyId': invoice['party_id'],
      'partyRole': invoice['party_role'],
      'financialAccountId': invoice['financial_account_id'],
      'currencyCode': invoice['currency_code'],
      'action': invoice['action'],
      'legacyAction': invoice['legacy_action'],
      'totalMinor': invoice['total_minor'],
      'legacyTotalValue': invoice['legacy_total_value'],
      'legacyPaidValue': invoice['legacy_paid_value'],
      'legacyRemainingValue': invoice['legacy_remaining_value'],
      'issuedAt': invoice['issued_at'],
      'lines': [
        for (final line in lines)
          {
            'lineIndex': line.read<int>('line_index'),
            'productName': line.read<String>('product_name'),
            'quantityDecimal': line.read<String?>('quantity_decimal'),
            'packageWeightDecimal': line.read<String?>(
              'package_weight_decimal',
            ),
            'packageCount': line.read<int?>('package_count'),
            'unitPriceDecimal': line.read<String?>('unit_price_decimal'),
            'lineTotalMinor': line.read<int?>('line_total_minor'),
            'currencyCode': line.read<String?>('currency_code'),
            'sourceJson': line.read<String?>('source_json'),
          },
      ],
    };
    return sha256.convert(utf8.encode(jsonEncode(payload))).toString();
  }

  static List<String> _extractTopLevelArrayRecords(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! List) {
      throw const FormatException('Snapshot root must be a JSON array.');
    }
    var index = 0;
    while (index < source.length && _isWhitespace(source.codeUnitAt(index))) {
      index++;
    }
    if (index >= source.length || source.codeUnitAt(index) != 0x5b) {
      throw const FormatException('Snapshot root must be a JSON array.');
    }
    index++;
    final records = <String>[];
    while (true) {
      while (index < source.length &&
          (_isWhitespace(source.codeUnitAt(index)) ||
              source.codeUnitAt(index) == 0x2c)) {
        index++;
      }
      if (index >= source.length) {
        throw const FormatException('Snapshot array is incomplete.');
      }
      if (source.codeUnitAt(index) == 0x5d) break;
      final start = index;
      index = _scanJsonValue(source, index);
      records.add(source.substring(start, index));
      while (index < source.length && _isWhitespace(source.codeUnitAt(index))) {
        index++;
      }
      if (index < source.length && source.codeUnitAt(index) == 0x2c) {
        index++;
      } else if (index < source.length && source.codeUnitAt(index) == 0x5d) {
        break;
      } else {
        throw const FormatException('Snapshot array separator is invalid.');
      }
    }
    if (records.length != decoded.length) {
      throw const FormatException('Snapshot occurrence scan was inconsistent.');
    }
    return records;
  }

  static int _scanJsonValue(String source, int start) {
    final first = source.codeUnitAt(start);
    if (first == 0x7b || first == 0x5b) {
      var depth = 0;
      var inString = false;
      var escaped = false;
      for (var i = start; i < source.length; i++) {
        final unit = source.codeUnitAt(i);
        if (inString) {
          if (escaped) {
            escaped = false;
          } else if (unit == 0x5c) {
            escaped = true;
          } else if (unit == 0x22) {
            inString = false;
          }
          continue;
        }
        if (unit == 0x22) {
          inString = true;
        } else if (unit == 0x7b || unit == 0x5b) {
          depth++;
        } else if (unit == 0x7d || unit == 0x5d) {
          depth--;
          if (depth == 0) return i + 1;
        }
      }
      throw const FormatException(
        'Snapshot contains an incomplete JSON value.',
      );
    }
    if (first == 0x22) {
      var escaped = false;
      for (var i = start + 1; i < source.length; i++) {
        final unit = source.codeUnitAt(i);
        if (escaped) {
          escaped = false;
        } else if (unit == 0x5c) {
          escaped = true;
        } else if (unit == 0x22) {
          return i + 1;
        }
      }
      throw const FormatException('Snapshot contains an incomplete string.');
    }
    var end = start;
    while (end < source.length &&
        source.codeUnitAt(end) != 0x2c &&
        source.codeUnitAt(end) != 0x5d) {
      end++;
    }
    while (end > start && _isWhitespace(source.codeUnitAt(end - 1))) {
      end--;
    }
    if (end == start) throw const FormatException('Snapshot value is empty.');
    return end;
  }

  static bool _isWhitespace(int unit) =>
      unit == 0x20 || unit == 0x09 || unit == 0x0a || unit == 0x0d;
}
