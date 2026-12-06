# Arqamy — Legacy Invoice Migration Execution Journal and Import Contract

**Repository:** Ahmednahrawy/arqamy  
**Branch:** main  
**Design status:** D4 execution contract approved; schema v8 design approved  
**Implementation status:** D4 execution journal schema v8 and invoice schema v9, occurrence-aware journal repository, occurrence-level atomic importer, verified raw-snapshot export/staging restore, read-only reconciliation, and complete evidence-bundle export/staging restore implemented; operational repository integration, formal owner acceptance, and production migration remain excluded  
**Scope:** Durable execution, occurrence-key idempotency, retry/recovery, and import-state accounting for migration from SharedPreferences saved_invoices to Drift.

---

## 1. Purpose and boundary

The D3.2 party-review journal records human decisions about party identity. It does not record invoice import execution. D4 defines a separate execution journal so an import can be resumed, audited, reconciled, and recovered without relying on in-memory progress or legacy invoice IDs.

The owner has approved the corrected additive schema v8 contract and authorized only its five D4 table declarations, migration callbacks for every supported pre-v8 database version, required constraints/triggers/indexes, generated Drift files, and schema-focused tests. This document does not authorize importer implementation, export/restore implementation, source mutation, UI integration, financial-ledger operations, production migration, repository cutover, or production workflow changes.

The current operational invoice source remains SharedPreferences. No import or cutover is authorized by this document.

## 2. Recommended design decisions

1. One execution run is bound to one immutable source snapshot and one immutable processing contract: snapshot SHA-256, byte length, snapshot format, migration version, occurrence-identity version, preflight version, and mapping-contract version.
2. The source occurrence is the unit of accounting and idempotency. A legacy invoice ID or serial is diagnostic/business data, never the migration identity.
3. The execution journal is separate from the party-review journal. Party decisions remain in the D3.2 tables; execution progress, attempts, quarantine, and reconciliation belong to D4.
4. One eligible occurrence imports as one atomic business unit. Invoice row, all invoice-line rows, and occurrence-to-destination mapping commit together.
5. Attempt history is append-only. Current occurrence state is a projection of durable events/attempts, not a mutable log that loses prior failures.
6. A process crash must not leave a partially imported invoice. A durable claim may expire; the business transaction either commits all import records and the imported mapping/state or commits none.
7. A retry of the same snapshot and migration contract cannot create a second invoice for the same occurrence. Conflicting pre-existing data is surfaced as a conflict, never overwritten.
8. Held, malformed, and explicitly excluded occurrences remain accounted for and traceable. Their raw evidence remains in the immutable snapshot.
9. No financial ledger history is inferred. Invoice-level paid and rest values remain historical document aggregates; they do not create cash events, payments, allocations, refunds, or accounting entries.
10. Cutover remains a separate, explicitly accepted operation.

## 3. Identity model and idempotency contract

### 3.1 Immutable run identity

A run must record at least:
- run_id: generated unique run identifier;
- snapshot_sha256 and snapshot_byte_length;
- snapshot_format_version;
- migration_version;
- occurrence_identity_version;
- preflight_version;
- mapping_contract_version;
- creation time and initiating actor;
- party-review run identifier, if the review set is associated with one;
- run status and execution, reconciliation, and acceptance timestamps.

The run is immutable with respect to its source and processing versions. A changed snapshot or changed interpretation contract is a new migration input and must not silently reuse an existing run. A retry of the same run resumes it only if all compatibility fields match.

A deliberate new attempt over the same snapshot may be represented as a new run linked to the prior run, but it must not bypass prior imported mappings or duplicate business data. The implementation proposal must choose the precise retry-lineage mechanism before schema work.

### 3.2 Source occurrence identity

Use the already implemented identity format:

v1:{snapshotSha256}:{sourceIndex}:{recordSha256}

The inputs are the immutable snapshot digest, original array index, and digest of the exact raw record fragment. Store the exact key unchanged; do not re-derive it from a decoded invoice object.

The attempt/request idempotency scope is the tuple (migration_version, mapping_contract_version, occurrence_identity_version, source_occurrence_key). The run also binds the preflight and snapshot-format versions. This tuple distinguishes the exact processing contract for audit and retry.

However, **the durable source-occurrence-to-destination mapping must be globally unique by source_occurrence_key, independent of migration or mapping-contract version**. The occurrence key already includes the immutable snapshot digest, source index, record digest, and identity version. A later run or changed contract must not create a second destination invoice for the same source occurrence. If a mapping already exists under a different contract, report a conflict requiring an explicit, audited correction/recovery procedure; do not bypass it by generating a new versioned key.

The schema v8 attempt table also enforces a unique `attempt_idempotency_key`. The repository uses a distinct deterministic key for each durable attempt:

`legacy-invoice-import:{run_id}:{source_occurrence_key}:{attempt_number}`

The attempt number is monotonically increasing within the run/occurrence pair. This is intentionally different from the stable source-occurrence identity and the destination invoice's `legacy_record_key`; a retry creates a new attempt key but never a new occurrence identity. The destination invoice's legacy_record_key should use the stable source_occurrence_key (or a documented deterministic encoding of it), not the versioned attempt key. If the attempt key is hashed or length-limited, hash the canonical UTF-8 representation and retain all original components separately. Do not include an attempt number in either key.

### 3.3 Destination mapping

Each successfully imported occurrence must have exactly one durable mapping to its destination invoice. The mapping should record:
- run ID;
- migration version;
- source occurrence key;
- source snapshot digest;
- destination invoice primary key;
- import completion timestamp;
- mapping-contract version;
- destination content fingerprint or equivalent verification value.

The database must enforce global uniqueness of source_occurrence_key in the durable occurrence mapping, plus uniqueness of destination invoice mapping. Attempt idempotency is separately unique within the full processing-contract tuple. Check exact constraints against the current schema before implementation.

