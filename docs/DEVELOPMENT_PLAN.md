# Arqamy — Development Plan

**Repository:** `Ahmednahrawy/arqamy`  
**Branch:** `main`  
**Current main baseline:** D4 occurrence-aware mapper, schema-v8 execution journal, occurrence-level atomic invoice importer, verified raw-snapshot export/staging restore, read-only source-to-destination occurrence reconciliation, immutable migration evidence-bundle export/staging restore, and the v8-to-v9 invoice schema migration are implemented. GitHub Actions CI is green for commit `3f657b9`; Drift schema version **9**.  
**Product direction:** Global, modular business management SaaS  
**Status:** Approved roadmap — implementation remains phase-gated and requires separate approval for code/schema changes

---

## 1. Product vision

Transform Arqamy from an invoice-focused Flutter application into a configurable, multi-business business-management platform for small and medium-sized businesses.

### Initial market

- Retail
- Wholesale
- Distribution
- Services

Manufacturing and other industries can be introduced through future industry-specific modules.

### First platforms

- Android
- Web

iOS, Windows, and macOS remain future platform targets.

### Core principles

1. Modular architecture with shared business services.
2. Strict tenant and business data isolation.
3. Offline-first operation and reliable synchronization.
4. Drift as the local database source of truth.
5. Lossless migration of existing customer data.
6. Financial and inventory integrity.
7. Configurable permissions and approval workflows.
8. Arabic/English localization, RTL/LTR, and global formatting.
9. Progressive activation of advanced modules.
10. Incremental implementation with automated verification.

---

## 2. Current repository baseline

**Verified baseline:** `main` at `3f657b9` (2026-12-06); Drift schema version **9**.

The repository currently contains:

- Flutter application using Provider.
- SharedPreferences key `saved_invoices` remains the operational invoice source of truth.
- Drift/SQLite database at schema version **9**. The v8-to-v9 migration adds operational invoice snapshots, discount metadata, display ordering, and the `manufacture` action while leaving unrecoverable historical values null.
- Financial ledger domain, repositories, and invoice import planner/executor.
- Customer/party registry and role model.
- Legacy invoice raw-snapshot, record-level preflight, deterministic source-occurrence identity, party-resolution planning, persistent party-review journal, occurrence-aware import planner, and atomic importer with focused integrity tests.
- D4 schema v8 execution journal, claim/recovery repository, atomic invoice/line/attempt/occurrence/mapping transaction, and I3 preflight validation for required text, product numeric safety/precision, financial reconciliation, party identity/role, date/time semantics, supported actions, and non-blocking duplicate invoice IDs/serials.
- Invoice bootstrap/retry handling and regression coverage for storage-read failures.
- Fixed-point `Money` implementation.
- Arabic/English ARB localization.
- Invoice PDF generation, WhatsApp PDF sharing, and Excel export/sharing.
- Backup and restore functionality.
- GitHub Actions CI for Flutter analysis and tests.

The completed engineering work is recorded in [`finished_tasks.md`](finished_tasks.md). Do not re-add completed tasks to the active roadmap unless a later audit finds a regression.

### Current architecture boundary

The legacy invoice store is **not yet migrated**. Drift currently supports the ledger/customer foundation and migration-review journal, but ordinary invoice reads and writes still use SharedPreferences. The newer D4 preflight service reports duplicate invoice IDs and serials as non-blocking findings while preserving distinct source occurrences. The older `LedgerImportPlanner` remains unsafe for production migration: it still uses `saved_invoices/{invoice.id}` as its source key and holds duplicate IDs. Do not remove that hold or enable this legacy planner as a workaround. The `LegacyInvoiceOccurrenceImportPlanner` uses the complete immutable source-occurrence identity and records migration/preflight/mapping-contract versions. The separate `LegacyInvoiceAtomicImporter` now executes a claimed occurrence transactionally. Its invoice-level `sourceJson` preserves the exact raw occurrence fragment, and its line-level `sourceJson` now preserves each exact raw product fragment, including unknown fields, numeric representation, nested values, whitespace, and source order. The mapper validates fragment count and required values against the preflighted model. Mapping contract version is 2. Do not connect the old planner/executor to production migration.

### Open high-priority risks

