import 'package:arqamy/core/helpers/money.dart';
import 'package:arqamy/core/services/legacy_invoice_party_resolution_planner.dart';
import 'package:arqamy/core/services/legacy_invoice_preflight_service.dart';
import 'package:arqamy/features/payment_ledger/data/ledger_foundation.dart';
import 'package:arqamy/features/payment_ledger/data/legacy_invoice_audit.dart';

/// Version tuple captured by every occurrence-aware plan item.
///
/// Bump a version only when the corresponding interpretation contract changes.
/// These values are plan metadata; they do not authorize execution or migration.
class LegacyInvoiceImportContractVersions {
  const LegacyInvoiceImportContractVersions({
    this.migrationVersion = 1,
    this.preflightVersion = 1,
    this.mappingContractVersion = 2,
  });

  final int migrationVersion;
  final int preflightVersion;
  final int mappingContractVersion;

  bool get isValid =>
      migrationVersion > 0 &&
      preflightVersion > 0 &&
      mappingContractVersion > 0;
}

/// One occurrence retained by the plan, whether ready or held.
class LegacyInvoiceOccurrencePlanItem {
  const LegacyInvoiceOccurrencePlanItem({
    required this.sourceOccurrenceKey,
    required this.snapshotSha256,
    required this.sourceIndex,
    required this.recordSha256,
    required this.occurrenceIdentityVersion,
    required this.migrationVersion,
    required this.preflightVersion,
    required this.mappingContractVersion,
    required this.legacyInvoiceId,
    required this.serial,
    required this.rawJson,
    required this.preflightClassification,
    required this.preflightIssues,
    required this.nonBlockingIssues,
    required this.partyResolutionStatus,
    this.draft,
    this.holdReasons = const [],
  });

  final String sourceOccurrenceKey;
  final String snapshotSha256;
  final int sourceIndex;
  final String recordSha256;
  final int occurrenceIdentityVersion;
  final int migrationVersion;
  final int preflightVersion;
  final int mappingContractVersion;
  final String? legacyInvoiceId;
  final String? serial;

  /// Exact source fragment from the immutable snapshot, not re-serialized JSON.
  final String rawJson;

  final LegacyInvoicePreflightClassification preflightClassification;
  final List<LegacyInvoiceIssue> preflightIssues;
  final List<LegacyInvoiceIssue> nonBlockingIssues;
  final LegacyPartyResolutionStatus partyResolutionStatus;
  final LedgerInvoiceDraft? draft;
  final List<String> holdReasons;

  bool get isReady => draft != null && holdReasons.isEmpty;
}

/// Read-only plan built from preflight occurrences and their party decisions.
///
/// This does not execute imports, write the journal, mutate the source, or
/// authorize production migration.
class LegacyInvoiceOccurrenceImportPlan {
  const LegacyInvoiceOccurrenceImportPlan({
    required this.currency,
    required this.snapshotSha256,
    required this.versions,
    required this.occurrences,
  });

  final LedgerCurrency currency;
  final String snapshotSha256;
  final LegacyInvoiceImportContractVersions versions;
  final List<LegacyInvoiceOccurrencePlanItem> occurrences;

  List<LegacyInvoiceOccurrencePlanItem> get ready =>
      List.unmodifiable(occurrences.where((item) => item.isReady));

  List<LegacyInvoiceOccurrencePlanItem> get held =>
      List.unmodifiable(occurrences.where((item) => !item.isReady));

  Set<({String partyId, LedgerPartyRole role})> get accountsNeeded => {
    for (final item in ready)
      (partyId: item.draft!.partyId!, role: item.draft!.partyRole!),
  };
}

/// Builds occurrence-aware invoice drafts without persisting or changing data.
class LegacyInvoiceOccurrenceImportPlanner {
  LegacyInvoiceOccurrenceImportPlanner({
    required this.currency,
    this.versions = const LegacyInvoiceImportContractVersions(),
    LedgerInvoiceMapper mapper = const LedgerInvoiceMapper(),
  }) : _mapper = mapper {
    if (currency.minorUnitScale != 2) {
      throw ArgumentError.value(
        currency.minorUnitScale,
        'currency',
        'Only two-decimal currencies are supported for now.',
      );
    }
    if (!versions.isValid) {
      throw ArgumentError('Import contract versions must all be positive.');
    }
  }

  final LedgerCurrency currency;
  final LegacyInvoiceImportContractVersions versions;
  final LedgerInvoiceMapper _mapper;