Do not add a unique constraint to the legacy invoice ID or serial merely to make migration easier. Multiple source occurrences may legitimately share either value.

## 4. Execution journal model

### 4.1 Run record

One record represents one immutable migration execution scope. It holds source and contract versions, lifecycle status, counts, actor provenance, and references to the snapshot manifest/export package and D3.2 review run.

Run-level status is derived from occurrence outcomes and reconciliation evidence. It must not become accepted merely because all eligible rows were written.

### 4.2 Occurrence record

One record exists for every source array occurrence, including malformed and duplicate-ID records. It stores:
- run ID and exact source occurrence key;
- source index and raw-record SHA-256;
- legacy invoice ID and serial as nullable diagnostic fields;
- preflight classification and versioned findings;
- party-review outcome reference/effective status;
- current execution status;
- destination invoice ID when imported;
- latest attempt number and last error classification;
- explicit hold/exclusion reason and actor when applicable;
- created/updated timestamps.

The raw record fragment remains recoverable from the immutable snapshot using the source index and occurrence identity. A quarantine view/index must make it easy to retrieve the exact original source fragment. Do not store only a parsed/re-serialized JSON object as evidence.

### 4.3 Attempt history

Each execution attempt is a separate append-only record. It should include:
- attempt ID and sequence;
- run and occurrence identity;
- idempotency key;
- start time, completion time, and worker/device identifier;
- claim/lease expiry where a claim is used;
- outcome: imported, already-imported, retryable-failure, permanent-failure, conflict, or abandoned;
- stable error code/category and diagnostic details;
- destination invoice ID and content fingerprint when successful.

Do not store secrets or unnecessary personal data in diagnostics. Error messages should be bounded and sanitized.

### 4.4 Event/audit history

Record explicit operator actions and material state changes: hold, release from hold, exclude, retry, conflict resolution, reconciliation, and acceptance/rejection. Keep actor, timestamp, reason, and relevant before/after state. Correct an earlier action with a new event; do not erase history.

The execution journal must not duplicate the full D3.2 party decision history. It should reference the effective party decision and record the party/role actually validated at import time.

## 5. Occurrence state machine

Recommended occurrence states:

| State | Meaning | Import eligibility |
|---|---|---|
| preflighted | Occurrence identity and raw evidence are recorded and record-level validation is complete | Depends on classification |
| ready | Valid under approved mapping contract and required party decision | Yes |
| held | Requires human review or has a blocking finding | No |
| excluded | Explicitly excluded by an authorized human decision, with reason | No |
| claimed | A worker has a time-bounded execution claim | In progress |
| imported | Invoice, lines, and mapping committed atomically | Already complete |
| retryable_failure | Attempt failed for a transient/recoverable reason | Yes, after retry policy |
| permanent_failure | Data or invariant failure requiring correction/new approved contract | No automatic retry |
| conflict | Existing destination data/mapping contradicts expected identity or content | No automatic retry |
| reconciled | Imported occurrence passed required reconciliation checks | Already complete |
| reconciliation_failed | Reconciliation found a mismatch | No cutover |

State changes must be validated against an explicit transition table:

- preflighted → ready only when all blocking validation and party-role requirements pass.
- preflighted → held for malformed, duplicate, unresolved, unsupported, or financially inconsistent records.
- held → ready only after explicit, auditable resolution and revalidation.
- ready → claimed through an atomic claim operation.
- claimed → imported only in the same transaction that commits invoice, all lines, successful attempt outcome, and mapping; mapping insertion follows the imported attempt/state writes so database-level mapping validation can enforce the complete success condition.
- claimed → retryable_failure, permanent_failure, or conflict only with a durable attempt result.
- An expired claim may be reclaimed after recording the prior attempt as abandoned; it must not imply that business data was imported.
- imported → reconciled or reconciliation_failed only through a recorded reconciliation result.
- excluded requires explicit authorization and a reason; it is not a way to hide malformed or inconvenient records.
- Reopening a permanent failure or conflict requires an explicit corrective action and audit event. Do not silently reset it to ready.

Run states should be derived or guarded by occurrence totals, reconciliation, and acceptance evidence. Suggested run states: prepared, executing, execution_blocked, execution_complete, reconciling, reconciliation_failed, reconciled, accepted, aborted. A run can be accepted only after the acceptance gate in section 10.

## 6. Import transaction and concurrency contract

### 6.1 Claim phase

Claiming an occurrence is a short database transaction:

1. Verify the run is compatible and not accepted/aborted.
2. Verify the occurrence is ready or eligible for retry.
3. Verify the current effective party decision and required party role.
4. Check for an existing occurrence mapping.
5. If a valid mapping already exists and destination content matches, return already-imported; do not insert another invoice.
6. If the mapping exists but the invoice is missing, or the invoice exists with a contradictory mapping/content, set or report conflict; do not repair by guessing.
7. Acquire a claim using a lease/claim token and monotonically increasing attempt number. Concurrent claim attempts must allow only one winner.

The claim transaction commits before the invoice transaction so a crashed worker can be detected. A lease is a recovery aid, not proof that an import committed.

### 6.2 Business import phase

The importer then opens one Drift transaction and revalidates the claim token, run compatibility, source identity, effective party decision, party role, and idempotency mapping.

Within that single transaction:
1. Insert the destination invoice using the approved mapper and generated destination identity.
2. Insert every validated invoice line in original source order.
3. Insert the successful `imported` attempt record.
4. Update the occurrence projection to `imported` and clear active claim fields.
5. Insert the unique occurrence-to-destination mapping; its database trigger verifies matching occurrence identity metadata, the successful attempt, imported state, and destination `legacy_record_key`.
6. Commit.

If any insert, constraint, validation, or state update fails, the entire transaction rolls back. No invoice without all its lines, no lines without their invoice, and no imported mapping without the corresponding invoice may remain.

