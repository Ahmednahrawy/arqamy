# Arqamy (أرقامي)

Arqamy is a Flutter app for small-business invoicing, available in Arabic and English with full right-to-left support. It is growing from an invoicing tool into a broader business-management app for small and medium-sized businesses. The Android package is `com.nahro.arqamy`.

## Status

Arqamy is under active development and is published on Google Play.

- **Invoices, customers, products, expenses and settings are stored on the device.** Nothing is uploaded to a server.
- **Invoices are stored in a local Drift (SQLite) database.** The move from SharedPreferences is complete. The old `saved_invoices` preference is no longer read and was intentionally not imported. SharedPreferences remains in use for unrelated settings. See the [development plan](docs/DEVELOPMENT_PLAN.md).
- **Accounts are optional.** Signing in does not yet scope any business data, and there is no cloud database or server-side authorization.

## Features

- **Invoices:** sale, purchase and storage invoices with discounts (percentage or fixed), PDF generation, WhatsApp sharing, and Excel export. PDF and Excel columns can be shown or hidden.
- **Customers and suppliers:** a customer registry with customer identity linking.
- **Inventory:** per-product stock with minimum levels, updated from saved purchase and sale invoices.
- **Expenses:** vendor, payment method and VAT tracking.
- **Reports:** summaries built from saved invoices.
- **Backup and restore:** versioned JSON backups that can be shared and restored, with a preview before merging.
- **Accounts:** email and password sign-in with email verification, Google sign-in, password reset, and a guest mode that skips sign-in.
- **Payment ledger foundation:** a Drift-based ledger domain for payments and allocations, still being built.
- **Localization:** Arabic and English, switchable in the app.

## Tech stack

| Area             | Choice                                                           |
| ---------------- | ---------------------------------------------------------------- |
| Framework        | Flutter 3.50.1 (the version CI uses)                             |
| State management | Provider                                                         |
| Local database   | Drift on SQLite (schema version 9)                               |
| Light storage    | SharedPreferences                                                |
| Authentication   | Firebase Authentication, Google Sign-In                          |
| Localization     | Flutter Intl (`.arb` files in `lib/l10n`)                        |
| Android build    | Gradle 9.5.0, Android Gradle Plugin 9.3.3, Kotlin 2.4.20, JDK 17 |

## Getting started

### Prerequisites

- Flutter 3.50.1 on the stable channel.
- JDK 17 and the Android SDK for Android builds.
- Access to the Firebase project, if you need sign-in to work (see below).

### Run

```
flutter pub get
flutter run
```

### Check your changes

```
flutter analyze
flutter test
```

CI runs the same two commands, plus an Android debug build and a report-only formatting check.

## Firebase and sign-in

The Firebase client configuration is committed to the repository (`lib/firebase_options.dart`, `firebase.json`, `android/app/google-services.json`). Client keys are public by design, but access to the Firebase project is not.

To use your own Firebase project:

1. Enable the **Email/Password** and **Google** sign-in methods under Authentication.
2. Run `flutterfire configure` for the project, with the Android package `com.nahro.arqamy`.
3. Register the SHA-1 and SHA-256 fingerprints of every key you build with (debug key, upload key, and the Play app-signing key) in the Firebase project settings. Without them Google sign-in fails.
4. Put the project's **Web client ID** in `lib/config/google_sign_in_config.dart`.

## Localization

Strings live in `lib/l10n/intl_en.arb` and `lib/l10n/intl_ar.arb`. Add every new key to both files. The Flutter Intl plugin for VS Code or Android Studio regenerates `lib/generated` when you save an `.arb` file; commit the generated files with your change.

## Release signing

Release builds are never signed with the debug key. To build a release:

1. Copy `android/key.properties.example` to `android/key.properties`.
2. Fill in your upload keystore details.

`android/key.properties` and keystore files must **never** be committed. A release build fails with a clear message if signing is not configured. See [`docs/SECURITY_REMEDIATION_STATUS.md`](docs/SECURITY_REMEDIATION_STATUS.md) for the current state of key management.

## Project structure

```text
lib/
  app/          Application shell, startup gate, bottom navigation
  config/       Routing, theme and app configuration
  core/         Shared database, services, providers and widgets
  features/
    auth/             Sign-in, sign-up, verification, providers
    customerscreen/   Customers
    drawer/           Side navigation
    expensesscreen/   Expenses
    inventoryscreen/  Inventory and stock
    orderscreen/      Invoices
    payment_ledger/   Payment ledger and legacy invoice migration
    reportsscreen/    Reports
    settingscreen/    Settings, backup and privacy
  generated/    Generated localization code (do not edit by hand)
  l10n/         Arabic and English strings
test/           Unit and widget tests
tool/           Read-only command-line audit tools
docs/           Plans, designs and status documents
```

## Data safety

Backup files contain customer names and invoice amounts. **Never commit backup JSON files or any real customer data.** This repository is public.

## Documentation

- [Development plan](docs/DEVELOPMENT_PLAN.md): the roadmap and the current migration state.
- [Finished tasks](docs/finished_tasks.md): what has been completed and verified.
- [Audit](docs/AUDIT.md): findings and their status.
- [Security remediation status](docs/SECURITY_REMEDIATION_STATUS.md): the signing-key incident.
- [Drift migration design](docs/DRIFT_MIGRATION_DESIGN.md): the legacy data migration design.

## Contributing

- Make one focused change at a time, on its own branch.
- Run `flutter analyze` and `flutter test` before opening a pull request.
- Changes to the database schema, data migration or backup format need explicit approval first. See the delivery rules in the development plan.

## License

No license has been chosen yet.
