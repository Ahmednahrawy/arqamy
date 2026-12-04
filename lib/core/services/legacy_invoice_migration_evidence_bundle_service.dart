import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/services/legacy_invoice_preflight_service.dart';
import 'package:arqamy/core/services/legacy_invoice_occurrence_reconciliation_service.dart';
import 'package:arqamy/core/services/legacy_invoice_snapshot_service.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

class LegacyInvoiceMigrationEvidenceBundle {
  const LegacyInvoiceMigrationEvidenceBundle({
    required this.runId,
    required this.snapshotSha256,
    required this.bundleDirectory,
    required this.manifestFile,
    required this.manifestSha256,
    required this.componentCount,
  });

  final String runId;
  final String snapshotSha256;
  final Directory bundleDirectory;
  final File manifestFile;
  final String manifestSha256;
  final int componentCount;
}

/// Exports and restores a verifiable, immutable evidence package.
/// All database access is read-only; restore only writes to a separate staging
/// directory and never imports data into Drift or SharedPreferences.
class LegacyInvoiceMigrationEvidenceBundleService {
  LegacyInvoiceMigrationEvidenceBundleService(this._database);

  static const _formatVersion = 1;
  static const _manifestName = 'manifest.json';
  final AppDatabase _database;

  Future<LegacyInvoiceMigrationEvidenceBundle> exportBundle({
    required String runId,
    required LegacyInvoiceSnapshot snapshot,
    required LegacyInvoicePreflightReport preflight,
    required LegacyInvoiceOccurrenceReconciliationReport reconciliation,
    required Directory destinationDirectory,
  }) async {
    if (runId.trim().isEmpty) throw ArgumentError.value(runId, 'runId');
    final raw = await snapshot.rawFile.readAsBytes();
    final digest = sha256.convert(raw).toString();
    if (digest != snapshot.sha256 ||
        raw.length != snapshot.byteLength ||
        !snapshot.sourceExists ||
        !preflight.sourceExists ||
        preflight.fatalIssue != null ||
        preflight.snapshotSha256 != digest ||
        reconciliation.runId != runId ||
        reconciliation.snapshotSha256 != digest) {
      throw StateError(
        'Snapshot, preflight, and reconciliation evidence do not match.',
      );
    }
    final snapshotManifest = await snapshot.manifestFile.readAsBytes();
    _validateSnapshot(
      snapshotManifest,
      raw,
      p.basename(snapshot.rawFile.path),
      digest,
    );

    final evidence = await _readJournal(runId);
    final d4 = evidence.d4Run;
    if (d4['snapshot_sha256'] != digest ||
        d4['snapshot_byte_length'] != raw.length ||
        d4['snapshot_source_exists'] != 1) {
      throw StateError('D4 run does not match the supplied source snapshot.');
    }
    final d3RunId = d4['party_review_run_id'];
    if (d3RunId is! String ||
        evidence.d3Run['run_id'] != d3RunId ||
        evidence.d3Run['snapshot_sha256'] != digest ||
        evidence.d3Run['migration_version'] != d4['migration_version'] ||
        evidence.d3Run['occurrence_identity_version'] !=
            d4['occurrence_identity_version'] ||
        evidence.d3Run['preflight_version'] != d4['preflight_version']) {
      throw StateError('Linked D3 party-review run is missing or mismatched.');
    }
    if (preflight.occurrences.length != evidence.d4Occurrences.length ||
        evidence.d3Occurrences.length != evidence.d4Occurrences.length) {
      throw StateError('Preflight, D3, and D4 occurrence counts differ.');
    }

    final d3 = {
      for (final row in evidence.d3Occurrences)
        row['source_occurrence_key']: row,
    };
    final d4Rows = {
      for (final row in evidence.d4Occurrences)
        row['source_occurrence_key']: row,
    };
    for (final item in preflight.occurrences) {
      final key = item.sourceOccurrenceIdentity.key;
      final partyRow = d3[key];
      final importRow = d4Rows[key];
      if (partyRow == null ||
          importRow == null ||
          partyRow['source_index'] != item.sourceIndex ||
          importRow['source_index'] != item.sourceIndex ||
          partyRow['record_sha256'] !=
              item.sourceOccurrenceIdentity.recordSha256 ||
          importRow['record_sha256'] !=
              item.sourceOccurrenceIdentity.recordSha256 ||
          importRow['preflight_classification'] != item.classification.name) {
        throw StateError(
          'Occurrence identity differs between preflight, D3, and D4.',
        );
      }
    }

    final components = <String, List<int>>{
      'snapshot/' + p.basename(snapshot.rawFile.path): raw,
      'snapshot/' + p.basename(snapshot.manifestFile.path): snapshotManifest,
      'preflight/report.json': _json(_preflightJson(preflight)),
      'source/occurrence-index.json': _json({
        'snapshotSha256': digest,
        'occurrences': [
          for (final item in preflight.occurrences)
            {
              'sourceIndex': item.sourceIndex,
              'sourceOccurrenceKey': item.sourceOccurrenceIdentity.key,
              'recordSha256': item.sourceOccurrenceIdentity.recordSha256,
              'legacyInvoiceId': item.invoiceId,
              'legacyInvoiceSerial': item.serial,
              'classification': item.classification.name,
            },
        ],
      }),
      'party-review/run.json': _json(evidence.d3Run),
      'party-review/occurrences.json': _json(evidence.d3Occurrences),
      'party-review/decisions.json': _json(evidence.d3Decisions),
      'execution/run.json': _json(evidence.d4Run),
      'execution/occurrences.json': _json(evidence.d4Occurrences),
      'execution/attempts.json': _json(evidence.attempts),
      'execution/events.json': _json(evidence.events),
      'execution/mappings.json': _json(evidence.mappings),
      'reconciliation/report.json': _json(_reconciliationJson(reconciliation)),
    };
    final entries = [
      for (final entry in components.entries)
        {
          'path': entry.key,
          'sha256': sha256.convert(entry.value).toString(),
          'byteLength': entry.value.length,
        },
    ];

    await destinationDirectory.create(recursive: true);
    final safeRunId = sha256
        .convert(utf8.encode(runId))
        .toString()
        .substring(0, 16);
    final name = 'legacy-invoice-evidence-' + safeRunId + '-' + digest;
    final destination = Directory(p.join(destinationDirectory.path, name));
    if (await destination.exists())
      throw StateError('Evidence bundle already exists.');
    final temporary = await destinationDirectory.createTemp(
      '.evidence-bundle-',
    );
    try {
      for (final entry in components.entries) {
        final file = File(p.join(temporary.path, entry.key));
        await file.parent.create(recursive: true);
        await file.writeAsBytes(entry.value, flush: true);
        final written = await file.readAsBytes();
        if (written.length != entry.value.length ||
            sha256.convert(written).toString() !=
                sha256.convert(entry.value).toString()) {
          throw StateError('Evidence component write verification failed.');
        }
      }
      final manifest = {
        'formatVersion': _formatVersion,
        'bundleType': 'arqamy-legacy-invoice-migration-evidence',
        'runId': runId,
        'partyReviewRunId': d3RunId,
        'snapshotSha256': digest,
        'snapshotByteLength': raw.length,
        'snapshotFormatVersion': d4['snapshot_format_version'],
        'migrationVersion': d4['migration_version'],
        'occurrenceIdentityVersion': d4['occurrence_identity_version'],
        'preflightVersion': d4['preflight_version'],
        'mappingContractVersion': d4['mapping_contract_version'],
        'databaseSchemaVersion': _database.schemaVersion,
        'componentCount': entries.length,
        'components': entries,
      };
      final manifestBytes = _json(manifest);
      await File(
        p.join(temporary.path, _manifestName),
      ).writeAsBytes(manifestBytes, flush: true);
      final completed = await temporary.rename(destination.path);
      final manifestFile = File(p.join(completed.path, _manifestName));
      return LegacyInvoiceMigrationEvidenceBundle(
        runId: runId,
        snapshotSha256: digest,
        bundleDirectory: completed,
        manifestFile: manifestFile,
        manifestSha256: sha256
            .convert(await manifestFile.readAsBytes())
            .toString(),
        componentCount: entries.length,
      );
    } finally {
      if (await temporary.exists()) await temporary.delete(recursive: true);
    }
  }