Do not call external services, perform file I/O, or invoke non-transactional side effects from inside this transaction. Snapshot and export verification happen before import. Any database-generated IDs needed for the mapping must be created/obtained within the transaction.

### 6.3 Crash and retry behavior

- Crash before claim commit: no claim exists; another worker may claim.
- Crash after claim commit but before business transaction: lease eventually expires; attempt is marked abandoned and occurrence can be reclaimed.
- Crash during business transaction: SQLite rolls back the transaction; no invoice/lines/mapping/imported state should be visible.
- Crash after business transaction commit but before caller receives success: retry checks the unique mapping and returns already-imported after verifying destination integrity.
- Retry with same key and same source/contract: idempotent; no duplicate business rows.
- Same key with different source digest, occurrence index, record digest, or contract: reject as an identity/contract conflict.
- Existing invoice with no migration mapping is not automatically adopted, overwritten, or deleted. It requires an explicit conflict-resolution procedure.

### 6.4 Concurrency and locking

The initial migration should run as a single controlled local worker unless a demonstrated requirement justifies parallelism. Even then, the database must enforce uniqueness and serialize conflicting claims.

If multiple workers are later allowed:
- claims must be atomic and lease-based;
- a worker must verify its claim token inside the import transaction;
- stale workers must be unable to commit after a newer claim supersedes them;
- unique constraints remain the final protection against duplicate mappings;
- SQLite busy/locked errors are retryable only under a bounded policy with backoff;
- a retry must re-read mapping and destination state before attempting inserts.

No UI-level lock is sufficient.

## 7. Duplicate IDs, malformed records, and quarantine

### Duplicate legacy IDs

All occurrences sharing a legacy invoice ID remain separate source occurrences. The importer must not choose one, overwrite one, or deduplicate them automatically. They remain held until review determines whether they are separate documents, duplicate copies, or a conflict. Any approved treatment must retain every original occurrence and record the human decision.

### Malformed and unsupported records

Malformed JSON fragments, unknown invoice actions, unsupported numeric precision, invalid totals, inconsistent line data, missing party identity, and unresolved roles remain held with stable finding codes. Do not attempt a lossy conversion to make them importable.

### Quarantine requirements

Quarantine is an index/status over immutable source evidence, not a destructive move. It must provide:
- source snapshot digest and export-package reference;
- source index and exact occurrence key;
- exact raw fragment retrieval or whole-snapshot retrieval;
- preflight findings and human resolution history;
- current hold reason and status;
- any later corrective decision.

A held occurrence remains counted in run totals. A malformed record must never disappear because it cannot be decoded into an invoice model.

## 8. Mapping and business-data preservation

The importer must use the approved legacy-to-Drift mapper and a versioned mapping contract. Before implementation, compare every source field with the current Drift invoice and line schema.

Preserve, where present and valid:
- legacy invoice ID and serial as historical identifiers;
- original action text and recognized document type;
- customer/supplier display name and approved party link/role;
- original invoice date and relevant timestamps;
- totals, discounts, taxes, and line-level values under the approved precision policy;
- product/line order and original descriptive values;
- invoice-level paid and rest as historical aggregates;
- unknown legacy fields through retained raw source evidence.

Do not invent defaults for missing financial values. Any unavoidable mapping loss must be classified and approved before import; otherwise hold the occurrence.

Financial boundary: invoice-level paid and rest aggregates do not prove physical cash movement. This migration must not synthesize cash events, payment records, allocations, refunds, reversals, suspense entries, or accounting postings.

## 9. Snapshot export, restore, and execution recovery

The raw snapshot and manifest can now be exported as an independently recoverable, content-addressed package and restored into a separate staging directory. The implemented package contains:
- exact raw snapshot bytes/string;
- the original manifest with snapshot format, key-existence flag, byte length, SHA-256, capture time, and source key;
- content-addressed package directory naming and integrity validation for the raw file and manifest.

The following remain part of the full pre-cutover evidence-bundle requirement and are **not** included in the current raw-snapshot package:
- preflight report and its version;
- occurrence identity index;
- party-review run reference and exported decision evidence;
- execution journal export/checkpoint;
- package-level versioning and integrity metadata covering that complete evidence set.

Implemented raw-snapshot export writes into a temporary package directory, reads the copied raw bytes and manifest back, and independently recomputes SHA-256 and byte length before finalizing the package. An already existing verified package is reused; a corrupt or conflicting package is rejected rather than overwritten. Restore validates manifest structure and metadata, verifies the raw file's digest and length, and copies it into a separate staging directory. It rejects using the same directory as both package parent and staging destination.

The restore procedure for the **complete evidence bundle** remains open: it must also validate the preflight report, occurrence keys, D3 decision chains, D4 journal relationships/checkpoints, and any restored database integrity.

Restore procedure must:
1. validate package structure and supported versions;
2. verify all file lengths and digests;
3. verify snapshot digest against the run;
4. verify occurrence keys can be regenerated and match the journal;
5. verify journal relationships and decision chains;
6. restore to a staging location/database, never overwrite the only source copy;
7. run SQLite foreign-key and integrity checks where a database is restored;
8. produce a restore report and require explicit operator confirmation before resuming.

A missing or corrupt snapshot/export package blocks further import. Do not reconstruct source data from typed invoices, journal columns, or a partial export.

## 10. Reconciliation and acceptance gate

Reconciliation is occurrence-based, not merely a comparison of total invoice counts.

The report must account for every source occurrence exactly once as one of:
- imported and reconciled;
- held;
- explicitly excluded;
- failed/conflicted and unresolved.

For imported occurrences, verify:
- exactly one occurrence mapping;
- exactly one destination invoice;
- expected invoice-line count and order;
- all mapped values against the approved mapping contract;
- valid party ID and role;
- preserved historical aggregate fields;
- destination fingerprint matches the recorded import fingerprint;
- no orphan lines or mappings;
- foreign-key check and SQLite integrity check pass;
- database closes and reopens with consistent results.

