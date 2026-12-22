# Arqamy — Project Audit and Remediation Status

|                             |                                                                                                                                         |
| --------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| **Repository**              | `Ahmednahrawy/arqamy` (public)                                                                                                          |
| **HEAD reviewed**           | `bfc75c2` — `chore(l10n): remove duplicate keys from ARB files` (2026-12-20)                                                            |
| **Original audit baseline** | `fa56a7c` (2026-11-23). The full original findings text is preserved in Git history at blob `6139c60a8acdb0c8a2ff0cb2d6d80d720d25d738`. |
| **Previous status refresh** | 2026-11-26, against `16e049e`                                                                                                           |
| **App version**             | `1.0.8+26` (`pubspec.yaml`)                                                                                                             |
| **Review type**             | Static re-audit of a clone of `main` plus the GitHub branch and pull-request lists. Nothing was built, run or tested for this review.   |
| **Documentation change**    | Replaces the 2026-11-26 snapshot with a finding-by-finding status against HEAD. Original finding IDs are kept.                          |

---

## 1. Summary

The Drift cutover (schema v9, `b5b4f51`) changed the picture since the last refresh. Operational invoices now live in Drift rows, not in one SharedPreferences blob. That resolves the two biggest persistence findings (P0-1, P1-1). The old `saved_invoices` key is ignored and was intentionally not imported.

The main remaining risks are now:

1. **Invoice data quality.** `calculateOutstandingBalance` still applies `.abs()` to the total, and negative-value validation at the form was not re-verified (P1-3). `Invoice.fromJson` still trusts its input (P1-2).
2. **Customers are still not linked at creation.** New invoices never receive a `customerId` (P1-4).
3. **Release and privacy hygiene.** `AD_ID` permission, no `allowBackup` setting, the picked-backup copy left in the cache directory, the iOS identity, unused dependencies (P2-5, P2-6, N-2, P1-5, P2-12).
4. **Signing incident.** Code hardening is merged. The key-compromise incident is not closed by anything in this review (P0-2, §4).

### Status counts (23 tracked findings: 2 P0, 7 P1, 14 P2)

| Status                        | IDs                                       |
| ----------------------------- | ----------------------------------------- |
| Resolved (5)                  | P0-1, P1-1, P1-7, P2-7, P2-13             |
| Mitigated (2)                 | P0-2 (code only; incident open), P2-3     |
| Partial (7)                   | P1-2, P1-3, P1-6, P2-4, P2-8, P2-9, P2-14 |
| Open (7)                      | P1-4, P1-5, P2-1, P2-2, P2-5, P2-6, P2-12 |
| Not re-checked this round (2) | P2-10, P2-11                              |

---

## 2. Finding status against HEAD

Legend: **Resolved** = fixed or superseded · **Mitigated** = main risk removed, residual work noted · **Partial** = some of the fix exists · **Open** = no change found.

