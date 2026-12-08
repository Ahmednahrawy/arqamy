# Arqamy — Backup Retention and Disaster Recovery Policy

**Repository:** `Ahmednahrawy/arqamy`  
**Branch:** `main`  
**Policy status:** Approved by the owner on 2026-12-08  
**Implementation status:** Policy documented; implementation and recovery verification are not yet complete  
**Scope:** Local business-data backups, backup retention, off-device protection, and recovery of the operational Drift/SQLite database.

---

## 1. Purpose and boundary

This policy defines the intended retention and recovery standard for Arqamy. It is an operational requirement, not evidence that the application currently performs these tasks.

The production invoice store is Drift/SQLite (schema version 9). The app's existing invoice JSON backup/export is not a complete database backup: it does not establish recovery of the payment ledger, all database tables, schema state, or every related business record. A successful invoice import/restore must not be described as full disaster recovery.

No application code, database schema, backup format, or production behavior is authorized to change solely by approval of this policy. Implementation requires a separate scoped proposal and approval.

## 2. Approved retention policy

Retain the following restore points:

| Backup cadence | Retained restore points |
| --- | ---: |
| Daily | Latest 7 |
| Weekly | Latest 4 |
| Monthly | Latest 12 |

These are three retention classes. The retention implementation must define deterministic selection rules for each class (including the weekly and monthly boundary/time zone) and must not silently discard a restore point that is the only verified usable copy.

### Retention safety rules

1. A replacement backup must be created and verified before an older restore point becomes eligible for deletion.
2. A failed, incomplete, or integrity-check-failing backup must never displace a known-good restore point.
3. Retention cleanup must be recoverable and must not delete the only usable backup.
4. The policy's local retention counts do not replace the requirement for at least one independent copy outside the device.
5. Backup files contain customer and financial information. Off-device storage and local storage must be protected against unauthorized access; encryption at rest and access control are required design considerations before implementation.
6. Backup creation, verification, restore, and deletion should produce auditable outcomes without logging sensitive backup contents.

## 3. Current implementation and verified gaps

The following describes the reviewed implementation as of 2026-12-08:

### Present

- The app can export invoice data in a versioned JSON backup for sharing.
- The app can save local invoice backup snapshots under its app-private documents backup directory for selected workflows.
- Invoice restore writes the invoice batch through the operational Drift repository transactionally; provider state and stock effects are applied only after persistence succeeds.
- The backup picker enforces a 50 MB input limit and decodes UTF-8 backup content.

### Not implemented or not established

- No scheduled daily, weekly, or monthly backup job was identified.
- No retention index or automatic 7/4/12 cleanup policy was identified.
- No verified independent off-device backup process is implemented.
- The existing invoice JSON backup is not a full Drift database backup and does not establish recovery of the payment ledger or every business-data table.
- No complete full-database restore workflow has been established.
- No recurring automated integrity verification or documented restore-drill evidence was identified.
- Existing JSON backups are plaintext; application-level backup encryption was not identified.
- Cleanup behavior for picker-created Android cache copies was not established by this review and must be checked before relying on it.

These are implementation gaps, not claims that existing invoice export/restore is broken. Existing invoice backup functionality must remain available unless a separately approved change replaces it.

## 4. Recovery requirements

When corruption, accidental deletion, device loss, or an unsuccessful upgrade is suspected:

1. **Contain:** Stop normal writes to the affected data store when continued writes could worsen the incident. Do not overwrite the suspected source.
2. **Preserve:** Preserve the original database and any SQLite companion files (including write-ahead log and shared-memory files when present) before attempting repair or restore.
3. **Select:** Identify the newest suitable backup that passes integrity and compatibility checks. Do not assume the newest file is valid merely because it exists.
4. **Restore separately:** Restore into a controlled location or replacement database, not over the only preserved source copy.
5. **Validate:** Run SQLite integrity and foreign-key checks, schema/version compatibility checks, and application-level consistency checks for invoices, invoice lines, customers/parties, ledger records, allocations, and related references that are in scope.
6. **Reconcile:** Compare recovered record counts, key financial totals, and relevant business balances with available evidence. Record known gaps and unresolved discrepancies.
7. **Resume deliberately:** Resume normal writes only after validation and reconciliation have been reviewed and the recovered store is selected as authoritative.
8. **Record:** Keep an incident record containing backup identity, timestamps, integrity results, restore procedure/version, reconciliation results, and approval to resume.

A backup must be treated as untrusted input until its integrity, compatibility, and contents have been checked.

## 5. Recovery acceptance criteria

The backup and disaster-recovery implementation is not complete until all applicable criteria below are demonstrated:

- [ ] Scheduled backup generation produces the approved daily, weekly, and monthly restore points.
- [ ] Retention tests prove that the latest 7 daily, 4 weekly, and 12 monthly restore points are retained according to documented cadence boundaries.
- [ ] Failed or corrupt backups do not replace or cause deletion of the last verified good restore point.
- [ ] At least one independent off-device copy is created and can be retrieved using documented access controls.
- [ ] Backup confidentiality is protected in storage and transit; encryption and key-recovery procedures are documented and tested.
- [ ] A full-database backup includes the operational Drift database and all required related files/data, not only invoice JSON.
- [ ] A full restore can recover the database into a clean target without mutating the preserved source backup.
- [ ] Restored databases pass SQLite integrity and foreign-key checks and the required application-level consistency checks.
- [ ] Recovery tests cover a valid backup, a corrupt/truncated backup, an incompatible version, and interruption/failure during restore.
- [ ] Restore drills are repeatable and produce retained evidence of results.
- [ ] Backup cleanup, picker/cache temporary-file handling, and failed-operation cleanup are tested.
- [ ] Recovery objectives are explicitly agreed and tested: maximum acceptable data loss (RPO) and maximum acceptable recovery time (RTO). This policy does not invent numerical RPO/RTO targets.

## 6. Implementation sequence (requires separate approval)

1. Inspect and specify the complete operational data set and SQLite file lifecycle, including WAL/checkpoint behavior.
2. Propose a backup artifact format and compatibility/versioning strategy for full-database recovery.
3. Propose encryption, key management, and independent off-device storage.
4. Implement verified backup creation and scheduled cadence.
5. Implement retention metadata and safe cleanup with failure-injection tests.
6. Implement isolated full-database restore and integrity/reconciliation checks.
7. Run and document restore drills before declaring disaster recovery operational.

Do not combine this work with unrelated schema, tenant, cloud synchronization, payment-ledger, or inventory changes.

---

## 7. Owner decision record

Approved on **2026-12-08**:

- Daily retention: **7** restore points.
- Weekly retention: **4** restore points.
- Monthly retention: **12** restore points.
- Maintain at least one independent off-device copy.
- Verify backups and periodically test restoration.
- Protect backup data because it contains customer and financial information.
- Never delete an older safety copy until a replacement has been verified.