For held/excluded occurrences, verify:
- original raw fragment remains recoverable;
- stable findings and decision provenance remain available;
- exclusion is explicit and authorized.

Also verify:
- source snapshot digest/byte length unchanged;
- total occurrence accounting equals preflight occurrence count;
- no duplicate destination mapping;
- retrying the same run produces no new invoice or line;
- no cash/ledger artifacts were synthesized.

A run is not accepted while any occurrence is unaccounted for, unresolved conflict exists, reconciliation has failed, the independent snapshot cannot be restored, or required evidence is missing. The owner must review the report and explicitly accept the result. Acceptance should record actor, timestamp, report digest, and accepted run/snapshot/contract identifiers.

## 11. Cutover and rollback boundary

Import completion and cutover are separate operations. Before cutover:
- SharedPreferences remains authoritative;
- imported Drift rows are migration output only;
- no application reads or writes are redirected;
- no source data is deleted.

Cutover requires a separately approved implementation and release plan, a reconciled/accepted run, verified export/restore, tested Drift repository coverage for every invoice lifecycle operation, and a defined maintenance/write-freeze strategy.

Rollback before cutover is straightforward: stop migration and leave the legacy source untouched. Imported staging data may be retained for diagnosis; it must not be blindly deleted if references or later work depend on it.

Rollback after cutover is not a database-file swap unless all post-cutover writes are accounted for. The plan must define:
- how writes made in Drift after cutover are exported/replayed or otherwise preserved;
- how a write freeze is enforced during recovery;
- how IDs and references remain stable;
- how conflicts between post-cutover writes and legacy state are resolved;
- how the app is returned to the previous repository without losing new invoices, edits, deletes, or payment relationships.

Do not implement uncontrolled dual-write as a rollback shortcut. Prefer a tested forward-recovery/replay strategy or an explicitly designed, bounded rollback window with a durable change log. The exact strategy must be designed and approved before cutover code.

## 12. Failure classification and operator actions

Use stable machine-readable categories, at minimum:
- source-integrity failure;
- unsupported snapshot/preflight version;
- malformed occurrence;
- duplicate legacy identity;
- unresolved/role-invalid party;
- mapping validation failure;
- transient database busy/locked;
- constraint/integrity failure;
- existing destination conflict;
- snapshot/export unavailable;
- reconciliation mismatch;
- actor/authorization failure.

Each category must define whether it is retryable, requires human correction, blocks the run, or requires a new migration contract. Never infer retryability from an exception message string alone.

Operator actions must be explicit and audited: retry, keep held, release after correction, exclude with reason, resolve conflict under an approved rule, reconcile, accept, or abort. The UI may not offer a generic skip-errors-and-continue action that loses occurrence accounting.

## 13. Test and verification requirements

Before production use, tests must cover:
- fresh database and schema upgrade fixtures;
- run/version/snapshot compatibility rejection;
- uniqueness of occurrence mapping;
- same-occurrence retry after success;
- same idempotency key with conflicting fingerprint;
- duplicate legacy IDs and byte-identical records at different indexes;
- malformed raw records retained in quarantine;
- party decision missing, stale, wrong-role, or superseded;
- invoice insert failure, line insert failure, mapping insert failure, and journal update failure, each proving full rollback;
- crash/expired-lease recovery;
- concurrent claim attempts and stale claim-token rejection;
- pre-existing destination invoice/mapping conflict;
- export copy corruption and restore verification failure;
- reconciliation mismatch and acceptance rejection;
- no synthesized cash events or allocations;
- repeat migration with zero additional business rows.

Run formatting, analysis, full tests, relevant integration tests, and database integrity checks. The test suite must prove transaction atomicity rather than only test happy-path repository methods.

## 14. Implementation sequence after design approval

Implementation should remain separately gated and be split into reviewable steps:

1. Repository audit and contract alignment: inspect current Drift invoice/line schema, importer, executor, snapshot service, party journal, and test fixtures; produce a field-by-field mapping matrix and confirm no existing equivalent execution tables.
2. Schema proposal: finalize execution-run, occurrence, attempt, event, and occurrence-mapping persistence with indexes, foreign keys, uniqueness, and immutable-history rules. Submit exact migration plan and rollback before approval.
3. Schema and migration tests: add the schema in a feature branch, preserve all existing rows, test upgrade from actual schema-v7 fixtures and fresh DB.
4. Journal repository: **implemented** run/occurrence/attempt/event persistence and transition validation without importing business invoices. Owner reports CI green.
5. Occurrence-key planner: **implemented** immutable source-occurrence planning, versioned mapping metadata, and exact raw invoice/product-line source-fragment preservation; owner reports the focused planner tests and analysis green.
6. Atomic importer: implement claim, transactional invoice/lines/mapping/state commit, failure injection, and idempotent retry.
7. Export/restore: implement independently verifiable snapshot package and staging restore.
8. Reconciliation: produce deterministic reports and acceptance evidence.
9. Operational workflow and cutover: separate approval, repository integration, and release steps.

Do not combine schema, importer, app cutover, and legacy deletion in one change.

The repository inspection and field mapping are recorded in [LEGACY_INVOICE_MIGRATION_EXECUTION_AUDIT.md](LEGACY_INVOICE_MIGRATION_EXECUTION_AUDIT.md) and [LEGACY_INVOICE_FIELD_MAPPING_MATRIX.md](LEGACY_INVOICE_FIELD_MAPPING_MATRIX.md).

## 15. Owner-approved design decisions

The owner approved the following D4 recommendations on 2026-11-26:

1. **Initial execution concurrency:** strictly one controlled local worker. Parallel execution is out of scope until separately justified and designed.
2. **Retry after terminal abort:** create a new run linked to the aborted run. Preserve the original run and all its attempt/event history.
3. **Actor identity:** use the authenticated application actor where available. Document that local database actor fields are audit metadata, not tamper-proof proof of identity.
4. **Snapshot retention:** independently export and verify the source snapshot before production import; retain it through the agreed recovery period. The exact retention duration and destination remain an operational decision before production use.
5. **Exclusion:** allow only as an explicit authorized action with a reason and immutable audit event. Authorization policy and eligible occurrence classes must be specified before implementation.
6. **Post-cutover recovery:** design and test forward-recovery/replay before cutover. Do not assume that restoring the old database file preserves post-cutover writes.
7. **Audit model:** keep append-only attempt history separate from append-only operator-action events.

These decisions approve the D4 design direction. The corrected schema v8 implementation is authorized within the schema-only boundary stated in section 1. Importer changes, export/restore implementation, production execution, and cutover still require separate explicit approval.

---

**End of D4 proposal — schema v8 implementation authorized within the schema-only boundary; importer and production migration remain unauthorized.**

## 16. Owner-approved field validation rule — blank required text

On 2026-11-26, the owner approved the following migration rule: an occurrence must be held for human review if the legacy invoice ID, invoice serial, customer name, or any product name is empty or whitespace-only.

Preflight must emit stable, field-specific findings. The exact original values remain preserved in the immutable source snapshot. The importer must not invent replacement values, silently substitute normalized values, discard the affected fields, or treat the occurrence as ready. Any later correction must be explicit, authorized, attributable, and auditable without changing the original source evidence.

This rule resolves the corresponding open question in the field-mapping matrix. Other field-mapping questions remain open. This is a design decision only; it does not authorize implementation.


## 17. Owner-approved field validation rule — negative product values

On 2026-11-26, the owner approved this D4 validation rule: hold an entire invoice occurrence for human review if any product line has a negative `weight`, `packageWeight`, `numberPackage`, or `price`.

Preflight must emit a stable finding identifying the source occurrence, product line, and field. No clamping, absolute-value conversion, line omission, or other silent correction is permitted. Preserve the original value in the immutable source snapshot. A later correction requires an explicit, authorized, attributable, auditable operator action and must not mutate source evidence.

Apply this check before database insertion, including negative package counts rejected by the current Drift schema. This approval does not define non-negative upper bounds or precision limits. It is a design decision only; schema and importer implementation remain separately gated and are not authorized by this approval.


## 18. Owner-approved field validation rule — party existence and role

On 2026-11-26, the owner approved the following D4 rule: hold an invoice occurrence for human review if the referenced party does not exist, lacks the required role, has a role inconsistent with the invoice action or effective review decision, or no longer matches the current effective party-review decision at import time.

The D4 importer must not create a missing party, add a missing role, change an existing role, or infer a replacement party. Release from hold requires an explicit, authorized, attributable, immutable review decision, followed by revalidation immediately before import. The original source snapshot remains unchanged.

The current legacy importer behavior that automatically adds missing party roles must not be reused in the D4 migration path. This approval defines policy only; it does not authorize party, schema, or importer implementation.


## Owner-approved field policy — date and time

On 2026-11-26, the owner approved the following rule for legacy `formattedDate` and `formattedTime` values:

1. Preserve the exact original strings in the immutable source snapshot.
2. Hold the entire invoice occurrence if either value has an invalid or unrecognized format.
3. Do not guess date order, locale, or timezone, and do not automatically convert ambiguous values.
4. Populate Drift `issued_at` only after supported source formats and timezone semantics have been explicitly established and covered by tests.

The exact persisted formats and timezone semantics remain an open mapping dependency. This policy is design-only and does not authorize schema or importer implementation.

## Owner-approved field policy — invoice action

On 2026-11-26, the owner approved this rule for historical invoice action validation:

- Recognized legacy values are `شراء` (purchase), `بيع` (sale), and `تخزين` (storage).
- A null, empty, or unrecognized `invoiceAction` holds the entire occurrence for human review and produces a stable validation finding.
- Preserve the exact original value in the immutable source snapshot.
- Never infer the action from the customer, products, or amounts, and never apply a default action.

The current application UI requires the user to select an action when creating an invoice. This is a defensive migration rule for historical, older, alternate-path, malformed, or corrupted persisted records; it is not a claim that the current UI permits actionless invoice creation. Design only; implementation remains separately gated.

## Owner-approved field mapping policy — original customer display name

On 2026-11-26, the owner approved this treatment for the legacy invoice `customerName` field: the resolved `party_id` and `party_role` remain authoritative; preserve the exact original display name in the immutable source snapshot and retain it in normalized `source_json` as supporting evidence. Do not add a dedicated invoice column solely for this migration. Reconsider a structured column only if a separate business requirement requires historical-name search or reporting.

This policy does not change the requirement to validate the effective party-review decision and current party role immediately before import. Design only; no schema or importer implementation is authorized.

## Owner-approved date/time destination mapping policy

On 2026-11-26, the owner approved this destination strategy for legacy invoice date/time: preserve the exact original `formattedDate` and `formattedTime` strings in the immutable source snapshot. Once the supported source formats and timezone semantics have been established and tested, convert the combined value into the existing Drift `issued_at` field. Do not add separate structured date or time columns solely for this migration; reconsider only if a separate business requirement justifies them.

Invalid or unrecognized values remain held, and ambiguous values must not be guessed or automatically converted. Design only; no schema or importer implementation is authorized.

## Owner-approved validation policy — invoice total and calculated line totals

On 2026-11-26, the owner approved this rule: if the legacy invoice `totalCost` differs from the sum of its calculated product line totals, hold the entire occurrence for human review.

The migration must preserve the original `totalCost` and every original product-line value in immutable source evidence. It must not recalculate or overwrite the invoice total, alter line values, omit lines, or silently adjust rounding to force agreement. Emit a stable validation finding identifying the mismatch and retain the compared values in the audit evidence where safely representable. Any later correction must be an explicit, authorized, attributable, auditable action that leaves original source evidence unchanged.