- The exposed Android upload-key incident is not closed: Google Play confirmation of the replacement upload key, replacement-key release verification, and historical Git cleanup remain pending. See [`SECURITY_REMEDIATION_STATUS.md`](SECURITY_REMEDIATION_STATUS.md).
- The current SharedPreferences invoice format remains a single serialized value and is not yet the authoritative-data migration target.
- The snapshot service exports the exact raw snapshot and manifest. The evidence-bundle service now packages that snapshot with preflight findings, source-occurrence index, linked D3 party-review run/occurrences/decisions, D4 execution run/occurrences/attempts/events/mappings, and reconciliation report. Each component is verified by SHA-256 and byte length; restore validates package metadata and occurrence coverage before staging into a separate directory. Formal owner acceptance remains outstanding.
- Invoice-level historical `paid` and `rest` aggregates must not be converted into cash events or allocations without separate evidence and authorization.
- The read-only reconciliation service checks source occurrence identity and coverage, journal and attempt state, destination invoice/line content and fingerprints, party/account references, unexpected allocations, and SQLite/foreign-key integrity. It produces an auditable report but does not constitute formal owner acceptance or authorize cutover.
- The Drift import path still needs a production invoice repository, lifecycle integration, a complete evidence bundle, formal owner acceptance, and a post-cutover rollback strategy.
- On commit `3f657b9`, the owner reports `flutter analyze`, both focused database test files, and the full `flutter test` suite passed. GitHub Actions CI completed successfully. Local Drift code generation completed with non-fatal parser warnings for existing custom table constraints; payment-ledger multiple-database warnings also remain an investigation item and were not suppressed.

## 3. Target architecture

### 3.1 Application architecture

Use a modular monolith with clear boundaries.

Each feature should have:

- `domain/` — entities, value objects, business rules, and interfaces.
- `application/` — use cases and orchestration.
- `data/` — repositories, local persistence, remote data sources, and mapping.
- `presentation/` — screens, widgets, and state management.

Suggested structure:

```text
lib/
  app/
    bootstrap/
    routing/
    configuration/

  core/
    database/
    errors/
    security/
    synchronization/
    localization/
    networking/
    services/
    widgets/

  features/
    identity/
    organizations/
    businesses/
    branches/
    users/
    customers/
    suppliers/
    catalog/
    inventory/
    sales/
    purchasing/
    payment_ledger/
    finance/
    reporting/
    settings/
```

Do not move all existing files immediately. Introduce the structure incrementally, feature by feature.

### 3.2 State management

Keep Provider during the initial transformation.

Standardize provider responsibilities and prevent business rules from being embedded in widgets.

Do not introduce a broad state-management rewrite unless a verified technical limitation requires it.

### 3.3 Local database

Drift/SQLite becomes the authoritative local persistence layer.

Requirements:

- Repository interfaces for all business data.
- Transactional operations.
- Foreign-key integrity.
- Explicit schema versions.
- Auditable migration history.
- Idempotent data migration.
- Safe recovery and backup.
- Appropriate indexes and query performance.

Retain SharedPreferences for lightweight preferences, not business transactions.

### 3.4 Cloud architecture

Recommended direction:

- Versioned backend API.
- Relational server database, preferably PostgreSQL.
- Explicit tenant and business isolation.
- Authentication and authorization at the server.
- Central audit and approval services.
- Object storage for documents and attachments.
- Push notification service.

Evaluate Firebase Authentication, messaging, and storage as supporting services. Do not assume Firebase Core initialization provides cloud persistence or authorization.

The backend should initially be a modular monolith, not a collection of microservices.

### 3.5 Tenant and business identity

Distinguish:

- User identity.
- Organization membership.
- Business.
- Branch.
- Operational unit.
- Warehouse.

Every business transaction must carry an explicit business scope.

Enforce tenant isolation in repositories, server authorization, and database constraints where applicable. UI visibility is never sufficient security.

---

## 4. Implementation roadmap

### Phase 0 — Critical stabilization and security

**Priority: Security remediation remains open**

The invoice cold-start overwrite mitigation and startup bootstrap are complete; see [`finished_tasks.md`](finished_tasks.md).

Remaining tasks:

1. Complete the Android upload-key reset with Google Play confirmation.
2. Verify a release artifact using the replacement upload key after confirmation.
3. Complete a reviewed Git-history cleanup plan and execute it only after explicit approval, preserving unique branch and open-PR work.
4. Verify all relevant refs and reachable history after cleanup.

**Acceptance criteria:**

- Google Play confirms the replacement upload certificate is active.
- A release artifact is signed with the accepted replacement upload key and its certificate is verified.
- Exposed signing material is removed from reachable history to the extent supported by GitHub, with limitations documented.
- No old compromised key is used for new releases.