  Future<LegacyInvoiceMigrationEvidenceBundle> restoreBundle({
    required File manifestFile,
    required Directory stagingDirectory,
  }) async {
    if (p.basename(manifestFile.path) != _manifestName ||
        p.equals(
          p.normalize(manifestFile.parent.absolute.path),
          p.normalize(stagingDirectory.absolute.path),
        )) {
      throw ArgumentError('Restore requires a separate staging directory.');
    }
    final manifestBytes = await manifestFile.readAsBytes();
    final manifest = _map(manifestBytes, 'bundle manifest');
    final rawEntries = manifest['components'];
    if (manifest['formatVersion'] != _formatVersion ||
        manifest['bundleType'] != 'arqamy-legacy-invoice-migration-evidence' ||
        manifest['runId'] is! String ||
        manifest['snapshotSha256'] is! String ||
        rawEntries is! List ||
        manifest['componentCount'] != rawEntries.length) {
      throw StateError('Evidence bundle manifest is invalid.');
    }

    final entries = <String, Map<String, Object?>>{};
    for (final rawEntry in rawEntries) {
      if (rawEntry is! Map) throw StateError('Invalid component entry.');
      final item = rawEntry.cast<String, Object?>();
      final path = item['path'];
      final digest = item['sha256'];
      final length = item['byteLength'];
      if (path is! String ||
          path.isEmpty ||
          p.posix.isAbsolute(path) ||
          p.posix.normalize(path) != path ||
          path.startsWith('..') ||
          RegExp(r'^[A-Za-z]:').hasMatch(path) ||
          path.contains(String.fromCharCode(92)) ||
          digest is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
          length is! int ||
          length < 0 ||
          entries.containsKey(path)) {
        throw StateError('Invalid component metadata.');
      }
      entries[path] = item;
    }
    const required = {
      'preflight/report.json',
      'source/occurrence-index.json',
      'party-review/run.json',
      'party-review/occurrences.json',
      'party-review/decisions.json',
      'execution/run.json',
      'execution/occurrences.json',
      'execution/attempts.json',
      'execution/events.json',
      'execution/mappings.json',
      'reconciliation/report.json',
    };
    final snapshotPaths = entries.keys
        .where((path) => path.startsWith('snapshot/'))
        .toList();
    if (!entries.keys.toSet().containsAll(required) ||
        snapshotPaths.length != 2) {
      throw StateError('Evidence bundle is missing required components.');
    }

    final verified = <String, List<int>>{};
    for (final entry in entries.entries) {
      final file = File(p.join(manifestFile.parent.path, entry.key));
      if (!await file.exists())
        throw StateError('Evidence component is missing.');
      final bytes = await file.readAsBytes();
      if (bytes.length != entry.value['byteLength'] ||
          sha256.convert(bytes).toString() != entry.value['sha256']) {
        throw StateError('Evidence component integrity check failed.');
      }
      verified[entry.key] = bytes;
    }
    final rawPath = snapshotPaths.singleWhere((path) => path.endsWith('.raw'));
    final snapshotManifestPath = snapshotPaths.singleWhere(
      (path) => path.endsWith('.json'),
    );
    _validateSnapshot(
      verified[snapshotManifestPath]!,
      verified[rawPath]!,
      p.basename(rawPath),
      manifest['snapshotSha256'] as String,
    );
    if (verified[rawPath]!.length != manifest['snapshotByteLength']) {
      throw StateError(
        'Snapshot byte length differs from the bundle manifest.',
      );
    }
    final run = _map(verified['execution/run.json']!, 'D4 run');
    final preflight = _map(verified['preflight/report.json']!, 'preflight');
    final index = _map(
      verified['source/occurrence-index.json']!,
      'occurrence index',
    );
    final reconciliation = _map(
      verified['reconciliation/report.json']!,
      'reconciliation',
    );
    final partyRun = _map(verified['party-review/run.json']!, 'D3 run');
    if (run['run_id'] != manifest['runId'] ||
        run['party_review_run_id'] != manifest['partyReviewRunId'] ||
        partyRun['run_id'] != manifest['partyReviewRunId'] ||
        partyRun['snapshot_sha256'] != manifest['snapshotSha256'] ||
        run['snapshot_sha256'] != manifest['snapshotSha256'] ||
        run['migration_version'] != manifest['migrationVersion'] ||
        run['occurrence_identity_version'] !=
            manifest['occurrenceIdentityVersion'] ||
        run['preflight_version'] != manifest['preflightVersion'] ||
        run['mapping_contract_version'] != manifest['mappingContractVersion'] ||
        preflight['snapshotSha256'] != manifest['snapshotSha256'] ||
        index['snapshotSha256'] != manifest['snapshotSha256'] ||
        reconciliation['runId'] != manifest['runId'] ||
        reconciliation['snapshotSha256'] != manifest['snapshotSha256']) {
      throw StateError(
        'Evidence component identifiers do not match the manifest.',
      );
    }

    final preflightOccurrences = preflight['occurrences'];
    final indexOccurrences = index['occurrences'];
    final d3Occurrences = _mapList(
      verified['party-review/occurrences.json']!,
      'D3 occurrences',
    );
    final d4Occurrences = _mapList(
      verified['execution/occurrences.json']!,
      'D4 occurrences',
    );
    if (preflightOccurrences is! List ||
        indexOccurrences is! List ||
        preflight['totalOccurrences'] != preflightOccurrences.length ||
        preflightOccurrences.length != indexOccurrences.length ||
        preflightOccurrences.length != d3Occurrences.length ||
        preflightOccurrences.length != d4Occurrences.length) {
      throw StateError('Restored occurrence evidence is incomplete.');
    }
    for (var i = 0; i < preflightOccurrences.length; i++) {
      final preflightItem = preflightOccurrences[i];
      final indexItem = indexOccurrences[i];
      if (preflightItem is! Map || indexItem is! Map) {
        throw StateError(
          'Restored occurrence index contains an invalid entry.',
        );
      }
      final key = preflightItem['sourceOccurrenceKey'];
      final sourceIndex = preflightItem['sourceIndex'];
      final recordDigest = preflightItem['recordSha256'];
      if (indexItem['sourceOccurrenceKey'] != key ||
          indexItem['sourceIndex'] != sourceIndex ||
          indexItem['recordSha256'] != recordDigest ||
          d3Occurrences[i]['source_occurrence_key'] != key ||
          d3Occurrences[i]['source_index'] != sourceIndex ||
          d3Occurrences[i]['record_sha256'] != recordDigest ||
          d4Occurrences[i]['source_occurrence_key'] != key ||
          d4Occurrences[i]['source_index'] != sourceIndex ||
          d4Occurrences[i]['record_sha256'] != recordDigest ||
          d4Occurrences[i]['preflight_classification'] !=
              preflightItem['classification']) {
        throw StateError(
          'Restored source occurrence identity is inconsistent.',
        );
      }
    }

    await stagingDirectory.create(recursive: true);
    final safeRunId = sha256
        .convert(utf8.encode(manifest['runId'] as String))
        .toString()
        .substring(0, 16);
    final name =
        'restored-evidence-' +
        safeRunId +
        '-' +
        (manifest['snapshotSha256'] as String);
    final destination = Directory(p.join(stagingDirectory.path, name));
    if (await destination.exists())
      throw StateError('Staging destination already exists.');
    final temporary = await stagingDirectory.createTemp('.restored-evidence-');
    try {
      for (final entry in verified.entries) {
        final file = File(p.join(temporary.path, entry.key));
        await file.parent.create(recursive: true);
        await file.writeAsBytes(entry.value, flush: true);
      }
      await File(
        p.join(temporary.path, _manifestName),
      ).writeAsBytes(manifestBytes, flush: true);
      final completed = await temporary.rename(destination.path);
      final resultManifest = File(p.join(completed.path, _manifestName));
      return LegacyInvoiceMigrationEvidenceBundle(
        runId: manifest['runId'] as String,
        snapshotSha256: manifest['snapshotSha256'] as String,
        bundleDirectory: completed,
        manifestFile: resultManifest,
        manifestSha256: sha256
            .convert(await resultManifest.readAsBytes())
            .toString(),
        componentCount: entries.length,
      );
    } finally {
      if (await temporary.exists()) await temporary.delete(recursive: true);
    }
  }

