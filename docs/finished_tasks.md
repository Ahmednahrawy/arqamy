# Arqamy — Finished Tasks

**Repository:** `Ahmednahrawy/arqamy`  
**Branch:** `main`  
**Last updated:** 2026-12-04  
**Current baseline:** D4 occurrence-aware mapper, execution-journal repository, atomic invoice importer, and verified raw-snapshot export/staging restore implemented; Drift schema version 8. Owner reports CI green for the snapshot export/restore stage.

This file records completed engineering work removed from the active roadmap. Completion means the stated scope is implemented and merged; it does not imply that adjacent roadmap work or broader production rollout is complete.

---

## 1. Application data-loss mitigation and startup

- [x] Added mandatory invoice loading inside the serialized invoice mutation path before save, update, delete, restore, and customer-ID assignment.
- [x] Added application bootstrap behavior that loads saved invoices before exposing the main application.
- [x] Added loading and retry behavior when startup invoice storage cannot be read.
- [x] Added regression tests for startup loading, retry after read failure, and provider mutation behavior when storage reads fail.

**Boundary:** SharedPreferences remains the operational invoice store. These changes mitigate the cold-start overwrite defect; they do not complete the Drift migration.

## 2. Legacy invoice migration preparation — Stages A–C

- [x] Added raw snapshot capture that reads the exact `saved_invoices` SharedPreferences value directly.
- [x] Added a content-addressed raw snapshot file, SHA-256 and byte-length verification, and a manifest distinguishing a missing key from an existing empty value.
- [x] Added read-only record-level preflight with snapshot integrity verification, top-level JSON validation, per-occurrence parsing, malformed-record findings, duplicate-ID classification, and audit issue reporting.
- [x] Added deterministic, versioned source-occurrence identity using snapshot digest, original source index, and exact raw-record digest.
- [x] Added party-resolution planning per source occurrence, with expected customer/supplier role, candidate identities, and explicit handling for missing, ambiguous, and role-mismatched parties.
- [x] Added explicit in-memory party-review decisions. The workflow does not automatically merge similar names or create parties.

**Boundary:** The raw snapshot and manifest can now be exported as a verified package and restored to a separate staging directory. The package does not yet include the preflight report, occurrence index, party-review decisions, or execution-journal checkpoint. These stages do not import invoices into Drift.

## 3. Persistent party-review journal — Stages D3.1/D3.2

- [x] Added persistent migration-run metadata bound to the snapshot digest and processing versions.
- [x] Added frozen occurrence and party-resolution review snapshots.
- [x] Added append-only decision history with sequence and supersession relationships.
- [x] Added idempotency keys and request-fingerprint conflict detection.
- [x] Added atomic decision-batch persistence and rollback behavior for invalid/conflicting batches.
- [x] Added read operations for migration runs, decision history, and latest effective review decisions.
- [x] Added review summaries for approved, held, unreviewed, and stale decisions.
- [x] Added schema-v6-to-v7 migration to strengthen the decision insert-validation trigger.
- [x] Added validation for complete resolved party identity and role before a review run can be persisted.
- [x] Added repository and database migration regression tests.

**Boundary:** The journal records review decisions only. It does not create parties, assign roles, link invoices, import invoices, record import execution progress, or alter financial/ledger records.

## 4. Main-branch integration and verification

- [x] Merged D3.2 into `main` (merge commit `271d330`).
- [x] Confirmed local `main` is synchronized with `origin/main` and the working tree is clean.
- [x] Confirmed `flutter analyze` reports no issues.
- [x] Confirmed full `flutter test` run: **362 passed, 0 failed**.
- [x] Confirmed `git diff --check` is clean.
- [x] Owner reports GitHub CI is green for the merge.

**Known follow-up:** Payment-ledger concurrency tests emit Drift warnings about multiple `AppDatabase` instances sharing a `QueryExecutor`. The warnings did not fail the suite and must be investigated rather than globally suppressed.

## 5. D4 schema v8 and legacy invoice preflight — I3.1–I3.12

- [x] Added the D4 migration execution-journal schema foundation in Drift schema v8, separate from the D3 party-review decision journal.
- [x] Added strict semantic validation for supported legacy invoice date/time formats, including calendar/time range checks; invalid or unrecognized values remain held and original strings are preserved.
- [x] Restricted migration actions to purchase (`شراء`), sale (`بيع`), and storage (`تخزين`); unsupported actions such as manufacture remain unknown/held rather than being mapped to storage.
- [x] Added non-blocking duplicate legacy invoice-ID visibility to the D4 preflight service. Duplicate IDs do not merge or deduplicate source occurrences; independent blocking findings continue to hold affected occurrences.
- [x] Preserved the distinction between the newer occurrence-aware D4 preflight path and the older ID-keyed `LedgerImportPlanner`.
- [x] Owner reports GitHub CI green after the I3.12 changes.