| ID        | Original finding                                                    | Status                                 | Evidence at HEAD                                                                                                                                                                                                                                                                                                                                                          |
| --------- | ------------------------------------------------------------------- | -------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **P0-1**  | Invoice history destroyed on first save after cold start            | **Resolved (superseded)**              | The overwrite path was the single-blob write. The operational provider now reads and writes through `DriftInvoiceRepository` (`docs/finished_tasks.md` §14). The old `saved_invoices` key is no longer read or written by the operational provider.                                                                                                                       |
| **P0-2**  | Release signing key and password public                             | **Mitigated (code) / Open (incident)** | `android/app/build.gradle.kts` has no debug-signing fallback and requires complete `key.properties` plus an existing keystore. Key rotation confirmation and history cleanup were not re-checked; see §4.                                                                                                                                                                 |
| **P1-1**  | Persistence is one unversioned JSON blob, no validation or recovery | **Resolved**                           | Invoices are stored per row in Drift, so one bad record no longer blocks the whole store. `database_restore_journal_service.dart` (recent commits) adds a restore journal. Backup and restore behaviour was not re-tested.                                                                                                                                                |
| **P1-2**  | `Invoice.fromJson` trusts input                                     | **Partial / changed**                  | `lib/features/orderscreen/data/models/invoice.dart:84` still assigns `id`, `customerName`, `totalCost`, `paid`, `rest`, dates and serial straight from dynamic JSON. Its only caller found in `lib/` is the provider's legacy `invoiceStorageReader` fallback (`invoice_provider.dart:277`). The backup-restore parsing in `invoice_backup_service.dart` was not re-read. |
| **P1-3**  | Invalid amounts and quantities accepted                             | **Partial**                            | `calculateOutstandingBalance` still uses `Money.fromDouble(totalCost).abs()` (`invoice_provider.dart:101`). Form validators for negative weight, price and package values were not re-read. Discount input validation exists (`InvoiceDiscount.validateText`).                                                                                                            |
| **P1-4**  | Customer identity never assigned                                    | **Open for normal use**                | `_buildInvoice` in `lib/features/orderscreen/ui/pages/order_screen.dart:154` builds the `Invoice` without `customerId`. The model field, `withCustomerId`, `assignCustomerIds` and the Settings \"Link customers\" workflow exist.                                                                                                                                        |
| **P1-5**  | iOS target cannot ship                                              | **Open**                               | `ios/Runner/Info.plist` still has `CFBundleDisplayName` \"My Hand\" and `CFBundleName` \"my_hand\"; no `NSPhotoLibraryUsageDescription` found; the bundle ID in `project.pbxproj` is `com.example.myHand`. Orientation values were not re-checked.                                                                                                                        |
| **P1-6**  | ~4,000 LOC of ledger code dead in production                        | **Partial / changed**                  | Ledger code is used by the customer registry, Settings, and the legacy import and review services under `lib/core/services`. It is not the payment source of truth for the UI; payment-ledger product work is a separately approved stage.                                                                                                                                |
| **P1-7**  | No app-level initialization phase                                   | **Resolved**                           | `AppBootstrap` wraps `MyApp` and shows loading and retry states.                                                                                                                                                                                                                                                                                                          |
| **P2-1**  | Invoice serials can collide                                         | **Open**                               | `_generateInvoiceSerial()` (`order_screen.dart:110`) is still second-precision local time with no uniqueness check.                                                                                                                                                                                                                                                       |
| **P2-2**  | Invoice date cannot be set at creation                              | **Open (re-check)**                    | `selectedDate = DateTime.now()` at `order_screen.dart:46`; dates are stored as formatted strings. `_buildInvoice` calls `_selectDate(context)` for new invoices, but no `showDatePicker` was found under `lib/features/orderscreen`, so this needs a quick manual check.                                                                                                  |
| **P2-3**  | Debug prints and listener leak                                      | **Mitigated**                          | The `print(...)` calls found in `customer_name.dart:31` and `utils.dart:51` are guarded by `kDebugMode`. `debugPrint('Selected Product...')` remains at `product_input_form.dart:108`. The focus listener in `customer_name.dart` was not re-verified.                                                                                                                    |
| **P2-4**  | Non-functional settings entries                                     | **Partial**                            | Logout is wired (`confirmAndSignOut`), and Privacy and Help open screens. The Notifications tile still has an empty `onTap` (`settings_screen.dart` ~line 455).                                                                                                                                                                                                           |
| **P2-5**  | `AD_ID` permission without ads                                      | **Open**                               | `com.google.android.gms.permission.AD_ID` is still declared in `AndroidManifest.xml` (line 3). Match this to the Play Data safety Advertising ID answer before changing it.                                                                                                                                                                                               |
| **P2-6**  | PII unencrypted and auto-backed up                                  | **Open**                               | No `android:allowBackup`, `dataExtractionRules` or `fullBackupContent` setting in the manifest. Invoice data is now plaintext in the local SQLite database; JSON backups are plaintext.                                                                                                                                                                                   |
| **P2-7**  | Fragile release build configuration                                 | **Resolved** (cosmetic leftover)       | The template `TODO: Specify your own unique Application ID` comment is still at `build.gradle.kts:47`.                                                                                                                                                                                                                                                                    |
| **P2-8**  | CI does not test or build                                           | **Partial**                            | `ci.yml` now runs analyze and test, a report-only format job, and an Android debug build (Flutter 3.50.1). Still missing: a Web build. `dart.yml` (manual iOS build) was not re-checked for the `actions/checkout` version or the `v1.0` tag overwrite.                                                                                                                   |
| **P2-9**  | Tests miss the startup path                                         | **Partial**                            | Test count was not recomputed in this review. The last CI-verified count in the docs is 665 tests at `b5b4f51`. Coverage was not recomputed.                                                                                                                                                                                                                              |
| **P2-10** | Duplicated canonical values and helpers                             | **Not re-checked**                     | Status at the 2026-11-26 refresh was Mitigated.                                                                                                                                                                                                                                                                                                                           |
| **P2-11** | WhatsApp sharing supports one package                               | **Not re-checked**                     | Status at the 2026-11-26 refresh was Partial (`com.whatsapp` then `com.whatsapp.w4b`; no generic share-sheet fallback).                                                                                                                                                                                                                                                   |
| **P2-12** | Dependency set nonstandard and partly unused                        | **Open**                               | No imports in `lib/` or `test/` for `http`, `permission_handler`, `google_fonts`, `cupertino_icons`, `shared_preferences_android`. `cupertino_ui: any` is unpinned. `description` is still \"A new Flutter project.\" Check Android-side use before removing any plugin.                                                                                                  |
| **P2-13** | Firebase initialized but unused                                     | **Resolved**                           | Firebase Authentication and Google sign-in now use it (`Firebase.initializeApp` in `lib/main.dart:30`). `lib/firebase_options.dart` stays tracked; client configuration is public by design.                                                                                                                                                                              |
| **P2-14** | Repository and documentation hygiene                                | **Partial**                            | README and `finished_tasks.md` header were updated on 2026-12-20. Still open: no `LICENSE` or `CHANGELOG.md`; 17 non-`main` branches exist; PRs #1 and #2 are open and last updated 2026-11-25; the `v1.0` tag was not re-checked.                                                                                                                                        |

