import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/features/payment_ledger/data/ledger_foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

enum LegacyInvoiceAtomicImportStatus { imported, alreadyImported }

class LegacyInvoiceAtomicImportResult {
  const LegacyInvoiceAtomicImportResult({
    required this.status,
    required this.invoiceId,
    required this.destinationFingerprint,
  });

  final LegacyInvoiceAtomicImportStatus status;
  final String invoiceId;
  final String destinationFingerprint;
}

/// Imports exactly one registered source occurrence. All business and journal
/// writes are committed in the same SQLite transaction.
class LegacyInvoiceAtomicImporter {
  LegacyInvoiceAtomicImporter(
    this._database, {
    Uuid uuid = const Uuid(),
    DateTime Function()? clock,
  }) : _uuid = uuid,
       _clock = clock ?? DateTime.now;

  final AppDatabase _database;
  final Uuid _uuid;
  final DateTime Function() _clock;

  Future<LegacyInvoiceAtomicImportResult> importOccurrence({
    required String runId,
    required String sourceOccurrenceKey,
    required String claimToken,
    required String workerId,
    required File snapshotFile,
    required String rawOccurrenceJson,
    required int sourceIndex,
    required String recordSha256,
    required int occurrenceIdentityVersion,
    required int migrationVersion,
    required int preflightVersion,
    required int mappingContractVersion,
    required LedgerCurrency currency,
    required LedgerInvoiceDraft draft,
  }) async {
    _requireText(runId, 'runId');
    _requireText(sourceOccurrenceKey, 'sourceOccurrenceKey');
    _requireText(claimToken, 'claimToken');
    _requireText(workerId, 'workerId');
    if (currency.minorUnitScale != 2) {
      throw ArgumentError('Only two-decimal currencies are supported.');
    }
    if (draft.legacyRecordKey != sourceOccurrenceKey ||
        draft.partyId == null ||
        draft.partyRole == null ||
        draft.currencyCode != currency.code ||
        draft.totalMinor == null ||
        draft.lines.isEmpty) {
      throw ArgumentError('The invoice draft is incomplete or mismatched.');
    }
    if (sourceIndex < 0 ||
        occurrenceIdentityVersion <= 0 ||
        migrationVersion <= 0 ||
        preflightVersion <= 0 ||
        mappingContractVersion <= 0 ||
        !_isSha256(recordSha256)) {
      throw ArgumentError('Occurrence identity metadata is invalid.');
    }

    // Read once and keep the verified bytes in memory for the whole operation.
    // The stored run metadata, not caller-supplied booleans, is authoritative.
    final snapshotBytes = await snapshotFile.readAsBytes();
    final snapshotText = utf8.decode(snapshotBytes, allowMalformed: false);
    final snapshotDigest = sha256.convert(snapshotBytes).toString();
    final rawRecords = _extractTopLevelArrayRecords(snapshotText);
    if (sourceIndex >= rawRecords.length ||
        rawRecords[sourceIndex] != rawOccurrenceJson ||
        sha256.convert(utf8.encode(rawOccurrenceJson)).toString() !=
            recordSha256 ||
        'v$occurrenceIdentityVersion:$snapshotDigest:$sourceIndex:$recordSha256' !=
            sourceOccurrenceKey) {
      throw StateError(
        'Snapshot occurrence does not match the registered identity.',
      );
    }

    return _database.transaction(() async {
      final run = await _database
          .customSelect(
            'SELECT * FROM legacy_invoice_import_runs WHERE run_id = ?',
            variables: [Variable.withString(runId)],
          )
          .getSingleOrNull();
      if (run == null) throw StateError('Import run does not exist.');
      if (run.read<String>('snapshot_sha256') != snapshotDigest ||
          run.read<int>('snapshot_byte_length') != snapshotBytes.length ||
          run.read<int>('snapshot_source_exists') != 1 ||
          run.read<int>('occurrence_identity_version') !=
              occurrenceIdentityVersion ||
          run.read<int>('migration_version') != migrationVersion ||
          run.read<int>('preflight_version') != preflightVersion ||
          run.read<int>('mapping_contract_version') != mappingContractVersion) {
        throw StateError(
          'Snapshot or processing contract differs from the registered run.',
        );
      }
      if (!{'prepared', 'executing'}.contains(run.read<String>('status'))) {
        throw StateError('Run status does not permit importing.');
      }

      final occurrence = await _database
          .customSelect(
            'SELECT * FROM legacy_invoice_import_occurrences '
            'WHERE run_id = ? AND source_occurrence_key = ?',
            variables: [
              Variable.withString(runId),
              Variable.withString(sourceOccurrenceKey),
            ],
          )
          .getSingleOrNull();
      if (occurrence == null ||
          occurrence.read<int>('source_index') != sourceIndex ||
          occurrence.read<String>('record_sha256') != recordSha256 ||
          occurrence.read<String>('preflight_classification') != 'ready' ||
          occurrence.read<String?>('legacy_invoice_id') !=
              draft.legacyInvoiceId ||
          occurrence.read<String?>('legacy_invoice_serial') != draft.serial ||
          occurrence.read<String?>('party_review_run_id') !=
              run.read<String?>('party_review_run_id') ||
          draft.sourceJson != rawOccurrenceJson) {
        throw StateError('Registered occurrence metadata does not match.');
      }

      final existingMapping = await _database
          .customSelect(
            'SELECT * FROM legacy_invoice_occurrence_mappings '
            'WHERE source_occurrence_key = ?',
            variables: [Variable.withString(sourceOccurrenceKey)],
          )
          .getSingleOrNull();
      if (existingMapping != null) {
        return _verifyPreviouslyImported(
          mapping: existingMapping.data,
          occurrence: occurrence.data,
          runId: runId,
          sourceOccurrenceKey: sourceOccurrenceKey,
          snapshotDigest: snapshotDigest,
          sourceIndex: sourceIndex,
          recordSha256: recordSha256,
          occurrenceIdentityVersion: occurrenceIdentityVersion,
          migrationVersion: migrationVersion,
          mappingContractVersion: mappingContractVersion,
          draft: draft,
        );
      }

      final now = _clock().toUtc().millisecondsSinceEpoch;
      final claimHash = sha256.convert(utf8.encode(claimToken)).toString();
      if (occurrence.read<String>('execution_status') != 'claimed' ||
          occurrence.read<String?>('active_claim_token_hash') != claimHash ||
          occurrence.read<int?>('active_claim_expires_at') == null ||
          now >= occurrence.read<int>('active_claim_expires_at') ||
          occurrence.read<int?>('active_attempt_started_at') == null) {
        throw StateError('Claim is missing, expired, or no longer current.');
      }
      final attemptNumber = occurrence.read<int>('current_attempt_number');
      final startedAt = occurrence.read<int>('active_attempt_started_at');
      if (attemptNumber <= 0) {
        throw StateError('Claim attempt number is invalid.');
      }

      await _validateEffectivePartyDecision(occurrence.data, draft);

      final existingBySource = await _database
          .customSelect(
            'SELECT invoice_id FROM invoices WHERE legacy_record_key = ?',
            variables: [Variable.withString(sourceOccurrenceKey)],
          )
          .getSingleOrNull();
      final existingById = await _database
          .customSelect(
            'SELECT invoice_id FROM invoices WHERE invoice_id = ?',
            variables: [Variable.withString(draft.id)],
          )
          .getSingleOrNull();
      if (existingBySource != null || existingById != null) {
        throw StateError(
          'An invoice already exists without a verifiable occurrence mapping.',
        );
      }

      final storedCurrency = await _database
          .customSelect(
            'SELECT minor_unit_scale FROM currencies WHERE currency_code = ?',
            variables: [Variable.withString(currency.code)],
          )
          .getSingleOrNull();
      if (storedCurrency == null) {
        await _database.customStatement(
          'INSERT INTO currencies (currency_code, minor_unit_scale, display_name) '
          'VALUES (?, ?, ?)',
          [currency.code, currency.minorUnitScale, currency.displayName],
        );
      } else if (storedCurrency.read<int>('minor_unit_scale') !=
          currency.minorUnitScale) {
        throw StateError('Stored currency uses a different minor-unit scale.');
      }

      final role = draft.partyRole!.name;
      final partyId = draft.partyId!;
      final account = await _database
          .customSelect(
            'SELECT account_id FROM financial_accounts '
            'WHERE party_id = ? AND role = ? AND currency_code = ? '
            'ORDER BY created_at, account_id LIMIT 1',
            variables: [
              Variable.withString(partyId),
              Variable.withString(role),
              Variable.withString(currency.code),
            ],
          )
          .getSingleOrNull();
      final accountId = account?.read<String>('account_id') ?? _uuid.v4();
      if (account == null) {
        await _database.customStatement(
          'INSERT INTO financial_accounts '
          '(account_id, party_id, role, currency_code, created_at) '
          'VALUES (?, ?, ?, ?, ?)',
          [accountId, partyId, role, currency.code, now],
        );
      }

      final invoice = draft.withFinancialAccount(accountId);
      final fingerprint = _draftFingerprint(invoice);
      await _database
          .into(_database.invoices)
          .insert(
            InvoicesCompanion.insert(
              id: invoice.id,
              serial: invoice.serial,
              legacyRecordKey: Value(invoice.legacyRecordKey),
              legacyInvoiceId: Value(invoice.legacyInvoiceId),
              sourceJson: Value(invoice.sourceJson),
              partyId: Value(invoice.partyId),
              partyRole: Value(invoice.partyRole?.name),
              financialAccountId: Value(invoice.financialAccountId),
              currencyCode: Value(invoice.currencyCode),
              action: invoice.action.name,
              legacyAction: Value(invoice.legacyAction),
              totalMinor: Value(invoice.totalMinor),
              legacyTotalValue: Value(invoice.legacyTotalValue),
              legacyPaidValue: Value(invoice.legacyPaidValue),
              legacyRemainingValue: Value(invoice.legacyRemainingValue),
              issuedAt: Value(invoice.issuedAt),
              createdAt: DateTime.fromMillisecondsSinceEpoch(now, isUtc: true),
              updatedAt: DateTime.fromMillisecondsSinceEpoch(now, isUtc: true),
            ),
          );
      for (final line in invoice.lines) {
        await _database
            .into(_database.invoiceLines)
            .insert(
              InvoiceLinesCompanion.insert(
                id: line.id,
                invoiceId: invoice.id,
                lineIndex: line.lineIndex,
                productName: line.productName,
                quantityDecimal: Value(line.quantityDecimal),
                packageWeightDecimal: Value(line.packageWeightDecimal),
                packageCount: Value(line.packageCount),
                unitPriceDecimal: Value(line.unitPriceDecimal),
                lineTotalMinor: Value(line.lineTotalMinor),
                currencyCode: Value(line.currencyCode),
                sourceJson: Value(line.sourceJson),
              ),
            );
      }

      final completedAt = now < startedAt ? startedAt : now;
      final attemptKey =
          'legacy-invoice-import:$runId:$sourceOccurrenceKey:$attemptNumber';
      await _database.customStatement(
        'INSERT INTO legacy_invoice_import_attempts '
        '(attempt_id, run_id, source_occurrence_key, attempt_number, '
        'attempt_idempotency_key, claim_token_hash, worker_id, started_at, '
        'completed_at, outcome, destination_invoice_id, destination_fingerprint) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, \'imported\', ?, ?)',
        [
          _uuid.v4(),
          runId,
          sourceOccurrenceKey,
          attemptNumber,
          attemptKey,
          claimHash,
          workerId,
          startedAt,
          completedAt,
          invoice.id,
          fingerprint,
        ],
      );
      await _database.customStatement(
        'UPDATE legacy_invoice_import_occurrences SET '
        'execution_status = \'imported\', destination_invoice_id = ?, '
        'active_claim_token_hash = NULL, active_claim_expires_at = NULL, '
        'active_attempt_started_at = NULL, last_error_code = NULL, updated_at = ? '
        'WHERE run_id = ? AND source_occurrence_key = ?',
        [invoice.id, completedAt, runId, sourceOccurrenceKey],
      );
      await _database.customStatement(
        'INSERT INTO legacy_invoice_occurrence_mappings '
        '(source_occurrence_key, source_snapshot_sha256, occurrence_identity_version, '
        'source_index, record_sha256, migration_version, mapping_contract_version, '
        'import_run_id, destination_invoice_id, destination_fingerprint, imported_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          sourceOccurrenceKey,
          snapshotDigest,
          occurrenceIdentityVersion,
          sourceIndex,
          recordSha256,
          migrationVersion,
          mappingContractVersion,
          runId,
          invoice.id,
          fingerprint,
          completedAt,
        ],
      );

      return LegacyInvoiceAtomicImportResult(
        status: LegacyInvoiceAtomicImportStatus.imported,
        invoiceId: invoice.id,
        destinationFingerprint: fingerprint,
      );
    });
  }

  Future<LegacyInvoiceAtomicImportResult> _verifyPreviouslyImported({
    required Map<String, Object?> mapping,
    required Map<String, Object?> occurrence,
    required String runId,
    required String sourceOccurrenceKey,
    required String snapshotDigest,
    required int sourceIndex,
    required String recordSha256,
    required int occurrenceIdentityVersion,
    required int migrationVersion,
    required int mappingContractVersion,
    required LedgerInvoiceDraft draft,
  }) async {
    final invoiceId = mapping['destination_invoice_id'] as String;
    if (mapping['import_run_id'] != runId ||
        mapping['source_snapshot_sha256'] != snapshotDigest ||
        mapping['occurrence_identity_version'] != occurrenceIdentityVersion ||
        mapping['source_index'] != sourceIndex ||
        mapping['record_sha256'] != recordSha256 ||
        mapping['migration_version'] != migrationVersion ||
        mapping['mapping_contract_version'] != mappingContractVersion ||
        occurrence['execution_status'] != 'imported' ||
        occurrence['destination_invoice_id'] != invoiceId) {
      throw StateError(
        'Existing occurrence mapping conflicts with this import.',
      );
    }
    final invoice = await _database
        .customSelect(
          'SELECT * FROM invoices WHERE invoice_id = ?',
          variables: [Variable.withString(invoiceId)],
        )
        .getSingleOrNull();
    if (invoice == null ||
        invoice.read<String?>('legacy_record_key') != sourceOccurrenceKey) {
      throw StateError(
        'Mapped destination invoice is missing or inconsistent.',
      );
    }
    final lines = await _database
        .customSelect(
          'SELECT * FROM invoice_lines WHERE invoice_id = ? ORDER BY line_index',
          variables: [Variable.withString(invoiceId)],
        )
        .get();
    final storedFingerprint = _storedFingerprint(invoice.data, lines);
    final expectedFingerprint = _draftFingerprint(
      draft.withFinancialAccount(invoice.read<String>('financial_account_id')),
    );
    if (storedFingerprint != mapping['destination_fingerprint'] ||
        storedFingerprint != expectedFingerprint) {
      throw StateError(
        'Existing destination invoice does not match the source draft.',
      );
    }
    return LegacyInvoiceAtomicImportResult(
      status: LegacyInvoiceAtomicImportStatus.alreadyImported,
      invoiceId: invoiceId,
      destinationFingerprint: storedFingerprint,
    );
  }

  Future<void> _validateEffectivePartyDecision(
    Map<String, Object?> occurrence,
    LedgerInvoiceDraft draft,
  ) async {
    final reviewRunId = occurrence['party_review_run_id'] as String?;
    final decisionId = occurrence['party_review_decision_id'] as String?;
    final key = occurrence['source_occurrence_key'] as String;
    if (reviewRunId == null || decisionId == null) {
      throw StateError('Occurrence has no registered party-review decision.');
    }
    final decision = await _database
        .customSelect(
          'SELECT action, resolved_party_id, resolved_party_role, expected_role, sequence '
          'FROM legacy_party_review_decisions '
          'WHERE decision_id = ? AND run_id = ? AND source_occurrence_key = ?',
          variables: [
            Variable.withString(decisionId),
            Variable.withString(reviewRunId),
            Variable.withString(key),
          ],
        )
        .getSingleOrNull();
    if (decision == null ||
        decision.read<String>('action') == 'keepHeld' ||
        decision.read<String?>('resolved_party_id') != draft.partyId ||
        decision.read<String?>('resolved_party_role') !=
            draft.partyRole?.name ||
        decision.read<String?>('expected_role') != draft.partyRole?.name) {
      throw StateError(
        'Registered party decision no longer matches the invoice.',
      );
    }
    final latest = await _database
        .customSelect(
          'SELECT MAX(sequence) AS latest_sequence FROM legacy_party_review_decisions '
          'WHERE run_id = ? AND source_occurrence_key = ?',
          variables: [
            Variable.withString(reviewRunId),
            Variable.withString(key),
          ],
        )
        .getSingle();
    if (decision.read<int>('sequence') != latest.read<int>('latest_sequence')) {
      throw StateError(
        'A newer party decision superseded the registered decision.',
      );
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
      throw StateError('Resolved party no longer has the required role.');
    }
  }

  String _draftFingerprint(LedgerInvoiceDraft draft) {
    final payload = <String, Object?>{
      'serial': draft.serial,
      'legacyRecordKey': draft.legacyRecordKey,
      'legacyInvoiceId': draft.legacyInvoiceId,
      'sourceJson': draft.sourceJson,
      'partyId': draft.partyId,
      'partyRole': draft.partyRole?.name,
      'financialAccountId': draft.financialAccountId,
      'currencyCode': draft.currencyCode,
      'action': draft.action.name,
      'legacyAction': draft.legacyAction,
      'totalMinor': draft.totalMinor,
      'legacyTotalValue': draft.legacyTotalValue,
      'legacyPaidValue': draft.legacyPaidValue,
      'legacyRemainingValue': draft.legacyRemainingValue,
      'issuedAt': draft.issuedAt?.toUtc().millisecondsSinceEpoch,
      'lines': [
        for (final line in draft.lines)
          {
            'lineIndex': line.lineIndex,
            'productName': line.productName,
            'quantityDecimal': line.quantityDecimal,
            'packageWeightDecimal': line.packageWeightDecimal,
            'packageCount': line.packageCount,
            'unitPriceDecimal': line.unitPriceDecimal,
            'lineTotalMinor': line.lineTotalMinor,
            'currencyCode': line.currencyCode,
            'sourceJson': line.sourceJson,
          },
      ],
    };
    return sha256.convert(utf8.encode(jsonEncode(payload))).toString();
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
    // Decode first so malformed JSON, invalid separators and trailing content
    // cannot be accepted by the byte-preserving scanner below.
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

  static bool _isSha256(String value) =>
      RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(value);

  static void _requireText(String value, String name) {
    if (value.trim().isEmpty) throw ArgumentError.value(value, name);
  }
}