**Boundary:** These preflight rules do not themselves execute imports. The separate D4 importer now handles one registered, ready occurrence atomically; independent snapshot export/restore, reconciliation, and cutover remain incomplete. The older `LedgerImportPlanner.legacyRecordKeyFor` still returns `saved_invoices/{invoice.id}` and must not be treated as safe for duplicate source occurrences.

## 6. Read-only occurrence-aware invoice import planner

- [x] Added `LegacyInvoiceOccurrenceImportPlanner`, consuming the D4 preflight report and matching party-resolution report without persisting or mutating data.
- [x] Validated that preflight and party decisions use the same snapshot and that every decision matches its source occurrence key and source index in source order.
- [x] Validated occurrence snapshot digests and complete resolved party identity/role before producing a ready draft.
- [x] Kept duplicate legacy invoice IDs as separate ready occurrences; each draft uses the immutable source-occurrence key as its `legacyRecordKey`.
- [x] Preserved snapshot digest, source index, raw-record digest, occurrence identity version, migration version, preflight version, mapping-contract version, findings, party status, and hold reasons in each plan item.
- [x] Preserved the exact raw invoice occurrence fragment in the draft-level `sourceJson` rather than re-serializing the decoded invoice model.
- [x] Added focused tests for duplicate IDs, version/identity metadata, exact raw invoice JSON, preflight-held records, incomplete party decisions, mismatched occurrence order, and mismatched snapshots.
- [x] Owner reports GitHub CI green for the occurrence-aware planner stage.

**Boundary:** The planner remains read-only. Execution is provided separately by `LegacyInvoiceAtomicImporter`; neither component authorizes production migration, SharedPreferences mutation, reconciliation, or cutover. The older ID-keyed planner/executor remains unsafe for duplicate source occurrences.

## 7. Source-fragment-aware occurrence mapper

- [x] Extended `LedgerInvoiceMapper.fromExistingInvoice` to accept the exact raw invoice occurrence JSON while preserving the existing model-only compatibility path.
- [x] Added bounded JSON-fragment scanning to extract each original product object without decoding and re-serializing it, preserving whitespace, numeric spelling, unknown fields, nested values, and source order.
- [x] Validated raw product-fragment count and required product values (`name`, `weight`, `packageWeight`, `numberPackage`, and `price`) against the already-preflighted invoice model; malformed/missing arrays and model mismatches are rejected.
- [x] Updated the occurrence-aware planner to pass the exact raw occurrence JSON into the mapper and preserve each line fragment in `sourceJson`.
- [x] Bumped the mapping-contract version to 2.
- [x] Added focused tests for exact raw line fragments, unknown nested fields, numeric representation, source order/line indexes, malformed or missing product arrays, and raw/model mismatch.
- [x] Owner reports `dart format` unchanged, focused planner tests **8 passed**, and `flutter analyze` with no issues.

**Boundary:** Mapping remains read-only; persistence is handled by the separate atomic importer. Reconciliation, snapshot export/restore, SharedPreferences mutation, and cutover remain out of scope.

## 8. D4 occurrence-aware execution journal repository

- [x] Added run registration bound to the immutable snapshot digest/length, processing contract versions, and matching D3 party-review run/occurrence identities.
- [x] Registered every source occurrence, retaining ready and held classifications and effective party-decision references.
- [x] Added serialized, transactional occurrence claims with hashed one-time tokens, lease expiry, abandoned-attempt recovery, and monotonically increasing attempt numbers.
- [x] Added append-only attempt outcomes for retryable failures, permanent failures, conflicts, and abandoned claims; attempt idempotency is scoped to run, occurrence, and attempt number.
- [x] Added audited operator hold, release, and exclusion transitions plus append-only idempotent audit-event recording.
- [x] Added run/occurrence lifecycle guards, party-role revalidation, and rejection of stale effective party decisions.
- [x] Added focused repository tests for registration, active duplicate claims, retry idempotency, expired leases, stale party decisions, failed-attempt provenance, state transitions, and audit events.
- [x] Owner reports CI green for this stage.

**Boundary:** The journal repository still manages registration, claims, attempts, and lifecycle transitions; successful invoice import is performed by the separate atomic importer in one transaction. Snapshot export/restore, reconciliation, SharedPreferences mutation, and cutover remain out of scope.

## 9. D4 occurrence-level atomic invoice importer