### Phase 1 — Application foundation and architecture

**Status: Foundation partially implemented.**

Completed bootstrap and regression work is tracked in [`finished_tasks.md`](finished_tasks.md).

Remaining tasks:

- Establish and enforce repository and use-case boundaries for the operational invoice workflow.
- Define shared error handling and structured logging.
- Standardize ID generation and timestamps across business records.
- Define and test database migration conventions, including upgrade, rollback/recovery, and migration-fixture coverage.
- Add formatting enforcement and relevant Android/Web build validation to CI.
- Re-audit the current code and update `docs/AUDIT.md` against the current `main` baseline.

**Acceptance criteria:**

- Business initialization is centralized.
- New business data access is separated from presentation.
- Existing invoice workflows continue to function.
- Architecture rules are documented and testable.
- CI validates formatting, analysis, tests, and the agreed build targets.

### Phase 2 — Legacy data migration and Drift adoption

**Status: Design and review foundation implemented; production import and cutover remain incomplete.**

Completed foundations are tracked in [`finished_tasks.md`](finished_tasks.md):

- Verified raw snapshot capture and manifest.
- Record-level legacy invoice preflight, including I3.10 date/time validation, I3.11 strict action whitelist, and I3.12 non-blocking duplicate-ID visibility.
- Deterministic source-occurrence identities.
- Party-resolution planning and human review.
- Persistent party-review journal (D3.2).
- Drift invoice schema v9, including historical snapshots/discount/order fields and the `manufacture` action; the v8-to-v9 migration is implemented and CI-verified.

Remaining tasks, in dependency order:

1. Review and approve the updated [`DRIFT_MIGRATION_DESIGN.md`](DRIFT_MIGRATION_DESIGN.md) as the current design baseline.
2. [x] Add verified raw-snapshot export and staging restore. The export package preserves the exact raw bytes and manifest, distinguishes a missing key from an empty value, verifies SHA-256/length, and restores only to a separate staging directory. Export/restore does not mutate SharedPreferences or Drift.
3. [x] Implement the **migration execution journal** separately from the D3 party-review decision journal, including occurrence registration, claims, leases, attempt history, operator dispositions, and audit events.
4. [x] Implement occurrence-key import idempotency against the complete source-occurrence key and immutable snapshot/processing contract. The atomic importer verifies the source occurrence and destination mapping; keep the older `saved_invoices/{invoice.id}` ID-keyed planner/executor out of the production path and retain its duplicate-ID safeguards.
5. [x] Carry approved I3 findings and dispositions through the occurrence-aware planner and execution journal so held records remain traceable; the importer accepts only registered ready occurrences and does not re-infer or auto-correct source values.
6. [x] Implement invoice-plus-lines-plus-successful-attempt-plus-occurrence-state-plus-mapping as one atomic transaction, with retry-safe execution and failure-injection tests.
7. [x] Implement read-only occurrence reconciliation for source coverage, occurrence/mapping/attempt identity, destination invoice and ordered lines, financial account/party-role references, historical allocation safeguards, and database integrity checks. The owner reports CI green; reconciliation output remains subject to formal owner review and acceptance.
8. Define and test post-cutover rollback/recovery for writes created after cutover.
9. Implement a Drift-backed invoice repository behind an application-facing interface.
10. Integrate all invoice lifecycle operations with one authoritative repository.
11. [x] Complete export of the preflight report, occurrence index, D3 party-review evidence, D4 execution-journal checkpoint, and reconciliation report as a verifiable evidence bundle with separate staging restore.
12. Obtain explicit owner acceptance of reconciliation before a separately approved cutover.
13. Retain the raw source snapshot and migration evidence for the agreed recovery period.

**Migration rules:**

- Never assume duplicate legacy IDs are unique source identities.
- Preserve every source occurrence, including malformed records.
- Never guess ambiguous customer/supplier mappings.
- Never silently convert unresolved amounts into a currency.
- Preserve historical financial values.
- Never synthesize cash events, payment allocations, refunds, or accounting entries from invoice-level `paid`/`rest` aggregates.
- Make import idempotent against the immutable occurrence identity and migration version.
- Keep legacy data unchanged until acceptance and cutover approval.
- Do not introduce uncontrolled dual-write between SharedPreferences and Drift.

**Acceptance criteria:**