  Future<_EvidenceRows> _readJournal(
    String runId,
  ) => _database.transaction(() async {
    final runRow = await _database
        .customSelect(
          'SELECT * FROM legacy_invoice_import_runs WHERE run_id = ?',
          variables: [Variable.withString(runId)],
        )
        .getSingleOrNull();
    if (runRow == null) throw StateError('D4 run does not exist.');
    final d4 = runRow.data;
    final d3RunId = d4['party_review_run_id'];
    if (d3RunId is! String) throw StateError('D4 run has no D3 review run.');
    final d3Row = await _database
        .customSelect(
          'SELECT * FROM legacy_migration_runs WHERE run_id = ?',
          variables: [Variable.withString(d3RunId)],
        )
        .getSingleOrNull();
    if (d3Row == null) throw StateError('D3 run does not exist.');
    Future<List<Map<String, Object?>>> rows(String sql, String id) async {
      final result = await _database
          .customSelect(sql, variables: [Variable.withString(id)])
          .get();
      return [for (final row in result) row.data];
    }

    return _EvidenceRows(
      d3Run: d3Row.data,
      d3Occurrences: await rows(
        'SELECT * FROM legacy_migration_occurrences WHERE run_id = ? ORDER BY source_index',
        d3RunId,
      ),
      d3Decisions: await rows(
        'SELECT * FROM legacy_party_review_decisions WHERE run_id = ? ORDER BY source_occurrence_key, sequence',
        d3RunId,
      ),
      d4Run: d4,
      d4Occurrences: await rows(
        'SELECT * FROM legacy_invoice_import_occurrences WHERE run_id = ? ORDER BY source_index',
        runId,
      ),
      attempts: await rows(
        'SELECT * FROM legacy_invoice_import_attempts WHERE run_id = ? ORDER BY source_occurrence_key, attempt_number',
        runId,
      ),
      events: await rows(
        'SELECT * FROM legacy_invoice_import_events WHERE run_id = ? ORDER BY occurred_at, event_id',
        runId,
      ),
      mappings: await rows(
        'SELECT * FROM legacy_invoice_occurrence_mappings WHERE import_run_id = ? ORDER BY source_occurrence_key',
        runId,
      ),
    );
  });