  LegacyInvoiceOccurrenceImportPlan plan({
    required LegacyInvoicePreflightReport preflight,
    required LegacyPartyResolutionReport partyResolutions,
  }) {
    if (preflight.snapshotSha256 != partyResolutions.snapshotSha256) {
      throw ArgumentError(
        'Preflight and party decisions use different snapshots.',
      );
    }
    if (preflight.occurrences.length != partyResolutions.resolutions.length) {
      throw ArgumentError(
        'Every source occurrence must have one party decision.',
      );
    }

    final items = <LegacyInvoiceOccurrencePlanItem>[];
    for (var index = 0; index < preflight.occurrences.length; index++) {
      final occurrence = preflight.occurrences[index];
      final resolution = partyResolutions.resolutions[index];
      final identity = occurrence.sourceOccurrenceIdentity;
      if (identity.snapshotSha256 != preflight.snapshotSha256) {
        throw ArgumentError(
          'Occurrence at position $index belongs to a different snapshot.',
        );
      }
      if (resolution.sourceOccurrenceKey != identity.key ||
          resolution.sourceIndex != occurrence.sourceIndex) {
        throw ArgumentError(
          'Party decision at position $index does not match its source occurrence.',
        );
      }

      final hasCompletePartyDecision =
          resolution.isResolved &&
          resolution.partyId != null &&
          resolution.partyId!.trim().isNotEmpty &&
          resolution.expectedRole != null;
      final holdReasons = <String>[
        if (preflight.fatalIssue != null)
          'fatalPreflight:${preflight.fatalIssue!.name}',
        if (occurrence.classification !=
            LegacyInvoicePreflightClassification.ready)
          'preflight:${occurrence.classification.name}',
        if (occurrence.invoice == null) ...occurrence.malformedReasons,
        if (!hasCompletePartyDecision)
          'partyResolution:${resolution.isResolved ? 'incompleteDecision' : resolution.status.name}',
      ];

      LedgerInvoiceDraft? draft;
      final invoice = occurrence.invoice;
      if (holdReasons.isEmpty && invoice != null) {
        final base = _mapper.fromExistingInvoice(
          invoice,
          sourceRecordKey: identity.key,
          rawInvoiceJson: occurrence.rawJson,
        );
        final lines = [
          for (var lineIndex = 0; lineIndex < base.lines.length; lineIndex++)
            LedgerInvoiceLineDraft(
              id: base.lines[lineIndex].id,
              lineIndex: base.lines[lineIndex].lineIndex,
              productName: base.lines[lineIndex].productName,
              quantityDecimal: base.lines[lineIndex].quantityDecimal,
              packageWeightDecimal: base.lines[lineIndex].packageWeightDecimal,
              packageCount: base.lines[lineIndex].packageCount,
              unitPriceDecimal: base.lines[lineIndex].unitPriceDecimal,
              lineTotalMinor: invoice.products[lineIndex].lineTotal.minorUnits,
              currencyCode: currency.code,
              sourceJson: base.lines[lineIndex].sourceJson,
            ),
        ];
        draft = LedgerInvoiceDraft(
          id: base.id,
          serial: base.serial,
          legacyRecordKey: identity.key,
          legacyInvoiceId: base.legacyInvoiceId,
          sourceJson: occurrence.rawJson,
          partyId: resolution.partyId,
          partyRole: resolution.expectedRole,
          financialAccountId: null,
          currencyCode: currency.code,
          action: base.action,
          legacyAction: base.legacyAction,
          totalMinor: Money.fromDouble(invoice.totalCost).minorUnits,
          legacyTotalValue: base.legacyTotalValue,
          legacyPaidValue: base.legacyPaidValue,
          legacyRemainingValue: base.legacyRemainingValue,
          issuedAt: base.issuedAt,
          lines: List.unmodifiable(lines),
        );
      }

      items.add(
        LegacyInvoiceOccurrencePlanItem(
          sourceOccurrenceKey: identity.key,
          snapshotSha256: identity.snapshotSha256,
          sourceIndex: occurrence.sourceIndex,
          recordSha256: identity.recordSha256,
          occurrenceIdentityVersion: identity.version,
          migrationVersion: versions.migrationVersion,
          preflightVersion: versions.preflightVersion,
          mappingContractVersion: versions.mappingContractVersion,
          legacyInvoiceId: occurrence.invoiceId,
          serial: occurrence.serial,
          rawJson: occurrence.rawJson,
          preflightClassification: occurrence.classification,
          preflightIssues: List.unmodifiable(occurrence.issues),
          nonBlockingIssues: List.unmodifiable(occurrence.nonBlockingIssues),
          partyResolutionStatus: resolution.status,
          draft: draft,
          holdReasons: List.unmodifiable(holdReasons),
        ),
      );
    }

    return LegacyInvoiceOccurrenceImportPlan(
      currency: currency,
      snapshotSha256: preflight.snapshotSha256,
      versions: versions,
      occurrences: List.unmodifiable(items),
    );
  }
}