- A byte-for-byte recoverable source snapshot is independently verified.
- Every source occurrence has exactly one accounted-for status.
- Every imported invoice maps to exactly one source occurrence.
- Duplicate and malformed records are preserved and explicitly held.
- Financial totals and line values reconcile under an approved precision policy.
- No unsupported cash history is synthesized.
- Repeating the same migration creates no additional business records.
- Failed migrations can be resumed or safely recovered.
- Cutover occurs only after reconciliation and explicit owner approval.

### Phase 3 — Identity, organizations, and business foundations

Tasks:

- Authentication and account recovery.
- Global user identity.
- Organization membership.
- Multiple businesses per account.
- Business switching and workspace context.
- Branch and organizational hierarchy.
- Role-based authorization.
- Granular permissions.
- Approval policies.
- Audit events.
- Data lifecycle and retention policies.

**Acceptance criteria:**

- A user can belong to multiple organizations.
- Different roles work independently in different businesses.
- Cross-business access is denied by default.
- Sensitive operations enforce authorization outside the UI.
- Important changes are auditable.

### Phase 4 — Master data and commercial foundations

Implement:

- Customers and suppliers.
- Universal product/service catalog.
- Product variants.
- Units and conversions.
- Currencies and exchange rates.
- Pricing lists and customer-specific pricing.
- Tax configuration.
- Document numbering.
- Document templates.

Start with the requirements necessary for the initial industries.

**Acceptance criteria:**

- Products and services can coexist.
- Historical documents retain their original pricing and currency context.
- Customer and supplier identities are stable.
- Master data respects business boundaries.

### Phase 5 — Inventory and purchasing foundations

Implement in dependency order:

1. Inventory movement ledger.
2. Warehouses and locations.
3. Stock receipts and issues.
4. Transfers and adjustments.
5. Unit conversions.
6. Stock reservations.
7. Purchase requests.
8. Purchase orders.
9. Goods receiving.
10. Supplier returns.
11. Basic inventory valuation.
12. Reconciliation and stock reports.

Add configurable FIFO, weighted average, and other approved costing methods without rewriting historical movements.

Advanced WMS, quality management, lot genealogy, and demand forecasting follow after the core inventory engine is stable.

**Acceptance criteria:**

- Every stock change has a source and traceable movement.
- Concurrent operations cannot silently corrupt balances.
- Transfers preserve quantity and valuation consistency.
- Inventory balances can be reconciled.

### Phase 6 — Sales, POS, and financial integration

Implement:

- Quotations and sales orders.
- Invoices and partial fulfillment.
- Customer credit and payment terms.
- Returns and refunds.
- POS.
- Customer and supplier payment workflows.
- Cash and bank accounts.
- Expenses.
- Accounts receivable/payable.
- Payment allocation.
- Basic accounting integration.
- Financial reporting.

Preserve the approved Payment Ledger rules:

- Distinguish cash received from cash paid.
- Preserve correction and reversal history.
- Count corrected cash events once.
- Use suspense/reconciliation balances when recognition is reversed without cash return.
- Require authorized evidence-based suspense resolution.
- Support multiple partial refund payouts within the authorized target.

Operational document status, accounting recognition, inventory movement, and physical cash movement remain separate concepts.

**Acceptance criteria:**

- Payments cannot be allocated beyond eligible balances.
- Refunds and corrections remain auditable.
- Sales and purchase totals reconcile.
- Inventory and financial operations are transactionally consistent.

### Phase 7 — Offline/cloud synchronization and web platform

Tasks:

- Cloud API and server persistence.
- Device identity and synchronization state.
- Local outbox/inbox.
- Idempotent synchronization.
- Conflict detection and resolution.
- Versioned records.
- Approval separated from synchronization.
- Offline POS.
- Multi-device testing.
- Web-responsive business workspace.
- Role-specific dashboards.

Never silently overwrite financial or inventory records.

**Acceptance criteria:**

- Offline operations can be synchronized safely.
- Duplicate delivery does not duplicate financial events.
- Conflicts remain visible and recoverable.
- Unauthorized cross-business data access is prevented.
- Android and Web share the same business rules.

### Phase 8 — Advanced platform modules

Deliver incrementally:

- Advanced WMS.
- Procurement and sourcing.
- Quality management.
- Replenishment and demand planning.
- Advanced accounting and treasury.
- HCM and payroll.
- CRM and customer service.
- Project and task management.
- Marketing automation.
- E-commerce and omnichannel commerce.
- BI and advanced analytics.
- Workflow automation.
- AI agents and intelligence.
- Public APIs, SDKs, and integrations.
- Subscription and entitlement management.
- Industry-specific solution packs.