The exact arithmetic and precision contract for the comparison must be defined and tested before implementation. This approval is design policy only; it does not authorize schema, importer, or production migration changes.

## Owner-approved validation policy — historical payment aggregates

On 2026-11-26, the owner approved this rule: hold the entire invoice occurrence for human review if the legacy `paid` value is negative, exceeds the absolute invoice total, or if `rest` does not equal the absolute invoice total minus `paid`.

Preserve the original `totalCost`, `paid`, and `rest` values in immutable source evidence and retain them as historical invoice aggregates. Do not clamp, cap, recalculate, overwrite, or silently correct these values. Emit stable findings for each failed condition. Any later correction must be an explicit, authorized, attributable, auditable action that leaves original source evidence unchanged.

Historical `paid` and `rest` aggregates do not prove physical cash movement and must not be converted into cash events, payments, allocations, refunds, reversals, suspense entries, or accounting postings. This approval is design policy only; it does not authorize schema, importer, or production migration changes.


## Owner-approved validation policy — zero-value invoice totals

On 2026-11-26, the owner approved holding the entire invoice occurrence for human review when legacy `totalCost` is zero.

Preflight must emit a stable validation finding. Preserve the exact original total and every product-line value in immutable source evidence. Do not assume the invoice is a valid free transaction, invent or infer a replacement amount, modify lines, or otherwise auto-correct the occurrence. A later disposition requires an explicit, authorized, attributable, auditable operator action and must not mutate source evidence.

This is a defensive migration validation rule and does not imply that the current UI permits zero-value invoices. It is design policy only; schema, importer, and production migration implementation remain separately gated.

## Owner-approved validation policy — product numeric range and precision

On 2026-11-26, the owner approved this general D4 validation policy for legacy product numeric values:

- Non-finite values (NaN, positive infinity, or negative infinity) in weight, packageWeight, or price must be rejected as invalid source values.
- Hold the entire invoice occurrence for human review if any product value exceeds the supported numeric range of its destination field or cannot be safely represented by the approved mapping and arithmetic contract.
- Hold the occurrence if weight, packageWeight, or price exceeds the decimal precision explicitly supported by that contract.
- numberPackage must be an integer and fit the supported destination range.
- Never silently round, truncate, clamp, take absolute values, substitute, or otherwise alter a source value to force it into the destination representation.

Emit stable, field-specific findings identifying the source occurrence, product line, and field. Preserve exact original values in the immutable source snapshot. The exact destination bounds, decimal precision, business units, and safe arithmetic limits remain to be established and tested before implementation; this approval does not invent those thresholds. Negative values remain covered by the separate owner-approved negative-product rule.

This approval is design policy only. It does not authorize schema changes, importer implementation, or production migration execution.

## Owner-approved validation policy — calculated net product weight

On 2026-11-26, the owner approved this D4 validation rule: hold the entire invoice occurrence for human review if any product line has a negative calculated net weight:

`netWeight = weight - (packageWeight * numberPackage)`

Preflight must emit a stable finding identifying the source occurrence and affected product line. Preserve the exact original input values in the immutable source snapshot. Never clamp net weight to zero, alter the source inputs, omit the line, or silently correct the calculation. A later correction or disposition must be explicit, authorized, attributable, and auditable without mutating original source evidence.

This rule applies even when all individual inputs are non-negative. Calculation must respect the separately approved numeric-range and precision contract. This approval is design policy only; it does not authorize schema changes, importer implementation, or production migration execution.

## Owner-approved validation policy — zero calculated net product weight

On 2026-11-26, the owner approved this D4 validation rule: hold the entire invoice occurrence for human review if any product line has a calculated net weight equal to zero:

`netWeight = weight - (packageWeight * numberPackage)`

Preflight must emit a stable finding identifying the source occurrence and affected product line. Preserve exact original component values in the immutable source snapshot. Do not assume the line is a valid zero-quantity product, remove or omit it, substitute values, or silently alter the calculation. Any later disposition must be explicit, authorized, attributable, and auditable without mutating original source evidence.

This zero-net-weight rule is separate from the negative-net-weight rule. This approval is design policy only; it does not authorize schema changes, importer implementation, or production migration execution.


## Owner-approved validation policy — negative calculated product line total

On 2026-11-26, the owner approved holding the entire invoice occurrence for human review if any calculated product line total is negative.

The calculated value is:

`lineTotal = (weight - (packageWeight * numberPackage)) * price`

Preflight must emit a stable finding identifying the source occurrence and affected product line. Preserve exact original component values in immutable source evidence. Do not clamp the result, modify inputs, omit the line, or silently alter the calculation. Any later correction or disposition must be explicit, authorized, attributable, and auditable without mutating original source evidence.

This rule applies even if the individual inputs and calculated net weight pass their separate validations. Use the approved safe arithmetic/range/precision contract, which must be defined and tested before implementation. Design only; this does not authorize schema changes, importer implementation, or production migration execution.

## Owner-approved validation policy — zero calculated product line total

On 2026-11-26, the owner approved holding the entire invoice occurrence for human review if any calculated product line total equals zero.

The calculated value is:

`lineTotal = (weight - (packageWeight * numberPackage)) * price`

Preflight must emit a stable finding identifying the source occurrence and affected product line. Preserve exact original component values in immutable source evidence. Do not assume the line is intentionally free, remove or omit it, substitute values, clamp the result, or silently alter the calculation. Any later disposition must be explicit, authorized, attributable, and auditable without mutating original source evidence.

This rule applies even if the individual inputs and calculated net weight pass their separate validations. Use the approved safe arithmetic/range/precision contract, which must be defined and tested before implementation. Design only; this does not authorize schema changes, importer implementation, or production migration execution.

## Owner-approved validation policy — duplicate invoice serials