  static Map<String, Object?> _preflightJson(
    LegacyInvoicePreflightReport report,
  ) => {
    'snapshotSha256': report.snapshotSha256,
    'sourceExists': report.sourceExists,
    'fatalIssue': report.fatalIssue?.name,
    'totalOccurrences': report.totalOccurrences,
    'counts': {
      for (final value in LegacyInvoicePreflightClassification.values)
        value.name: report.count(value),
    },
    'occurrences': [
      for (final item in report.occurrences)
        {
          'sourceIndex': item.sourceIndex,
          'sourceOccurrenceKey': item.sourceOccurrenceIdentity.key,
          'recordSha256': item.sourceOccurrenceIdentity.recordSha256,
          'classification': item.classification.name,
          'invoiceId': item.invoiceId,
          'serial': item.serial,
          'issues': item.issues.map((issue) => issue.name).toList(),
          'malformedReasons': item.malformedReasons,
          'productIssueDetails': [
            for (final detail in item.productIssueDetails)
              {
                'issue': detail.issue.name,
                'productIndex': detail.productIndex,
                'field': detail.field.name,
              },
          ],
          'nonBlockingIssues': item.nonBlockingIssues
              .map((issue) => issue.name)
              .toList(),
        },
    ],
  };

  static Map<String, Object?> _reconciliationJson(
    LegacyInvoiceOccurrenceReconciliationReport report,
  ) => {
    'runId': report.runId,
    'snapshotSha256': report.snapshotSha256,
    'sourceOccurrenceCount': report.sourceOccurrenceCount,
    'registeredOccurrenceCount': report.registeredOccurrenceCount,
    'importedCount': report.importedCount,
    'heldCount': report.heldCount,
    'excludedCount': report.excludedCount,
    'unresolvedCount': report.unresolvedCount,
    'isConsistent': report.isConsistent,
    'isComplete': report.isComplete,
    'passed': report.passed,
    'sqliteIntegrityOk': report.sqliteIntegrityOk,
    'foreignKeyIntegrityOk': report.foreignKeyIntegrityOk,
    'findings': [
      for (final finding in report.findings)
        {
          'code': finding.code,
          'message': finding.message,
          'sourceOccurrenceKey': finding.sourceOccurrenceKey,
          'destinationInvoiceId': finding.destinationInvoiceId,
        },
    ],
  };