- [x] Added `LegacyInvoiceAtomicImporter` for one registered, ready source occurrence at a time.
- [x] Verified the actual snapshot file bytes against the run's registered SHA-256 and byte length, and verified the exact raw occurrence fragment, source index, record digest, and versioned occurrence key.
- [x] Revalidated the run contract, occurrence registration, active claim-token hash and lease, and latest effective D3 party-review decision/current party role inside the same Drift transaction as destination writes.
- [x] Reused an existing compatible currency and financial account or created the required records transactionally; did not create parties or add/change party roles.
- [x] Rejected existing invoices or mappings that could not be verified as the same source occurrence and destination content.
- [x] Committed the invoice, ordered invoice lines, successful attempt, imported occurrence projection, and unique occurrence mapping in one transaction.
- [x] Added destination content fingerprints and replay verification so a repeated successful execution returns the verified existing invoice without duplicate rows.
- [x] Added failure-injection coverage proving invoice, line, currency, account, attempt, and mapping writes roll back together; added snapshot-mismatch and expired-claim rejection tests.
- [x] Owner reports CI green for the atomic-importer stage.

**Boundary:** This is an atomic import primitive, not production migration or cutover. It does not mutate SharedPreferences, connect the old ID-keyed executor, reconcile the complete source population, or authorize an operational invoice-repository switch. No historical cash events, allocations, refunds, reversals, suspense entries, or accounting postings are synthesized.

## 10. Verified raw-snapshot export and staging restore

- [x] Added export of the exact captured `saved_invoices` raw value and its original manifest into a content-addressed package in a caller-selected destination directory.
- [x] Verified exported raw bytes against the manifest SHA-256 digest and byte length before finalizing the package.
- [x] Preserved the distinction between a missing SharedPreferences key and an existing empty value, along with capture metadata.
- [x] Added restore that validates package structure, manifest metadata, raw-file name, digest, and byte length before copying into a separate staging directory.
- [x] Made repeated export/restore safe for an already verified package and rejected corrupt/conflicting existing packages rather than overwriting them.
- [x] Added focused tests for export/restore, exact bytes, missing-versus-empty, repeat operations, corrupted/truncated raw data, altered/malformed manifests, conflicting destinations, and source-read failure.
- [x] Owner reports CI green for this stage.

**Boundary:** Export/restore operates only on the raw `saved_invoices` snapshot and manifest. It does not mutate SharedPreferences or Drift and does not yet export preflight reports, occurrence indexes, D3 party-review evidence, or D4 execution-journal checkpoints. It does not perform reconciliation, production import, or cutover.

## 12. Complete migration evidence-bundle export and staging restore

Implemented on `main` in:

- `lib/core/services/legacy_invoice_migration_evidence_bundle_service.dart`
- Focused export/restore coverage in `test/core/services/legacy_invoice_occurrence_reconciliation_service_test.dart`

- [x] Exported the exact raw snapshot and original snapshot manifest.
- [x] Included the preflight report and deterministic source-occurrence index.
- [x] Included the linked D3 party-review run, occurrence registrations, and decision history.
- [x] Included the D4 execution run, occurrence states, attempt history, audit events, and occurrence mappings.
- [x] Included the read-only source-to-destination reconciliation report and snapshot/contract identifiers.
- [x] Added a bundle manifest with format version, run identifiers, contract versions, component paths, SHA-256 digests, byte lengths, and component count.
- [x] Verified each component after writing and refused to overwrite an existing bundle.
- [x] Added restore validation for required components, path safety, hashes/lengths, snapshot identity, linked D3/D4 contract metadata, and cross-component occurrence coverage.
- [x] Restored only into a separate staging directory using a temporary directory and final rename; no journal rows, Drift invoices, SharedPreferences, or migration state are changed.
- [x] Added focused coverage for export, restore, component presence, database immutability, and tamper rejection.
- [x] Owner reports `flutter analyze` and `flutter test` green for this stage.

**Boundary:** This creates and verifies an evidence package; it does not import restored journal state, switch operational invoice reads/writes to Drift, mutate SharedPreferences, synthesize historical cash/accounting entries, perform cutover, or constitute formal owner acceptance. The bundle must be generated and reviewed for the actual migration run before any cutover proposal.

## 11. Other merged application updates

- [x] Added Android WhatsApp PDF and Excel sharing support in the main-branch update preceding D3.2 integration.
- [x] Updated Arabic and English localization resources in the main-branch update preceding D3.2 integration.

---

## Explicitly not completed

The following remain active roadmap items and must not be treated as finished:

- Google Play confirmation that the replacement Android upload key is active.
- Release verification using the replacement upload key.
- Historical Git cleanup for exposed signing material.
- Formal owner acceptance of reconciliation evidence for an actual migration run.
- Drift-backed operational invoice repository and production cutover; the old `LedgerImportPlanner` remains ID-keyed and must not be connected as the replacement path.
- Post-cutover rollback/recovery for new writes.
- Full current-HEAD re-audit of `docs/AUDIT.md`.
- Investigation of Drift multiple-database warnings in concurrency tests.


## D4 read-only source-to-destination occurrence reconciliation

Implemented on `main` in:

- `lib/core/services/legacy_invoice_occurrence_reconciliation_service.dart`
- `test/core/services/legacy_invoice_occurrence_reconciliation_service_test.dart`

The service reconciles one registered import run against its immutable raw snapshot, occurrence-aware import plan, D4 journal state, mappings, attempt history, and Drift destinations. It verifies snapshot digest/length and exact source occurrence fragments; plan and registered occurrence identities; one-to-one occurrence coverage; imported/held/excluded/unresolved accounting; mapping metadata; destination invoice values; ordered line values and exact line source fragments; destination content fingerprints; financial account and current party-role references; attempt sequence and idempotency keys; absence of unexpected invoices/allocations for non-imported occurrences; and SQLite integrity plus foreign-key integrity.

The returned report separates consistency from completeness: a run can be internally consistent while ready or failed occurrences remain unresolved. A report passes only when it is both consistent and complete. Findings are structured and identify the affected occurrence and/or destination invoice where applicable.

The service is read-only. It does not update run or occurrence states, append audit events, mutate SharedPreferences, write invoices/lines, synthesize cash events or allocations, or authorize production cutover. Focused tests cover unresolved ready occurrences without journal mutation, successful reconciliation after import, and detection of snapshot/destination tampering. The owner reports CI green for this stage.

**Remaining:** complete evidence-bundle export, formal owner review/acceptance, Drift-backed operational invoice repository and lifecycle integration, post-cutover recovery, and separately approved cutover.


## 13. Drift invoice schema v8-to-v9 migration

Implemented on `main` in commit `3f657b9` (2026-12-06).

- [x] Advanced the Drift schema version from 8 to 9.
- [x] Added nullable customer-name, formatted-date, and formatted-time snapshots to invoices.
- [x] Added nullable subtotal, discount type, original discount input, resolved discount amount, and display-order fields.
- [x] Expanded the invoice action constraint to include `manufacture`, while retaining the existing supported actions and `unknown`.
- [x] Rebuilt the invoices table transactionally and recreated the invoice-related indexes and validation triggers.
- [x] Preserved existing invoice values; new fields that cannot be recovered from historical v8 rows remain null.
- [x] Added a v8-to-v9 upgrade test covering a pre-existing invoice, its invoice line, null historical snapshots/discount/order values, and insertion of a manufacture invoice after upgrade.
- [x] Updated historical schema-upgrade expectations to v9.
- [x] Owner reports `flutter analyze`, focused database tests, and the full `flutter test` suite passed. GitHub Actions CI for commit `3f657b9` completed successfully.

**Boundary:** This is a database-schema migration only. It does not implement the operational `InvoiceRepository`, integrate `InvoiceProvider`, change SharedPreferences behavior, perform live invoice cutover, or introduce stock/accounting side effects. The local code generator emitted non-fatal parser warnings for existing custom constraints; generation completed and CI passed.


## 14. Drift operational invoice persistence cutover

Implemented on main; verified at commit b5b4f51 and GitHub Actions run [47944217075](https://github.com/Ahmednahrawy/arqamy/actions/runs/47944217075).

- [x] Seed the initial operational currency as EGP with a two-decimal minor-unit scale.
- [x] Open the existing local Drift database during app startup and inject DriftInvoiceRepository into the application InvoiceProvider.
- [x] Route normal invoice reads, inserts, updates, deletes, and customer-ID assignment through the repository.
- [x] Add an atomic repository batch-upsert operation and use it for backup restore; failed batches roll back without publishing provider state or applying stock effects.
- [x] Remove the operational provider's SharedPreferences saved_invoices read/write fallback. The old key is ignored and not imported, as explicitly accepted by the owner; unrelated SharedPreferences settings remain unchanged.
- [x] Preserve existing stock adjustment behavior and avoid new payment-ledger or accounting side effects.
- [x] Add tests for EGP seeding, Drift provider persistence, customer assignment, legacy-key isolation, and backup-restore rollback.

**Verification:** flutter analyze passed; all 665 Flutter tests passed; Android debug APK build passed. The report-only formatting job still flags formatting differences across several repository files and is not a blocking CI job.

**Boundary:** No schema change beyond the previously approved v9 migration; no tenant/business-ID, cloud-sync, payment-ledger, inventory-model, or legacy invoice import work was included.