On 2026-11-26, the owner approved that duplicate legacy `invoiceSerial` values are non-blocking by themselves. They must not cause distinct source occurrences to be merged or held solely due to the duplicate serial.

The stable source-occurrence identity—not the serial—defines migration identity. Preserve each occurrence and its original serial independently, and emit a non-blocking audit finding so operators can review duplicate serials. This does not bypass other validation holds. Design only; schema changes, importer implementation, and production migration remain separately gated.

## Owner-approved validation policy — missing legacy customer ID

On 2026-11-26, the owner approved holding an invoice occurrence for human review whenever its legacy `customerId` is missing or null, regardless of whether `customerName` is populated.

Do not use automatic name matching to select or infer a party, even if the display name appears unique. Preserve the original source evidence and record a stable validation finding. The occurrence may be released only after an explicit, authorized, attributable party-resolution decision and immediate revalidation that the selected party exists and has the required role for the invoice action. This is a design rule only; it does not authorize schema or importer implementation.

## Owner-approved validation policy — customer ID references a nonexistent party

On 2026-11-26, the owner approved holding an invoice occurrence for human review whenever its legacy `customerId` is populated but does not resolve to an existing party in the current database.

Do not use `customerName` as an automatic fallback, create a replacement party, or silently alter the source ID. Preserve original source evidence and record a stable validation finding. Release is permitted only after an explicit, authorized, attributable party-resolution decision and immediate revalidation that the selected party exists and has the required role for the invoice action. This is a design rule only; it does not authorize schema or importer implementation.


## Owner-approved policy — historical customer-name discrepancy

When `customerId` resolves to an existing party with the required role, but the invoice's original `customerName` differs from that party's current display name:

- Preserve the exact original `customerName` as historical source evidence in the immutable raw snapshot and normalized source evidence.
- Keep the resolved `party_id` and `party_role` as the authoritative party link; do not resolve identity from the name or replace the original name with the current party display name.
- Treat the discrepancy as a non-blocking audit finding. Do not hold or exclude the occurrence solely because these names differ.
- Do not mutate the party's display name or the invoice's source name to make them match.
- This is a design policy only; it does not authorize implementation or migration execution.


## Owner-approved policy — duplicate legacy invoice IDs

If two or more source occurrences contain the same legacy invoice `id`, but have distinct stable source-occurrence identities:

- Treat each source occurrence as a separate migration occurrence and preserve it independently.
- Do not merge, deduplicate, overwrite, or hold an occurrence solely because its legacy invoice ID duplicates another occurrence's ID.
- Use the stable source-occurrence key, not the legacy invoice ID, as the migration identity and idempotency basis.
- Preserve each original legacy invoice ID as diagnostic historical metadata.
- This policy does not override holds caused by other independently approved validation findings, and it does not authorize implementation or migration execution.


## 14. Approved schema v8 status vocabularies

On 2026-11-26, the owner approved and froze these database-enforced values:

- Run status: `prepared, executing, execution_blocked, execution_complete, reconciling, reconciliation_failed, reconciled, accepted, aborted`.
- Occurrence execution status: `preflighted, ready, held, excluded, claimed, imported, retryable_failure, permanent_failure, conflict, reconciled, reconciliation_failed`.
- Attempt outcome: `imported, already_imported, retryable_failure, permanent_failure, conflict, abandoned`.

These lists define allowed values only. Repository-level state-transition validation is implemented in the D4 journal repository. The original schema approval was limited to schema v8, generated Drift code, and schema-focused tests; importer implementation was authorized separately afterward and is recorded below. Production migration remains unauthorized.


## 15. Implementation status update — D4 journal repository

The schema-v8 occurrence-aware journal repository is implemented on `main`. It registers source occurrences against the matching D3 party-review run and effective decisions; manages claims, lease expiry, and append-only failed/abandoned attempts; validates supported run and operator occurrence transitions; and records audit events. The owner reports CI green for the repository stage.

The journal repository deliberately separates claim/attempt lifecycle management from destination invoice persistence. Successful import outcomes and occurrence mappings are now written by the separate atomic importer in the same transaction as the destination invoice and all invoice lines. No SharedPreferences mutation, export/restore, reconciliation, or cutover is included.


## 16. Implementation status update — D4 atomic importer

The occurrence-level atomic importer is implemented on `main`. The owner reports CI green for this stage.

### Import contract implemented

1. The importer reads the snapshot file bytes itself and verifies the SHA-256 digest and byte length against the registered run. It extracts the exact top-level source occurrence fragment and verifies its source index, record digest, occurrence identity, and exact draft source JSON. A caller-supplied snapshot-verification boolean is not accepted as proof.
2. Inside the Drift transaction, it validates the run's immutable processing contract, registered ready occurrence, active claim-token hash, unexpired lease, attempt metadata, and current effective D3 party-review decision. It also revalidates that the selected party still has the required role.
3. It reuses a compatible currency and matching financial account or creates the required currency/account transactionally. It does not create parties, add roles, or change roles.
4. It rejects an invoice already present by source occurrence key or destination invoice ID when no verifiable mapping exists. Existing mappings are accepted only when their run/snapshot/occurrence/version metadata, occurrence state, destination invoice, and destination content fingerprint all match the requested import.
5. One transaction writes the invoice, ordered invoice lines, successful attempt record, imported occurrence state, and unique occurrence mapping. Any failure rolls back the complete set of writes.
6. A successful replay verifies the mapped destination and its content fingerprint, then returns the existing invoice without duplicating business or journal records.
7. Failure-injection coverage verifies rollback after a line insert failure; additional tests cover successful import, replay, snapshot mismatch, and expired claims.

The deterministic attempt idempotency key remains scoped to run, source occurrence, and attempt number:
`legacy-invoice-import:{run_id}:{source_occurrence_key}:{attempt_number}`.

### Explicit exclusions