---

## 3. Findings added since the baseline

### N-1 — Planning documents lag `main` — **Partly resolved**

`docs/DEVELOPMENT_PLAN.md` is current to `b5b4f51`. The `docs/finished_tasks.md` header now states schema v9 and the completed cutover. Work after `b5b4f51` (the database restore journal) is not yet recorded in `finished_tasks.md`.

### N-2 — Android backup picker copies customer data into the cache directory — **Resolved**

`MainActivity.kt` copies the chosen backup to `cacheDir/picked-<name>`. `BackupFilePicker.pickBytes()` now deletes that copy right after reading it (Android only), and the native picker removes stale `picked-*` files before each new copy and deletes a partial copy on failure. Not covered by an automated test; verify on a device.

### N-3 — Discount fields in the legacy mapping matrix — **Open (low priority)**

`docs/LEGACY_INVOICE_FIELD_MAPPING_MATRIX.md` has no mention of `discount` or `subtotalCost`. The legacy import is inactive after the cutover, so this only matters if that import is ever resumed.

### N-4 — Ledger concurrency tests emit Drift \"multiple databases\" warnings — **Not re-checked**

No `dontWarnAboutMultipleDatabases` suppression was found. The warnings themselves were not reproduced. Investigate; do not suppress.

---

## 4. Security status

The signing-key incident status was **not** re-reviewed here; `docs/SECURITY_REMEDIATION_STATUS.md` was last reviewed 2026-11-25. Code-side hardening is in `build.gradle.kts`. Still pending per that document, in order:

1. Google Play confirmation that the replacement upload key is active.
2. A release build verified against the replacement key.
3. A reviewed history-cleanup plan, executed only with explicit approval, preserving open-PR work.

Do not rewrite history while the reset is pending.

---

## 5. Data-store status

- **Operational invoice store:** Drift (SQLite), schema v9, EGP seeded at two-decimal scale.
- **SharedPreferences:** unrelated settings and product defaults only. The `saved_invoices` key is ignored.
- **Legacy import and evidence tools:** isolated, inactive, not connected to the operational store.
- **Restore safety:** `database_restore_journal_service.dart` and its tests were added after the cutover; not reviewed in depth here.

---

## 6. Not re-verified in this review

- Line coverage, test count, and the `flutter analyze` result at HEAD.
- The GitHub Actions result for `bfc75c2`.
- Dependency freshness (`flutter pub outdated`).
- Behaviour on devices (WhatsApp sharing, file picker across Android versions).
- Design documents under `docs/` other than `DEVELOPMENT_PLAN.md` and `finished_tasks.md`.
- P2-10, P2-11 and N-4 (see §2 and §3).

---

## 7. Suggested order of work

This list only orders the open findings above. It authorizes nothing; schema, migration and data changes still need separate approval per `docs/DEVELOPMENT_PLAN.md`.

1. **Close the signing incident** (§4) as Google's confirmation arrives.
2. **Privacy and release hygiene:** backup cache cleanup (N-2), `allowBackup` and `AD_ID` decisions aligned with the Play Data safety form (P2-5, P2-6), iOS identity if iOS is a goal (P1-5).
3. **Invoice amounts:** remove the `.abs()` and validate negative values at the form (P1-3); harden `Invoice.fromJson` and the backup-restore parser (P1-2).
4. **Assign `customerId` at invoice creation** (P1-4), once the customer-identity policy is final.
5. **Small fixes:** invoice serial uniqueness and date picker (P2-1, P2-2), the empty Notifications tile (P2-4), the stray `debugPrint` (P2-3).
6. **Housekeeping:** unused dependencies and `pubspec` description (P2-12), LICENSE and CHANGELOG, stale branches and PRs #1 and #2 (P2-14), `finished_tasks.md` for the restore journal (N-1).

---

## 8. Method

Reviewed from a clone of `main` at `bfc75c2` using text searches and targeted reads of `build.gradle.kts`, `AndroidManifest.xml`, `MainActivity.kt`, `ios/Runner/Info.plist`, `pubspec.yaml`, `.github/workflows/*`, `invoice.dart`, `invoice_provider.dart`, `order_screen.dart`, `settings_screen.dart`, `customer_name.dart`, `utils.dart`, `LEGACY_INVOICE_FIELD_MAPPING_MATRIX.md`, `DEVELOPMENT_PLAN.md` and `finished_tasks.md`, plus the GitHub branch and open-PR lists. No source files were modified and nothing was built or run.