Each module must have explicit dependencies, activation rules, permissions, and acceptance criteria.

---

## 5. Security and governance

Security is foundational.

Requirements:

- Strict tenant isolation.
- Server-enforced authorization.
- Least privilege.
- MFA and secure account recovery.
- Encryption in transit and at rest.
- Secure secret and signing-key management.
- Audit trails.
- Device/session management.
- Privacy and consent management.
- Backup and recovery.
- Incident response.
- Retention and deletion policies.

AI agents must operate under the same business and user permissions as normal users.

No AI agent may bypass approval policies or perform irreversible financial or inventory operations without explicit authorization.

Compliance certifications must not be claimed until independently verified.

---

## 6. Testing and quality strategy

Every phase must include tests.

### Unit tests

- Money and rounding.
- Business rules.
- Pricing and tax calculations.
- Inventory costing.
- Permissions.
- Approval rules.
- Synchronization conflict logic.

### Integration tests

- Drift repositories.
- Database migrations.
- Invoice persistence.
- Ledger operations.
- Payment allocation.
- Backup and restore.
- Legacy migration.
- Offline synchronization.

### Widget tests

- Invoice creation and editing.
- Customer and supplier workflows.
- POS.
- Inventory operations.
- Approval interfaces.
- Arabic/English and RTL/LTR.

### End-to-end tests

- Business setup.
- Multi-business switching.
- Sales and purchasing.
- Stock movements.
- Payments and refunds.
- Offline operation.
- Data export and recovery.

### CI requirements

For every pull request:

- Formatting verification.
- Flutter analysis.
- Unit and widget tests.
- Database migration tests.
- Relevant integration tests.

Build Android and Web in their appropriate release-validation stages.

---

## 7. Delivery and change-management rules

- One feature or tightly related change at a time.
- Inspect current repository state before implementation.
- Explain the proposed change before editing.
- Obtain approval before schema or architecture changes.
- Define migration and rollback before data changes.
- Preserve existing behavior unless explicitly changed.
- Run tests and builds after each implementation step.
- Review the final diff.
- Report changed files, test results, and known limitations.
- Stop and request approval before beginning the next feature.

Do not create speculative infrastructure for future modules before a concrete dependency requires it.

---

## 8. Immediate next sequence

The D4 schema-v8 execution journal, v9 invoice schema extension, I3 preflight rules, occurrence-aware planner, source-fragment-aware mapper, occurrence-aware execution-journal repository, atomic importer, raw-snapshot export/staging-restore path, read-only reconciliation, and complete evidence-bundle export/staging-restore path are implemented. The mapper preserves exact invoice and product-line JSON; the importer verifies the actual snapshot bytes and source occurrence, revalidates the active claim and effective party decision, and commits the invoice, ordered lines, successful attempt, imported occurrence projection, and unique mapping in one Drift transaction. The snapshot package preserves the exact raw source bytes and manifest and verifies the exported/restored bytes by digest and length. The owner reports CI green for the snapshot export/restore stage.

1. Review the exported evidence bundle and reconciliation report; record formal owner acceptance only after reviewing a real migration run.
2. Integrate a Drift-backed operational invoice repository and define post-cutover rollback/recovery.
3. Keep SharedPreferences unchanged, do not connect the old ID-keyed executor, and do not perform cutover without separate explicit approval.

Security-key remediation remains a parallel open risk and must not be represented as complete.

**Current migration milestone:** The atomic occurrence import primitive, independently recoverable raw-snapshot package, read-only reconciliation, complete verifiable evidence-bundle export/staging restore, and v8-to-v9 invoice schema migration are implemented. This is not production migration authorization: formal owner acceptance, operational repository integration, post-cutover recovery, and separately approved cutover remain outstanding.

---

## 9. Definition of success

Arqamy is ready for its first major SaaS release when:

- Multiple independent businesses can operate under one account.
- Business data is isolated and access-controlled.
- Customers, suppliers, products, and services share consistent identities.
- Sales, purchasing, inventory, and payments operate on reliable repositories.
- The Payment Ledger preserves financial integrity.
- Android and Web support the agreed core workflows.
- Offline changes synchronize safely.
- Arabic/English and RTL/LTR work throughout the application.
- Backups, migration, and recovery are tested.
- CI validates every change.
- Advanced modules can be enabled progressively without destabilizing the core platform.