This implementation is an atomic import primitive only. It does not:
- change or delete SharedPreferences source data;
- connect or reuse the old ID-keyed `LedgerImportExecutor`;
- synthesize cash events, payment allocations, refunds, reversals, suspense entries, or accounting postings from historical invoice aggregates;
- export the complete migration evidence bundle (preflight report, occurrence index, D3 party-review evidence, and D4 execution-journal checkpoint);
- reconcile all source occurrences and destination records;
- switch operational invoice reads/writes to Drift;
- perform production migration or cutover.

Those remain separate, gated work items. The owner must review reconciliation evidence and explicitly approve any future cutover.


## 17. Implementation status update — verified raw-snapshot export and staging restore

The snapshot service now exports the exact captured `saved_invoices` raw value and its manifest into a content-addressed package in a caller-selected destination. Export verification reads the package back and checks SHA-256 and byte length before finalization. Restore validates the manifest and raw bytes and copies them into a separate staging directory; it never overwrites the source package or touches live SharedPreferences or Drift. The implementation preserves the distinction between a missing key and an existing empty value, validates source key and capture metadata, reuses an already verified package on repeat operations, and rejects corrupt/conflicting destinations. The owner reports CI green for this stage.

This completes only the raw-snapshot export/restore milestone. The full evidence bundle (preflight report, occurrence index, D3 party-review evidence, and D4 execution-journal checkpoint), occurrence reconciliation, formal owner acceptance, operational Drift repository integration, post-cutover recovery, and separately approved cutover remain outstanding.


## Implementation status update — read-only occurrence reconciliation

A read-only reconciliation service is implemented on `main`. Given a registered run, its immutable raw snapshot, and the matching occurrence-aware plan, it produces a structured report covering source occurrence identity and count, journal registration, imported/held/excluded/unresolved disposition, occurrence mapping metadata, destination invoice and ordered line values, exact source JSON, destination content fingerprints, financial-account and current party-role references, attempt sequence/idempotency identity, unexpected destination invoices or allocations, and SQLite/foreign-key integrity.

The report distinguishes **consistency** from **completeness**. Held and excluded occurrences can be fully accounted for; ready, retryable, failed, or otherwise unfinished occurrences remain unresolved until they reach an explicitly accounted-for disposition. A report passes only when it has no findings, database integrity checks pass, and no unresolved occurrences remain. The service does not itself make operator dispositions or owner-acceptance decisions.

Focused tests cover a ready occurrence reported as unresolved without mutating journal state, a successful import reconciling cleanly, and detection of snapshot and destination-line tampering. The owner reports CI green for this stage.

This milestone is read-only and does not change the Drift schema, SharedPreferences, invoice source of truth, or production workflow. It does not synthesize historical cash events, allocations, refunds, reversals, suspense entries, or accounting postings. Formal owner acceptance, complete evidence-bundle export, operational Drift invoice repository integration, post-cutover recovery, and separately approved cutover remain outstanding.


## 18. Implementation status update — complete migration evidence bundle

The immutable evidence-bundle exporter and staging restore are implemented on `main`. The owner reports `flutter analyze` and `flutter test` green for this stage.

The exporter combines the exact raw snapshot and its manifest with:

- the record-level preflight report and deterministic source-occurrence index;
- the linked D3 party-review run, occurrence registrations, and decision history;
- the D4 execution run, occurrence states, attempt history, append-only audit events, and occurrence mappings;
- the read-only source-to-destination reconciliation report.

The bundle manifest records its format version, D3/D4 run identifiers, snapshot digest and byte length, migration/occurrence/preflight/mapping contract versions, Drift schema version, and every component's relative path, SHA-256 digest, and byte length. Export verifies component writes and refuses to overwrite an existing destination.

Restore validates required component coverage, relative-path safety, every component digest and length, raw-snapshot identity, D3/D4 run and contract linkage, and matching occurrence identities/counts across preflight, occurrence index, D3 registrations, and D4 registrations. It then copies the verified package into a separate staging directory. The restore operation does not write to Drift, SharedPreferences, journal state, or the live source package.

This is evidence packaging and staging restore only. It does not import restored journal records, change the operational invoice repository, create historical cash events/allocations/refunds/reversals/suspense/accounting postings, or authorize production migration or cutover. The remaining migration gates are generation and review of the bundle for the actual migration run, formal owner acceptance, Drift-backed operational invoice repository/lifecycle integration, post-cutover recovery, and separately approved cutover.


## 19. Implementation status update — invoice schema v9

The invoice schema v8-to-v9 migration is implemented on `main` in commit `3f657b9` (2026-12-06).

The migration advances Drift's schema version to 9 and rebuilds the `invoices` table to add:

- `customer_name_snapshot`, `formatted_date_snapshot`, and `formatted_time_snapshot`;
- `subtotal_minor`, `discount_type`, `discount_input_value_decimal`, and `discount_amount_minor`;
- `display_order`.

It expands the invoice action constraint to include `manufacture`. Existing v8 invoice values are copied into the replacement table. Values unavailable in the historical schema remain null; the migration does not infer customer-name/date/time snapshots, subtotal/discount metadata, or historical display order. The migration recreates invoice-related indexes and validation triggers inside the existing atomic migration boundary and relies on the database's foreign-key and integrity checks.

The focused v8-to-v9 upgrade test covers an existing invoice and invoice line, preservation of legacy values, null values for unrecoverable v9 fields, and acceptance of a manufacture invoice after upgrade. The owner reports `flutter analyze`, focused database tests, and the full `flutter test` suite passed. GitHub Actions CI for commit `3f657b9` completed successfully.

**Scope boundary:** This schema migration does not implement or integrate the operational invoice repository, change the SharedPreferences invoice source of truth, perform live invoice migration/cutover, or create stock, cash, allocation, refund, reversal, suspense, or accounting effects. Production cutover remains separately gated by operational repository/lifecycle integration, formal owner acceptance, post-cutover recovery, and explicit approval.