  static List<int> _json(Object value) =>
      utf8.encode(const JsonEncoder.withIndent('  ').convert(value));

  static List<Map<String, Object?>> _mapList(List<int> bytes, String label) {
    final Object? value;
    try {
      value = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw StateError('Invalid JSON in ' + label + '.');
    }
    if (value is! List || value.any((item) => item is! Map)) {
      throw StateError('Invalid list structure in ' + label + '.');
    }
    return [for (final item in value) item.cast<String, Object?>()];
  }

  static Map<String, Object?> _map(List<int> bytes, String label) {
    final Object? value;
    try {
      value = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw StateError('Invalid JSON in ' + label + '.');
    }
    if (value is! Map) throw StateError('Invalid structure in ' + label + '.');
    return value.cast<String, Object?>();
  }

  static void _validateSnapshot(
    List<int> manifestBytes,
    List<int> raw,
    String rawName,
    String digest,
  ) {
    final manifest = _map(manifestBytes, 'snapshot manifest');
    if (manifest['formatVersion'] != 1 ||
        manifest['sourceKey'] != LegacyInvoiceSnapshotService.sourceKey ||
        manifest['sourceExists'] != true ||
        manifest['sha256'] != digest ||
        manifest['byteLength'] != raw.length ||
        manifest['rawFileName'] != rawName ||
        sha256.convert(raw).toString() != digest) {
      throw StateError(
        'Snapshot package integrity or identity validation failed.',
      );
    }
  }
}

class _EvidenceRows {
  const _EvidenceRows({
    required this.d3Run,
    required this.d3Occurrences,
    required this.d3Decisions,
    required this.d4Run,
    required this.d4Occurrences,
    required this.attempts,
    required this.events,
    required this.mappings,
  });
  final Map<String, Object?> d3Run;
  final List<Map<String, Object?>> d3Occurrences;
  final List<Map<String, Object?>> d3Decisions;
  final Map<String, Object?> d4Run;
  final List<Map<String, Object?>> d4Occurrences;
  final List<Map<String, Object?>> attempts;
  final List<Map<String, Object?>> events;
  final List<Map<String, Object?>> mappings;
}
