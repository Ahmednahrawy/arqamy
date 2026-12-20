// GENERATED CODE - DO NOT MODIFY BY HAND
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'intl/messages_all.dart';

// **************************************************************************
// Generator: Flutter Intl IDE plugin
// Made by Localizely
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, lines_longer_than_80_chars
// ignore_for_file: join_return_with_assignment, prefer_final_in_for_each
// ignore_for_file: avoid_redundant_argument_values, avoid_escaping_inner_quotes

class S {
  S();

  static S? _current;

  static S get current {
    assert(
      _current != null,
      'No instance of S was loaded. Try to initialize the S delegate before accessing S.current.',
    );
    return _current!;
  }

  static const AppLocalizationDelegate delegate = AppLocalizationDelegate();

  static Future<S> load(Locale locale) {
    final name = (locale.countryCode?.isEmpty ?? false)
        ? locale.languageCode
        : locale.toString();
    final localeName = Intl.canonicalizedLocale(name);
    return initializeMessages(localeName).then((_) {
      Intl.defaultLocale = localeName;
      final instance = S();
      S._current = instance;

      return instance;
    });
  }

  static S of(BuildContext context) {
    final instance = S.maybeOf(context);
    assert(
      instance != null,
      'No instance of S present in the widget tree. Did you add S.delegate in localizationsDelegates?',
    );
    return instance!;
  }

  static S? maybeOf(BuildContext context) {
    return Localizations.of<S>(context, S);
  }

  /// `Log out`
  String get logout {
    return Intl.message('Log out', name: 'logout', desc: '', args: []);
  }

  /// `Log in`
  String get login {
    return Intl.message('Log in', name: 'login', desc: '', args: []);
  }

  /// `Home`
  String get home {
    return Intl.message('Home', name: 'home', desc: '', args: []);
  }

  /// `Customers & suppliers`
  String get suppliers {
    return Intl.message(
      'Customers & suppliers',
      name: 'suppliers',
      desc: '',
      args: [],
    );
  }

  /// `Customers`
  String get customers {
    return Intl.message('Customers', name: 'customers', desc: '', args: []);
  }

  /// `Inventory`
  String get inventory {
    return Intl.message('Inventory', name: 'inventory', desc: '', args: []);
  }

  /// `Inventory items`
  String get inventory_items {
    return Intl.message(
      'Inventory items',
      name: 'inventory_items',
      desc: '',
      args: [],
    );
  }

  /// `Items`
  String get inventory_total_items {
    return Intl.message(
      'Items',
      name: 'inventory_total_items',
      desc: '',
      args: [],
    );
  }

  /// `Low stock`
  String get inventory_low_stock {
    return Intl.message(
      'Low stock',
      name: 'inventory_low_stock',
      desc: '',
      args: [],
    );
  }

  /// `No inventory items yet`
  String get inventory_empty {
    return Intl.message(
      'No inventory items yet',
      name: 'inventory_empty',
      desc: '',
      args: [],
    );
  }

  /// `Quantity`
  String get quantity {
    return Intl.message('Quantity', name: 'quantity', desc: '', args: []);
  }

  /// `Settings`
  String get settings {
    return Intl.message('Settings', name: 'settings', desc: '', args: []);
  }

  /// `Database diagnostics (debug)`
  String get database_diagnostics_title {
    return Intl.message(
      'Database diagnostics (debug)',
      name: 'database_diagnostics_title',
      desc: '',
      args: [],
    );
  }

  /// `Database session state`
  String get database_diagnostics_state {
    return Intl.message(
      'Database session state',
      name: 'database_diagnostics_state',
      desc: '',
      args: [],
    );
  }

  /// `Active database file path`
  String get database_diagnostics_path {
    return Intl.message(
      'Active database file path',
      name: 'database_diagnostics_path',
      desc: '',
      args: [],
    );
  }

  /// `Session generation`
  String get database_diagnostics_generation {
    return Intl.message(
      'Session generation',
      name: 'database_diagnostics_generation',
      desc: '',
      args: [],
    );
  }

  /// `Active database operations`
  String get database_diagnostics_active_operations {
    return Intl.message(
      'Active database operations',
      name: 'database_diagnostics_active_operations',
      desc: '',
      args: [],
    );
  }

  /// `Accepting new operations`
  String get database_diagnostics_accepting_operations {
    return Intl.message(
      'Accepting new operations',
      name: 'database_diagnostics_accepting_operations',
      desc: '',
      args: [],
    );
  }

  /// `Ready`
  String get database_diagnostics_state_ready {
    return Intl.message(
      'Ready',
      name: 'database_diagnostics_state_ready',
      desc: '',
      args: [],
    );
  }

  /// `Recovering`
  String get database_diagnostics_state_recovering {
    return Intl.message(
      'Recovering',
      name: 'database_diagnostics_state_recovering',
      desc: '',
      args: [],
    );
  }

  /// `Failed`
  String get database_diagnostics_state_failed {
    return Intl.message(
      'Failed',
      name: 'database_diagnostics_state_failed',
      desc: '',
      args: [],
    );
  }

  /// `Closed`
  String get database_diagnostics_state_closed {
    return Intl.message(
      'Closed',
      name: 'database_diagnostics_state_closed',
      desc: '',
      args: [],
    );
  }

  /// `Database backup catalog`
  String get database_diagnostics_backup_catalog {
    return Intl.message(
      'Database backup catalog',
      name: 'database_diagnostics_backup_catalog',
      desc: '',
      args: [],
    );
  }

  /// `Create database backup`
  String get database_diagnostics_create_backup {
    return Intl.message(
      'Create database backup',
      name: 'database_diagnostics_create_backup',
      desc: '',
      args: [],
    );
  }

  /// `Creating database backup...`
  String get database_diagnostics_creating_backup {
    return Intl.message(
      'Creating database backup...',
      name: 'database_diagnostics_creating_backup',
      desc: '',
      args: [],
    );
  }

  /// `Database backup created`
  String get database_diagnostics_backup_created {
    return Intl.message(
      'Database backup created',
      name: 'database_diagnostics_backup_created',
      desc: '',
      args: [],
    );
  }

  /// `No database backups found`
  String get database_diagnostics_empty_catalog {
    return Intl.message(
      'No database backups found',
      name: 'database_diagnostics_empty_catalog',
      desc: '',
      args: [],
    );
  }

  /// `Filename`
  String get database_diagnostics_filename {
    return Intl.message(
      'Filename',
      name: 'database_diagnostics_filename',
      desc: '',
      args: [],
    );
  }

  /// `Backup path`
  String get database_diagnostics_backup_path {
    return Intl.message(
      'Backup path',
      name: 'database_diagnostics_backup_path',
      desc: '',
      args: [],
    );
  }

  /// `Manifest path`
  String get database_diagnostics_manifest_path {
    return Intl.message(
      'Manifest path',
      name: 'database_diagnostics_manifest_path',
      desc: '',
      args: [],
    );
  }

  /// `File size`
  String get database_diagnostics_file_size {
    return Intl.message(
      'File size',
      name: 'database_diagnostics_file_size',
      desc: '',
      args: [],
    );
  }

  /// `Creation duration`
  String get database_diagnostics_creation_duration {
    return Intl.message(
      'Creation duration',
      name: 'database_diagnostics_creation_duration',
      desc: '',
      args: [],
    );
  }

  /// `Created`
  String get database_diagnostics_created_at {
    return Intl.message(
      'Created',
      name: 'database_diagnostics_created_at',
      desc: '',
      args: [],
    );
  }

  /// `Database schema version`
  String get database_diagnostics_schema_version {
    return Intl.message(
      'Database schema version',
      name: 'database_diagnostics_schema_version',
      desc: '',
      args: [],
    );
  }

  /// `Checksum`
  String get database_diagnostics_checksum_status {
    return Intl.message(
      'Checksum',
      name: 'database_diagnostics_checksum_status',
      desc: '',
      args: [],
    );
  }

  /// `Restore eligibility`
  String get database_diagnostics_restore_status {
    return Intl.message(
      'Restore eligibility',
      name: 'database_diagnostics_restore_status',
      desc: '',
      args: [],
    );
  }

  /// `Verified`
  String get database_diagnostics_verified {
    return Intl.message(
      'Verified',
      name: 'database_diagnostics_verified',
      desc: '',
      args: [],
    );
  }

  /// `Not verified`
  String get database_diagnostics_not_verified {
    return Intl.message(
      'Not verified',
      name: 'database_diagnostics_not_verified',
      desc: '',
      args: [],
    );
  }

  /// `Restore eligible`
  String get database_diagnostics_restore_eligible {
    return Intl.message(
      'Restore eligible',
      name: 'database_diagnostics_restore_eligible',
      desc: '',
      args: [],
    );
  }

  /// `Not restore eligible`
  String get database_diagnostics_not_restore_eligible {
    return Intl.message(
      'Not restore eligible',
      name: 'database_diagnostics_not_restore_eligible',
      desc: '',
      args: [],
    );
  }

  /// `The corresponding SQLite backup file is missing.`
  String get database_diagnostics_missing_backup_file {
    return Intl.message(
      'The corresponding SQLite backup file is missing.',
      name: 'database_diagnostics_missing_backup_file',
      desc: '',
      args: [],
    );
  }

  /// `Restore`
  String get database_diagnostics_restore_action {
    return Intl.message(
      'Restore',
      name: 'database_diagnostics_restore_action',
      desc: '',
      args: [],
    );
  }

  /// `Restore database backup?`
  String get database_diagnostics_restore_dialog_title {
    return Intl.message(
      'Restore database backup?',
      name: 'database_diagnostics_restore_dialog_title',
      desc: '',
      args: [],
    );
  }

  /// `Restore {filename}? The active database will be replaced.`
  String database_diagnostics_restore_dialog_message(Object filename) {
    return Intl.message(
      'Restore $filename? The active database will be replaced.',
      name: 'database_diagnostics_restore_dialog_message',
      desc: '',
      args: [filename],
    );
  }

  /// `A safety backup is created before the active database is replaced.`
  String get database_diagnostics_restore_safety_backup_note {
    return Intl.message(
      'A safety backup is created before the active database is replaced.',
      name: 'database_diagnostics_restore_safety_backup_note',
      desc: '',
      args: [],
    );
  }

  /// `Restoring {filename}...`
  String database_diagnostics_restoring(Object filename) {
    return Intl.message(
      'Restoring $filename...',
      name: 'database_diagnostics_restoring',
      desc: '',
      args: [filename],
    );
  }

  /// `Backup {filename} was restored successfully.`
  String database_diagnostics_restore_succeeded(Object filename) {
    return Intl.message(
      'Backup $filename was restored successfully.',
      name: 'database_diagnostics_restore_succeeded',
      desc: '',
      args: [filename],
    );
  }

  /// `Could not restore {filename}. The original database was recovered. Failure: {reason}`
  String database_diagnostics_restore_rolled_back(
    Object filename,
    Object reason,
  ) {
    return Intl.message(
      'Could not restore $filename. The original database was recovered. Failure: $reason',
      name: 'database_diagnostics_restore_rolled_back',
      desc: '',
      args: [filename, reason],
    );
  }

  /// `Could not restore {filename}, and original recovery failed. The verified safety backup was recovered. Restore failure: {failureReason}. Original recovery failure: {rollbackFailureReason}`
  String database_diagnostics_restore_recovered_from_safety_backup(
    Object filename,
    Object failureReason,
    Object rollbackFailureReason,
  ) {
    return Intl.message(
      'Could not restore $filename, and original recovery failed. The verified safety backup was recovered. Restore failure: $failureReason. Original recovery failure: $rollbackFailureReason',
      name: 'database_diagnostics_restore_recovered_from_safety_backup',
      desc: '',
      args: [filename, failureReason, rollbackFailureReason],
    );
  }

  /// `Restore recovery for {filename} failed. Normal database access remains blocked. Candidate failure: {failureReason}. Original recovery failure: {rollbackFailureReason}. Safety backup failure: {safetyBackupFailureReason}`
  String database_diagnostics_restore_recovery_failed(
    Object filename,
    Object failureReason,
    Object rollbackFailureReason,
    Object safetyBackupFailureReason,
  ) {
    return Intl.message(
      'Restore recovery for $filename failed. Normal database access remains blocked. Candidate failure: $failureReason. Original recovery failure: $rollbackFailureReason. Safety backup failure: $safetyBackupFailureReason',
      name: 'database_diagnostics_restore_recovery_failed',
      desc: '',
      args: [
        filename,
        failureReason,
        rollbackFailureReason,
        safetyBackupFailureReason,
      ],
    );
  }

  /// `Could not prepare restore of {filename}: {error}. Current database state: {state}.`
  String database_diagnostics_restore_preparation_failed(
    Object filename,
    Object error,
    Object state,
  ) {
    return Intl.message(
      'Could not prepare restore of $filename: $error. Current database state: $state.',
      name: 'database_diagnostics_restore_preparation_failed',
      desc: '',
      args: [filename, error, state],
    );
  }

  /// `Restore recovery for {filename} failed unexpectedly: {error}. Current database state: {state}.`
  String database_diagnostics_restore_recovery_exception(
    Object filename,
    Object error,
    Object state,
  ) {
    return Intl.message(
      'Restore recovery for $filename failed unexpectedly: $error. Current database state: $state.',
      name: 'database_diagnostics_restore_recovery_exception',
      desc: '',
      args: [filename, error, state],
    );
  }

  /// `Failure reason`
  String get database_diagnostics_failure_reason {
    return Intl.message(
      'Failure reason',
      name: 'database_diagnostics_failure_reason',
      desc: '',
      args: [],
    );
  }

  /// `Unknown`
  String get database_diagnostics_unknown {
    return Intl.message(
      'Unknown',
      name: 'database_diagnostics_unknown',
      desc: '',
      args: [],
    );
  }

  /// `bytes`
  String get database_diagnostics_bytes {
    return Intl.message(
      'bytes',
      name: 'database_diagnostics_bytes',
      desc: '',
      args: [],
    );
  }

  /// `KB`
  String get database_diagnostics_kilobytes {
    return Intl.message(
      'KB',
      name: 'database_diagnostics_kilobytes',
      desc: '',
      args: [],
    );
  }

  /// `MB`
  String get database_diagnostics_megabytes {
    return Intl.message(
      'MB',
      name: 'database_diagnostics_megabytes',
      desc: '',
      args: [],
    );
  }

  /// `Language`
  String get language {
    return Intl.message('Language', name: 'language', desc: '', args: []);
  }

  /// `Skip`
  String get skip {
    return Intl.message('Skip', name: 'skip', desc: '', args: []);
  }

  /// `Dark Mode`
  String get dark_mode {
    return Intl.message('Dark Mode', name: 'dark_mode', desc: '', args: []);
  }

  /// `Light Mode`
  String get light_mode {
    return Intl.message('Light Mode', name: 'light_mode', desc: '', args: []);
  }

  /// `Select Language`
  String get select_language {
    return Intl.message(
      'Select Language',
      name: 'select_language',
      desc: '',
      args: [],
    );
  }

  /// `Arabic`
  String get arabic {
    return Intl.message('Arabic', name: 'arabic', desc: '', args: []);
  }

  /// `English`
  String get english {
    return Intl.message('English', name: 'english', desc: '', args: []);
  }

  /// `Cancel`
  String get cancel {
    return Intl.message('Cancel', name: 'cancel', desc: '', args: []);
  }

  /// `Confirm`
  String get confirm {
    return Intl.message('Confirm', name: 'confirm', desc: '', args: []);
  }

  /// `Are you sure you want to log out?`
  String get are_you_sure_logout {
    return Intl.message(
      'Are you sure you want to log out?',
      name: 'are_you_sure_logout',
      desc: '',
      args: [],
    );
  }

  /// `Yes`
  String get yes {
    return Intl.message('Yes', name: 'yes', desc: '', args: []);
  }

  /// `No`
  String get no {
    return Intl.message('No', name: 'no', desc: '', args: []);
  }

  /// `Profile`
  String get profile {
    return Intl.message('Profile', name: 'profile', desc: '', args: []);
  }

  /// `Demo profile — these rows are placeholders for future settings.`
  String get demo_profile_note {
    return Intl.message(
      'Demo profile — these rows are placeholders for future settings.',
      name: 'demo_profile_note',
      desc: '',
      args: [],
    );
  }

  /// `Change Password`
  String get change_password {
    return Intl.message(
      'Change Password',
      name: 'change_password',
      desc: '',
      args: [],
    );
  }

  /// `Notifications`
  String get notifications {
    return Intl.message(
      'Notifications',
      name: 'notifications',
      desc: '',
      args: [],
    );
  }

  /// `Help`
  String get help {
    return Intl.message('Help', name: 'help', desc: '', args: []);
  }

  /// `About`
  String get about {
    return Intl.message('About', name: 'about', desc: '', args: []);
  }

  /// `Terms of Service`
  String get terms_of_service {
    return Intl.message(
      'Terms of Service',
      name: 'terms_of_service',
      desc: '',
      args: [],
    );
  }

  /// `Privacy Policy`
  String get privacy_policy {
    return Intl.message(
      'Privacy Policy',
      name: 'privacy_policy',
      desc: '',
      args: [],
    );
  }

  /// `Contact Us`
  String get contact_us {
    return Intl.message('Contact Us', name: 'contact_us', desc: '', args: []);
  }

  /// `Search`
  String get search {
    return Intl.message('Search', name: 'search', desc: '', args: []);
  }

  /// `No results found`
  String get no_results_found {
    return Intl.message(
      'No results found',
      name: 'no_results_found',
      desc: '',
      args: [],
    );
  }

  /// `Loading...`
  String get loading {
    return Intl.message('Loading...', name: 'loading', desc: '', args: []);
  }

  /// `Share App`
  String get share_app {
    return Intl.message('Share App', name: 'share_app', desc: '', args: []);
  }

  /// `Update App`
  String get update_app {
    return Intl.message('Update App', name: 'update_app', desc: '', args: []);
  }

  /// `Total Cost`
  String get total_cost {
    return Intl.message('Total Cost', name: 'total_cost', desc: '', args: []);
  }

  /// `Page Not Found`
  String get page_not_found {
    return Intl.message(
      'Page Not Found',
      name: 'page_not_found',
      desc: '',
      args: [],
    );
  }

  /// `Please choose a customer before proceeding.`
  String get please_choose_customer {
    return Intl.message(
      'Please choose a customer before proceeding.',
      name: 'please_choose_customer',
      desc: '',
      args: [],
    );
  }

  /// `Invoice sent successfully`
  String get invoice_sent_successfully {
    return Intl.message(
      'Invoice sent successfully',
      name: 'invoice_sent_successfully',
      desc: '',
      args: [],
    );
  }

  /// `Export Excel`
  String get exportToExcel {
    return Intl.message(
      'Export Excel',
      name: 'exportToExcel',
      desc: '',
      args: [],
    );
  }

  /// `Invoice exported to Excel`
  String get invoice_exported_to_excel {
    return Intl.message(
      'Invoice exported to Excel',
      name: 'invoice_exported_to_excel',
      desc: '',
      args: [],
    );
  }

  /// `Could not export the invoice to Excel`
  String get invoice_excel_export_failed {
    return Intl.message(
      'Could not export the invoice to Excel',
      name: 'invoice_excel_export_failed',
      desc: '',
      args: [],
    );
  }

  /// `Privacy`
  String get privacy {
    return Intl.message('Privacy', name: 'privacy', desc: '', args: []);
  }

  /// `Arqamy keeps your invoices and customer details on this device. We do not collect or share them.`
  String get privacy_intro {
    return Intl.message(
      'Arqamy keeps your invoices and customer details on this device. We do not collect or share them.',
      name: 'privacy_intro',
      desc: '',
      args: [],
    );
  }

  /// `Data stored on your device`
  String get privacy_data_title {
    return Intl.message(
      'Data stored on your device',
      name: 'privacy_data_title',
      desc: '',
      args: [],
    );
  }

  /// `Invoice details, customer names, products, and settings are saved locally on your device.`
  String get privacy_data_body {
    return Intl.message(
      'Invoice details, customer names, products, and settings are saved locally on your device.',
      name: 'privacy_data_body',
      desc: '',
      args: [],
    );
  }

  /// `How we use your data`
  String get privacy_usage_title {
    return Intl.message(
      'How we use your data',
      name: 'privacy_usage_title',
      desc: '',
      args: [],
    );
  }

  /// `Your data is only used to display, organize, and back up your invoices inside the app.`
  String get privacy_usage_body {
    return Intl.message(
      'Your data is only used to display, organize, and back up your invoices inside the app.',
      name: 'privacy_usage_body',
      desc: '',
      args: [],
    );
  }

  /// `Your choices`
  String get privacy_choices_title {
    return Intl.message(
      'Your choices',
      name: 'privacy_choices_title',
      desc: '',
      args: [],
    );
  }

  /// `You can back up or restore your invoices from Settings at any time, and clear app data through your device settings.`
  String get privacy_choices_body {
    return Intl.message(
      'You can back up or restore your invoices from Settings at any time, and clear app data through your device settings.',
      name: 'privacy_choices_body',
      desc: '',
      args: [],
    );
  }

  /// `Optional account`
  String get privacy_account_title {
    return Intl.message(
      'Optional account',
      name: 'privacy_account_title',
      desc: '',
      args: [],
    );
  }

  /// `You can use Arqamy without an account. If you create one, your email address and sign-in details are stored by Google's Firebase Authentication so you can sign in and reset your password. Your invoices and customer details are not uploaded.`
  String get privacy_account_body {
    return Intl.message(
      'You can use Arqamy without an account. If you create one, your email address and sign-in details are stored by Google\'s Firebase Authentication so you can sign in and reset your password. Your invoices and customer details are not uploaded.',
      name: 'privacy_account_body',
      desc: '',
      args: [],
    );
  }

  /// `Find answers to common questions about using Arqamy.`
  String get help_intro {
    return Intl.message(
      'Find answers to common questions about using Arqamy.',
      name: 'help_intro',
      desc: '',
      args: [],
    );
  }

  /// `Creating an invoice`
  String get help_create_invoice_title {
    return Intl.message(
      'Creating an invoice',
      name: 'help_create_invoice_title',
      desc: '',
      args: [],
    );
  }

  /// `Open the home screen, choose a customer, add products, then save the invoice.`
  String get help_create_invoice_body {
    return Intl.message(
      'Open the home screen, choose a customer, add products, then save the invoice.',
      name: 'help_create_invoice_body',
      desc: '',
      args: [],
    );
  }

  /// `Backing up invoices`
  String get help_backup_title {
    return Intl.message(
      'Backing up invoices',
      name: 'help_backup_title',
      desc: '',
      args: [],
    );
  }

  /// `In Settings, open Invoice actions and choose Backup invoices to save a copy.`
  String get help_backup_body {
    return Intl.message(
      'In Settings, open Invoice actions and choose Backup invoices to save a copy.',
      name: 'help_backup_body',
      desc: '',
      args: [],
    );
  }

  /// `Restoring invoices`
  String get help_restore_title {
    return Intl.message(
      'Restoring invoices',
      name: 'help_restore_title',
      desc: '',
      args: [],
    );
  }

  /// `In Settings, open Invoice actions and choose Restore from backup.`
  String get help_restore_body {
    return Intl.message(
      'In Settings, open Invoice actions and choose Restore from backup.',
      name: 'help_restore_body',
      desc: '',
      args: [],
    );
  }

  /// `Changing the language`
  String get help_language_title {
    return Intl.message(
      'Changing the language',
      name: 'help_language_title',
      desc: '',
      args: [],
    );
  }

  /// `Open the side menu and use the Language row to switch between Arabic and English.`
  String get help_language_body {
    return Intl.message(
      'Open the side menu and use the Language row to switch between Arabic and English.',
      name: 'help_language_body',
      desc: '',
      args: [],
    );
  }

  /// `Need more help?`
  String get help_contact_title {
    return Intl.message(
      'Need more help?',
      name: 'help_contact_title',
      desc: '',
      args: [],
    );
  }

  /// `Contact the app support team for further assistance.`
  String get help_contact_body {
    return Intl.message(
      'Contact the app support team for further assistance.',
      name: 'help_contact_body',
      desc: '',
      args: [],
    );
  }

  /// `Invoice Management`
  String get invoice_management {
    return Intl.message(
      'Invoice Management',
      name: 'invoice_management',
      desc: '',
      args: [],
    );
  }

  /// `Invoice Templates`
  String get invoice_template {
    return Intl.message(
      'Invoice Templates',
      name: 'invoice_template',
      desc: '',
      args: [],
    );
  }

  /// `Manage and customize invoice formats`
  String get invoice_templated_desc {
    return Intl.message(
      'Manage and customize invoice formats',
      name: 'invoice_templated_desc',
      desc: '',
      args: [],
    );
  }

  /// `Edit invoice`
  String get editInvoice {
    return Intl.message(
      'Edit invoice',
      name: 'editInvoice',
      desc: '',
      args: [],
    );
  }

  /// `Customer name`
  String get customerName {
    return Intl.message(
      'Customer name',
      name: 'customerName',
      desc: '',
      args: [],
    );
  }

  /// `Invoice date and time`
  String get invoiceDateTime {
    return Intl.message(
      'Invoice date and time',
      name: 'invoiceDateTime',
      desc: '',
      args: [],
    );
  }

  /// `Date`
  String get date {
    return Intl.message('Date', name: 'date', desc: '', args: []);
  }

  /// `Time`
  String get time {
    return Intl.message('Time', name: 'time', desc: '', args: []);
  }

  /// `Invoice type`
  String get invoiceType {
    return Intl.message(
      'Invoice type',
      name: 'invoiceType',
      desc: '',
      args: [],
    );
  }

  /// `Unspecified`
  String get unspecified {
    return Intl.message('Unspecified', name: 'unspecified', desc: '', args: []);
  }

  /// `Products`
  String get products {
    return Intl.message('Products', name: 'products', desc: '', args: []);
  }

  /// `Add product`
  String get addProduct {
    return Intl.message('Add product', name: 'addProduct', desc: '', args: []);
  }

  /// `Product`
  String get product {
    return Intl.message('Product', name: 'product', desc: '', args: []);
  }

  /// `Remove product`
  String get removeProduct {
    return Intl.message(
      'Remove product',
      name: 'removeProduct',
      desc: '',
      args: [],
    );
  }

  /// `Product name`
  String get productName {
    return Intl.message(
      'Product name',
      name: 'productName',
      desc: '',
      args: [],
    );
  }

  /// `Weight`
  String get weight {
    return Intl.message('Weight', name: 'weight', desc: '', args: []);
  }

  /// `Package weight`
  String get packageWeight {
    return Intl.message(
      'Package weight',
      name: 'packageWeight',
      desc: '',
      args: [],
    );
  }

  /// `Package count`
  String get packageCount {
    return Intl.message(
      'Package count',
      name: 'packageCount',
      desc: '',
      args: [],
    );
  }

  /// `Price`
  String get price {
    return Intl.message('Price', name: 'price', desc: '', args: []);
  }

  /// `Default price (optional)`
  String get default_price_optional {
    return Intl.message(
      'Default price (optional)',
      name: 'default_price_optional',
      desc: '',
      args: [],
    );
  }

  /// `Amount paid`
  String get paidAmount {
    return Intl.message('Amount paid', name: 'paidAmount', desc: '', args: []);
  }

  /// `EGP`
  String get currency {
    return Intl.message('EGP', name: 'currency', desc: '', args: []);
  }

  /// `Invoice total`
  String get invoiceTotal {
    return Intl.message(
      'Invoice total',
      name: 'invoiceTotal',
      desc: '',
      args: [],
    );
  }

  /// `Outstanding balance`
  String get outstandingBalance {
    return Intl.message(
      'Outstanding balance',
      name: 'outstandingBalance',
      desc: '',
      args: [],
    );
  }

  /// `Enter a name`
  String get nameRequired {
    return Intl.message(
      'Enter a name',
      name: 'nameRequired',
      desc: '',
      args: [],
    );
  }

  /// `Enter a valid finite number`
  String get invalidNumber {
    return Intl.message(
      'Enter a valid finite number',
      name: 'invalidNumber',
      desc: '',
      args: [],
    );
  }

  /// `Enter a whole number`
  String get invalidInteger {
    return Intl.message(
      'Enter a whole number',
      name: 'invalidInteger',
      desc: '',
      args: [],
    );
  }

  /// `Add at least one product before saving.`
  String get invoiceNeedsProduct {
    return Intl.message(
      'Add at least one product before saving.',
      name: 'invoiceNeedsProduct',
      desc: '',
      args: [],
    );
  }

  /// `The stored date or time could not be parsed. Choose a replacement if needed.`
  String get legacyDatePickerHint {
    return Intl.message(
      'The stored date or time could not be parsed. Choose a replacement if needed.',
      name: 'legacyDatePickerHint',
      desc: '',
      args: [],
    );
  }

  /// `Purchase`
  String get purchase {
    return Intl.message('Purchase', name: 'purchase', desc: '', args: []);
  }

  /// `Sale`
  String get sale {
    return Intl.message('Sale', name: 'sale', desc: '', args: []);
  }

  /// `Storage`
  String get storage {
    return Intl.message('Storage', name: 'storage', desc: '', args: []);
  }

  /// `Manufacture`
  String get manufacture {
    return Intl.message('Manufacture', name: 'manufacture', desc: '', args: []);
  }

  /// `Could not save invoice changes`
  String get couldNotSaveInvoice {
    return Intl.message(
      'Could not save invoice changes',
      name: 'couldNotSaveInvoice',
      desc: '',
      args: [],
    );
  }

  /// `Save changes`
  String get saveChanges {
    return Intl.message(
      'Save changes',
      name: 'saveChanges',
      desc: '',
      args: [],
    );
  }

  /// `Storage value`
  String get storageInvoiceValue {
    return Intl.message(
      'Storage value',
      name: 'storageInvoiceValue',
      desc: '',
      args: [],
    );
  }

  /// `Stored net weight`
  String get storedNetWeight {
    return Intl.message(
      'Stored net weight',
      name: 'storedNetWeight',
      desc: '',
      args: [],
    );
  }

  /// `Storage invoices`
  String get storageInvoiceCount {
    return Intl.message(
      'Storage invoices',
      name: 'storageInvoiceCount',
      desc: '',
      args: [],
    );
  }

  /// `EGP`
  String get storageCurrency {
    return Intl.message('EGP', name: 'storageCurrency', desc: '', args: []);
  }

  /// `kg`
  String get kilograms {
    return Intl.message('kg', name: 'kilograms', desc: '', args: []);
  }

  /// `Search by serial or product name`
  String get customerInvoiceSearchHint {
    return Intl.message(
      'Search by serial or product name',
      name: 'customerInvoiceSearchHint',
      desc: '',
      args: [],
    );
  }

  /// `Search by serial, product or customer`
  String get allInvoicesSearchHint {
    return Intl.message(
      'Search by serial, product or customer',
      name: 'allInvoicesSearchHint',
      desc: '',
      args: [],
    );
  }

  /// `Recent invoices`
  String get recentInvoices {
    return Intl.message(
      'Recent invoices',
      name: 'recentInvoices',
      desc: '',
      args: [],
    );
  }

  /// `No invoices yet`
  String get noRecentInvoices {
    return Intl.message(
      'No invoices yet',
      name: 'noRecentInvoices',
      desc: '',
      args: [],
    );
  }

  /// `Clear search`
  String get clearInvoiceSearch {
    return Intl.message(
      'Clear search',
      name: 'clearInvoiceSearch',
      desc: '',
      args: [],
    );
  }

  /// `No invoices match your search`
  String get noInvoicesMatchSearch {
    return Intl.message(
      'No invoices match your search',
      name: 'noInvoicesMatchSearch',
      desc: '',
      args: [],
    );
  }

  /// `Invoice type`
  String get invoiceActionFilter {
    return Intl.message(
      'Invoice type',
      name: 'invoiceActionFilter',
      desc: '',
      args: [],
    );
  }

  /// `Invoice #`
  String get invoiceNumber {
    return Intl.message('Invoice #', name: 'invoiceNumber', desc: '', args: []);
  }

  /// `Date range`
  String get dateRangeFilter {
    return Intl.message(
      'Date range',
      name: 'dateRangeFilter',
      desc: '',
      args: [],
    );
  }

  /// `Select date range`
  String get selectDateRange {
    return Intl.message(
      'Select date range',
      name: 'selectDateRange',
      desc: '',
      args: [],
    );
  }

  /// `Clear date filter`
  String get clearDateFilter {
    return Intl.message(
      'Clear date filter',
      name: 'clearDateFilter',
      desc: '',
      args: [],
    );
  }

  /// `Payment status`
  String get paymentStatusFilter {
    return Intl.message(
      'Payment status',
      name: 'paymentStatusFilter',
      desc: '',
      args: [],
    );
  }

  /// `All`
  String get allInvoicesFilter {
    return Intl.message('All', name: 'allInvoicesFilter', desc: '', args: []);
  }

  /// `Paid`
  String get paidStatus {
    return Intl.message('Paid', name: 'paidStatus', desc: '', args: []);
  }

  /// `Partially paid`
  String get partiallyPaidStatus {
    return Intl.message(
      'Partially paid',
      name: 'partiallyPaidStatus',
      desc: '',
      args: [],
    );
  }

  /// `Unpaid`
  String get unpaidStatus {
    return Intl.message('Unpaid', name: 'unpaidStatus', desc: '', args: []);
  }

  /// `Reset filters`
  String get resetInvoiceFilters {
    return Intl.message(
      'Reset filters',
      name: 'resetInvoiceFilters',
      desc: '',
      args: [],
    );
  }

  /// `Invoice filters`
  String get invoiceFilters {
    return Intl.message(
      'Invoice filters',
      name: 'invoiceFilters',
      desc: '',
      args: [],
    );
  }

  /// `Apply`
  String get applyFilters {
    return Intl.message('Apply', name: 'applyFilters', desc: '', args: []);
  }

  /// `No invoices match the search or filters`
  String get noInvoicesMatchFilters {
    return Intl.message(
      'No invoices match the search or filters',
      name: 'noInvoicesMatchFilters',
      desc: '',
      args: [],
    );
  }

  /// `Issue invoice`
  String get invoice_screen_title {
    return Intl.message(
      'Issue invoice',
      name: 'invoice_screen_title',
      desc: '',
      args: [],
    );
  }

  /// `New invoice`
  String get new_invoice {
    return Intl.message('New invoice', name: 'new_invoice', desc: '', args: []);
  }

  /// `New`
  String get new_label {
    return Intl.message('New', name: 'new_label', desc: '', args: []);
  }

  /// `Delete saved invoice`
  String get delete_saved_invoice {
    return Intl.message(
      'Delete saved invoice',
      name: 'delete_saved_invoice',
      desc: '',
      args: [],
    );
  }

  /// `Only the current invoice data will be cleared. Saved invoices will not be deleted.`
  String get clear_draft_message {
    return Intl.message(
      'Only the current invoice data will be cleared. Saved invoices will not be deleted.',
      name: 'clear_draft_message',
      desc: '',
      args: [],
    );
  }

  /// `Are you sure you want to delete the saved invoice? This action cannot be undone.`
  String get delete_saved_invoice_confirm {
    return Intl.message(
      'Are you sure you want to delete the saved invoice? This action cannot be undone.',
      name: 'delete_saved_invoice_confirm',
      desc: '',
      args: [],
    );
  }

  /// `No saved invoice is open to delete`
  String get no_saved_invoice_to_delete {
    return Intl.message(
      'No saved invoice is open to delete',
      name: 'no_saved_invoice_to_delete',
      desc: '',
      args: [],
    );
  }

  /// `A new invoice is ready`
  String get new_invoice_ready {
    return Intl.message(
      'A new invoice is ready',
      name: 'new_invoice_ready',
      desc: '',
      args: [],
    );
  }

  /// `Invoice deleted. A new invoice is ready`
  String get invoice_deleted_new_ready {
    return Intl.message(
      'Invoice deleted. A new invoice is ready',
      name: 'invoice_deleted_new_ready',
      desc: '',
      args: [],
    );
  }

  /// `Could not save the invoice`
  String get save_invoice_failed {
    return Intl.message(
      'Could not save the invoice',
      name: 'save_invoice_failed',
      desc: '',
      args: [],
    );
  }

  /// `The invoice was saved, but sharing failed`
  String get share_invoice_failed {
    return Intl.message(
      'The invoice was saved, but sharing failed',
      name: 'share_invoice_failed',
      desc: '',
      args: [],
    );
  }

  /// `Invoice saved successfully`
  String get invoice_saved_successfully {
    return Intl.message(
      'Invoice saved successfully',
      name: 'invoice_saved_successfully',
      desc: '',
      args: [],
    );
  }

  /// `Preview`
  String get preview {
    return Intl.message('Preview', name: 'preview', desc: '', args: []);
  }

  /// `Collected`
  String get collected_amount_label {
    return Intl.message(
      'Collected',
      name: 'collected_amount_label',
      desc: '',
      args: [],
    );
  }

  /// `Discount`
  String get discount {
    return Intl.message('Discount', name: 'discount', desc: '', args: []);
  }

  /// `Add discount`
  String get add_discount {
    return Intl.message(
      'Add discount',
      name: 'add_discount',
      desc: '',
      args: [],
    );
  }

  /// `Discount amount`
  String get discount_amount {
    return Intl.message(
      'Discount amount',
      name: 'discount_amount',
      desc: '',
      args: [],
    );
  }

  /// `Discount percent`
  String get discount_percent {
    return Intl.message(
      'Discount percent',
      name: 'discount_percent',
      desc: '',
      args: [],
    );
  }

  /// `Switch to amount`
  String get switch_to_amount {
    return Intl.message(
      'Switch to amount',
      name: 'switch_to_amount',
      desc: '',
      args: [],
    );
  }

  /// `Switch to percent`
  String get switch_to_percent {
    return Intl.message(
      'Switch to percent',
      name: 'switch_to_percent',
      desc: '',
      args: [],
    );
  }

  /// `Clear discount`
  String get clear_discount {
    return Intl.message(
      'Clear discount',
      name: 'clear_discount',
      desc: '',
      args: [],
    );
  }

  /// `Double-tap to clear`
  String get clear_field {
    return Intl.message(
      'Double-tap to clear',
      name: 'clear_field',
      desc: '',
      args: [],
    );
  }

  /// `Clear`
  String get clear_text {
    return Intl.message('Clear', name: 'clear_text', desc: '', args: []);
  }

  /// `Discount cannot exceed the invoice total`
  String get discount_exceeds_total {
    return Intl.message(
      'Discount cannot exceed the invoice total',
      name: 'discount_exceeds_total',
      desc: '',
      args: [],
    );
  }

  /// `Percent must be between 0 and 100`
  String get discount_percent_range {
    return Intl.message(
      'Percent must be between 0 and 100',
      name: 'discount_percent_range',
      desc: '',
      args: [],
    );
  }

  /// `Subtotal`
  String get subtotal {
    return Intl.message('Subtotal', name: 'subtotal', desc: '', args: []);
  }

  /// `Save`
  String get save {
    return Intl.message('Save', name: 'save', desc: '', args: []);
  }

  /// `Send`
  String get send {
    return Intl.message('Send', name: 'send', desc: '', args: []);
  }

  /// `Share via WhatsApp`
  String get share_via_whatsapp {
    return Intl.message(
      'Share via WhatsApp',
      name: 'share_via_whatsapp',
      desc: '',
      args: [],
    );
  }

  /// `Send PDF + Excel via WhatsApp`
  String get share_invoice_bundle_via_whatsapp {
    return Intl.message(
      'Send PDF + Excel via WhatsApp',
      name: 'share_invoice_bundle_via_whatsapp',
      desc: '',
      args: [],
    );
  }

  /// `Grand total`
  String get grand_total {
    return Intl.message('Grand total', name: 'grand_total', desc: '', args: []);
  }

  /// `No products added`
  String get no_products_added {
    return Intl.message(
      'No products added',
      name: 'no_products_added',
      desc: '',
      args: [],
    );
  }

  /// `Start adding products to the invoice`
  String get start_adding_products {
    return Intl.message(
      'Start adding products to the invoice',
      name: 'start_adding_products',
      desc: '',
      args: [],
    );
  }

  /// `Please enter the collected amount`
  String get enter_collected_amount {
    return Intl.message(
      'Please enter the collected amount',
      name: 'enter_collected_amount',
      desc: '',
      args: [],
    );
  }

  /// `Product added successfully`
  String get product_added {
    return Intl.message(
      'Product added successfully',
      name: 'product_added',
      desc: '',
      args: [],
    );
  }

  /// `Delete`
  String get delete {
    return Intl.message('Delete', name: 'delete', desc: '', args: []);
  }

  /// `Please select the invoice type first`
  String get select_invoice_type_first {
    return Intl.message(
      'Please select the invoice type first',
      name: 'select_invoice_type_first',
      desc: '',
      args: [],
    );
  }

  /// `Please select a product`
  String get select_product {
    return Intl.message(
      'Please select a product',
      name: 'select_product',
      desc: '',
      args: [],
    );
  }

  /// `Could not access invoice data. Please try again.`
  String get data_unavailable {
    return Intl.message(
      'Could not access invoice data. Please try again.',
      name: 'data_unavailable',
      desc: '',
      args: [],
    );
  }

  /// `Invoice`
  String get invoice {
    return Intl.message('Invoice', name: 'invoice', desc: '', args: []);
  }

  /// `Change invoice type`
  String get change_invoice_type {
    return Intl.message(
      'Change invoice type',
      name: 'change_invoice_type',
      desc: '',
      args: [],
    );
  }

  /// `Select a product`
  String get select_product_hint {
    return Intl.message(
      'Select a product',
      name: 'select_product_hint',
      desc: '',
      args: [],
    );
  }

  /// `Weight or count`
  String get weight_or_count {
    return Intl.message(
      'Weight or count',
      name: 'weight_or_count',
      desc: '',
      args: [],
    );
  }

  /// `Please enter the weight`
  String get weight_required {
    return Intl.message(
      'Please enter the weight',
      name: 'weight_required',
      desc: '',
      args: [],
    );
  }

  /// `Please enter the price`
  String get price_required {
    return Intl.message(
      'Please enter the price',
      name: 'price_required',
      desc: '',
      args: [],
    );
  }

  /// `Enter the package count first`
  String get package_count_required {
    return Intl.message(
      'Enter the package count first',
      name: 'package_count_required',
      desc: '',
      args: [],
    );
  }

  /// `Enter the empty package weight`
  String get package_weight_required {
    return Intl.message(
      'Enter the empty package weight',
      name: 'package_weight_required',
      desc: '',
      args: [],
    );
  }

  /// `Enter at least 4 characters`
  String get customer_name_min_length {
    return Intl.message(
      'Enter at least 4 characters',
      name: 'customer_name_min_length',
      desc: '',
      args: [],
    );
  }

  /// `Could not load suggestions`
  String get error_loading_suggestions {
    return Intl.message(
      'Could not load suggestions',
      name: 'error_loading_suggestions',
      desc: '',
      args: [],
    );
  }

  /// `Could not save suggestions`
  String get error_saving_suggestions {
    return Intl.message(
      'Could not save suggestions',
      name: 'error_saving_suggestions',
      desc: '',
      args: [],
    );
  }

  /// `Could not add the suggestion`
  String get error_adding_suggestions {
    return Intl.message(
      'Could not add the suggestion',
      name: 'error_adding_suggestions',
      desc: '',
      args: [],
    );
  }

  /// `Could not submit the suggestion`
  String get error_submitting_suggestions {
    return Intl.message(
      'Could not submit the suggestion',
      name: 'error_submitting_suggestions',
      desc: '',
      args: [],
    );
  }

  /// `Suggestion removed`
  String get suggestion_removed {
    return Intl.message(
      'Suggestion removed',
      name: 'suggestion_removed',
      desc: '',
      args: [],
    );
  }

  /// `Weight details`
  String get weight_details {
    return Intl.message(
      'Weight details',
      name: 'weight_details',
      desc: '',
      args: [],
    );
  }

  /// `Totals`
  String get totals {
    return Intl.message('Totals', name: 'totals', desc: '', args: []);
  }

  /// `Product details`
  String get product_details {
    return Intl.message(
      'Product details',
      name: 'product_details',
      desc: '',
      args: [],
    );
  }

  /// `Confirm deletion`
  String get confirm_delete {
    return Intl.message(
      'Confirm deletion',
      name: 'confirm_delete',
      desc: '',
      args: [],
    );
  }

  /// `Are you sure you want to delete this product?`
  String get confirm_delete_product {
    return Intl.message(
      'Are you sure you want to delete this product?',
      name: 'confirm_delete_product',
      desc: '',
      args: [],
    );
  }

  /// `Net weight`
  String get net_weight {
    return Intl.message('Net weight', name: 'net_weight', desc: '', args: []);
  }

  /// `Total`
  String get total {
    return Intl.message('Total', name: 'total', desc: '', args: []);
  }

  /// `Total amount`
  String get total_amount {
    return Intl.message(
      'Total amount',
      name: 'total_amount',
      desc: '',
      args: [],
    );
  }

  /// `Remaining`
  String get remaining {
    return Intl.message('Remaining', name: 'remaining', desc: '', args: []);
  }

  /// `Customers and suppliers`
  String get customers_and_suppliers {
    return Intl.message(
      'Customers and suppliers',
      name: 'customers_and_suppliers',
      desc: '',
      args: [],
    );
  }

  /// `Invoice history`
  String get invoice_history {
    return Intl.message(
      'Invoice history',
      name: 'invoice_history',
      desc: '',
      args: [],
    );
  }

  /// `No invoices for this customer`
  String get no_customer_invoices {
    return Intl.message(
      'No invoices for this customer',
      name: 'no_customer_invoices',
      desc: '',
      args: [],
    );
  }

  /// `Net due to the customer`
  String get net_due_to_customer {
    return Intl.message(
      'Net due to the customer',
      name: 'net_due_to_customer',
      desc: '',
      args: [],
    );
  }

  /// `Net due to you`
  String get net_due_to_you {
    return Intl.message(
      'Net due to you',
      name: 'net_due_to_you',
      desc: '',
      args: [],
    );
  }

  /// `Account balanced`
  String get account_balanced {
    return Intl.message(
      'Account balanced',
      name: 'account_balanced',
      desc: '',
      args: [],
    );
  }

  /// `Purchases`
  String get purchases {
    return Intl.message('Purchases', name: 'purchases', desc: '', args: []);
  }

  /// `Sales`
  String get sales {
    return Intl.message('Sales', name: 'sales', desc: '', args: []);
  }

  /// `Invoice options`
  String get invoice_options {
    return Intl.message(
      'Invoice options',
      name: 'invoice_options',
      desc: '',
      args: [],
    );
  }

  /// `Edit`
  String get edit {
    return Intl.message('Edit', name: 'edit', desc: '', args: []);
  }

  /// `Share`
  String get share {
    return Intl.message('Share', name: 'share', desc: '', args: []);
  }

  /// `Are you sure you want to delete this invoice?\nThis action cannot be undone.`
  String get confirm_delete_invoice {
    return Intl.message(
      'Are you sure you want to delete this invoice?\nThis action cannot be undone.',
      name: 'confirm_delete_invoice',
      desc: '',
      args: [],
    );
  }

  /// `Could not delete the invoice`
  String get could_not_delete_invoice {
    return Intl.message(
      'Could not delete the invoice',
      name: 'could_not_delete_invoice',
      desc: '',
      args: [],
    );
  }

  /// `Could not load the invoice history`
  String get could_not_load_invoices {
    return Intl.message(
      'Could not load the invoice history',
      name: 'could_not_load_invoices',
      desc: '',
      args: [],
    );
  }

  /// `Retry`
  String get retry {
    return Intl.message('Retry', name: 'retry', desc: '', args: []);
  }

  /// `Changes saved, but the invoice history could not be refreshed`
  String get invoice_saved_reload_failed {
    return Intl.message(
      'Changes saved, but the invoice history could not be refreshed',
      name: 'invoice_saved_reload_failed',
      desc: '',
      args: [],
    );
  }

  /// `Could not share the invoice`
  String get could_not_share_invoice {
    return Intl.message(
      'Could not share the invoice',
      name: 'could_not_share_invoice',
      desc: '',
      args: [],
    );
  }

  /// `1 invoice`
  String get invoice_count_one {
    return Intl.message(
      '1 invoice',
      name: 'invoice_count_one',
      desc: '',
      args: [],
    );
  }

  /// `2 invoices`
  String get invoice_count_two {
    return Intl.message(
      '2 invoices',
      name: 'invoice_count_two',
      desc: '',
      args: [],
    );
  }

  /// `invoices`
  String get invoices_few {
    return Intl.message('invoices', name: 'invoices_few', desc: '', args: []);
  }

  /// `invoices`
  String get invoices_many {
    return Intl.message('invoices', name: 'invoices_many', desc: '', args: []);
  }

  /// `Transaction`
  String get operation {
    return Intl.message('Transaction', name: 'operation', desc: '', args: []);
  }

  /// `Customer information`
  String get customer_info {
    return Intl.message(
      'Customer information',
      name: 'customer_info',
      desc: '',
      args: [],
    );
  }

  /// `Name`
  String get name {
    return Intl.message('Name', name: 'name', desc: '', args: []);
  }

  /// `Financial summary`
  String get financial_summary {
    return Intl.message(
      'Financial summary',
      name: 'financial_summary',
      desc: '',
      args: [],
    );
  }

  /// `Paid`
  String get paid {
    return Intl.message('Paid', name: 'paid', desc: '', args: []);
  }

  /// `Close`
  String get close {
    return Intl.message('Close', name: 'close', desc: '', args: []);
  }

  /// `Price per kg`
  String get price_per_kg {
    return Intl.message(
      'Price per kg',
      name: 'price_per_kg',
      desc: '',
      args: [],
    );
  }

  /// `Empty packages`
  String get empty_packages {
    return Intl.message(
      'Empty packages',
      name: 'empty_packages',
      desc: '',
      args: [],
    );
  }

  /// `Invoice settings`
  String get invoice_settings {
    return Intl.message(
      'Invoice settings',
      name: 'invoice_settings',
      desc: '',
      args: [],
    );
  }

  /// `Choose logo`
  String get choose_logo {
    return Intl.message('Choose logo', name: 'choose_logo', desc: '', args: []);
  }

  /// `Manager name`
  String get manager_name {
    return Intl.message(
      'Manager name',
      name: 'manager_name',
      desc: '',
      args: [],
    );
  }

  /// `Enter the manager name`
  String get enter_manager_name {
    return Intl.message(
      'Enter the manager name',
      name: 'enter_manager_name',
      desc: '',
      args: [],
    );
  }

  /// `Manager phone`
  String get manager_phone {
    return Intl.message(
      'Manager phone',
      name: 'manager_phone',
      desc: '',
      args: [],
    );
  }

  /// `Enter the phone number`
  String get enter_phone {
    return Intl.message(
      'Enter the phone number',
      name: 'enter_phone',
      desc: '',
      args: [],
    );
  }

  /// `Company name`
  String get company_name {
    return Intl.message(
      'Company name',
      name: 'company_name',
      desc: '',
      args: [],
    );
  }

  /// `Company description`
  String get company_description {
    return Intl.message(
      'Company description',
      name: 'company_description',
      desc: '',
      args: [],
    );
  }

  /// `QR data`
  String get qr_data {
    return Intl.message('QR data', name: 'qr_data', desc: '', args: []);
  }

  /// `Order defaults`
  String get order_defaults {
    return Intl.message(
      'Order defaults',
      name: 'order_defaults',
      desc: '',
      args: [],
    );
  }

  /// `Default package weight`
  String get default_package_weight {
    return Intl.message(
      'Default package weight',
      name: 'default_package_weight',
      desc: '',
      args: [],
    );
  }

  /// `Default package count`
  String get default_package_count {
    return Intl.message(
      'Default package count',
      name: 'default_package_count',
      desc: '',
      args: [],
    );
  }

  /// `Show package weight field`
  String get show_package_weight {
    return Intl.message(
      'Show package weight field',
      name: 'show_package_weight',
      desc: '',
      args: [],
    );
  }

  /// `Show package count field`
  String get show_package_number {
    return Intl.message(
      'Show package count field',
      name: 'show_package_number',
      desc: '',
      args: [],
    );
  }

  /// `Enable manufacture invoices`
  String get show_manufacture_invoice {
    return Intl.message(
      'Enable manufacture invoices',
      name: 'show_manufacture_invoice',
      desc: '',
      args: [],
    );
  }

  /// `Reset to defaults`
  String get reset_to_defaults {
    return Intl.message(
      'Reset to defaults',
      name: 'reset_to_defaults',
      desc: '',
      args: [],
    );
  }

  /// `Reset`
  String get reset_action {
    return Intl.message('Reset', name: 'reset_action', desc: '', args: []);
  }

  /// `Reset all invoice settings and order defaults?`
  String get reset_defaults_confirm {
    return Intl.message(
      'Reset all invoice settings and order defaults?',
      name: 'reset_defaults_confirm',
      desc: '',
      args: [],
    );
  }

  /// `Invoice settings will also be restored.`
  String get restore_settings_included {
    return Intl.message(
      'Invoice settings will also be restored.',
      name: 'restore_settings_included',
      desc: '',
      args: [],
    );
  }

  /// `Enter a package weight of zero or more`
  String get invalid_default_package_weight {
    return Intl.message(
      'Enter a package weight of zero or more',
      name: 'invalid_default_package_weight',
      desc: '',
      args: [],
    );
  }

  /// `Enter a whole package count of zero or more`
  String get invalid_default_package_count {
    return Intl.message(
      'Enter a whole package count of zero or more',
      name: 'invalid_default_package_count',
      desc: '',
      args: [],
    );
  }

  /// `Invoice settings saved`
  String get invoice_settings_saved {
    return Intl.message(
      'Invoice settings saved',
      name: 'invoice_settings_saved',
      desc: '',
      args: [],
    );
  }

  /// `Could not save invoice settings`
  String get could_not_save_settings {
    return Intl.message(
      'Could not save invoice settings',
      name: 'could_not_save_settings',
      desc: '',
      args: [],
    );
  }

  /// `Product management`
  String get product_management {
    return Intl.message(
      'Product management',
      name: 'product_management',
      desc: '',
      args: [],
    );
  }

  /// `Add, edit, and delete products`
  String get product_management_desc {
    return Intl.message(
      'Add, edit, and delete products',
      name: 'product_management_desc',
      desc: '',
      args: [],
    );
  }

  /// `Search products`
  String get productSearchHint {
    return Intl.message(
      'Search products',
      name: 'productSearchHint',
      desc: '',
      args: [],
    );
  }

  /// `No products match your search`
  String get noProductsMatchSearch {
    return Intl.message(
      'No products match your search',
      name: 'noProductsMatchSearch',
      desc: '',
      args: [],
    );
  }

  /// `Add new product`
  String get add_new_product {
    return Intl.message(
      'Add new product',
      name: 'add_new_product',
      desc: '',
      args: [],
    );
  }

  /// `Edit product`
  String get edit_product {
    return Intl.message(
      'Edit product',
      name: 'edit_product',
      desc: '',
      args: [],
    );
  }

  /// `Delete product`
  String get delete_product {
    return Intl.message(
      'Delete product',
      name: 'delete_product',
      desc: '',
      args: [],
    );
  }

  /// `Product added successfully`
  String get product_added_successfully {
    return Intl.message(
      'Product added successfully',
      name: 'product_added_successfully',
      desc: '',
      args: [],
    );
  }

  /// `Product updated successfully`
  String get product_updated_successfully {
    return Intl.message(
      'Product updated successfully',
      name: 'product_updated_successfully',
      desc: '',
      args: [],
    );
  }

  /// `Product deleted`
  String get product_deleted_successfully {
    return Intl.message(
      'Product deleted',
      name: 'product_deleted_successfully',
      desc: '',
      args: [],
    );
  }

  /// `Could not add the product`
  String get could_not_add_product {
    return Intl.message(
      'Could not add the product',
      name: 'could_not_add_product',
      desc: '',
      args: [],
    );
  }

  /// `A product with this name already exists`
  String get product_already_exists {
    return Intl.message(
      'A product with this name already exists',
      name: 'product_already_exists',
      desc: '',
      args: [],
    );
  }

  /// `Enter a default price of zero or more`
  String get invalid_default_price {
    return Intl.message(
      'Enter a default price of zero or more',
      name: 'invalid_default_price',
      desc: '',
      args: [],
    );
  }

  /// `Could not update the product`
  String get could_not_update_product {
    return Intl.message(
      'Could not update the product',
      name: 'could_not_update_product',
      desc: '',
      args: [],
    );
  }

  /// `Could not delete the product`
  String get could_not_delete_product {
    return Intl.message(
      'Could not delete the product',
      name: 'could_not_delete_product',
      desc: '',
      args: [],
    );
  }

  /// `Export products`
  String get export_products {
    return Intl.message(
      'Export products',
      name: 'export_products',
      desc: '',
      args: [],
    );
  }

  /// `Import products`
  String get import_products {
    return Intl.message(
      'Import products',
      name: 'import_products',
      desc: '',
      args: [],
    );
  }

  /// `There are no products to export`
  String get products_export_empty {
    return Intl.message(
      'There are no products to export',
      name: 'products_export_empty',
      desc: '',
      args: [],
    );
  }

  /// `Could not export products`
  String get products_export_failed {
    return Intl.message(
      'Could not export products',
      name: 'products_export_failed',
      desc: '',
      args: [],
    );
  }

  /// `Products restored`
  String get products_imported {
    return Intl.message(
      'Products restored',
      name: 'products_imported',
      desc: '',
      args: [],
    );
  }

  /// `Could not restore products`
  String get products_import_failed {
    return Intl.message(
      'Could not restore products',
      name: 'products_import_failed',
      desc: '',
      args: [],
    );
  }

  /// `The file contains no products`
  String get products_import_empty {
    return Intl.message(
      'The file contains no products',
      name: 'products_import_empty',
      desc: '',
      args: [],
    );
  }

  /// `Restoring will replace your current products and default prices. Continue?`
  String get products_import_confirm {
    return Intl.message(
      'Restoring will replace your current products and default prices. Continue?',
      name: 'products_import_confirm',
      desc: '',
      args: [],
    );
  }

  /// `Restore`
  String get import_action {
    return Intl.message('Restore', name: 'import_action', desc: '', args: []);
  }

  /// `No products`
  String get no_products {
    return Intl.message('No products', name: 'no_products', desc: '', args: []);
  }

  /// `Tap + to add a new product`
  String get tap_to_add_product {
    return Intl.message(
      'Tap + to add a new product',
      name: 'tap_to_add_product',
      desc: '',
      args: [],
    );
  }

  /// `Check out the Arqamy app on Google Play`
  String get share_app_message {
    return Intl.message(
      'Check out the Arqamy app on Google Play',
      name: 'share_app_message',
      desc: '',
      args: [],
    );
  }

  /// `Could not save the appearance setting`
  String get could_not_save_appearance {
    return Intl.message(
      'Could not save the appearance setting',
      name: 'could_not_save_appearance',
      desc: '',
      args: [],
    );
  }

  /// `Customer invoice`
  String get pdf_document_title {
    return Intl.message(
      'Customer invoice',
      name: 'pdf_document_title',
      desc: '',
      args: [],
    );
  }

  /// `Purchase invoice`
  String get pdf_purchase_invoice {
    return Intl.message(
      'Purchase invoice',
      name: 'pdf_purchase_invoice',
      desc: '',
      args: [],
    );
  }

  /// `Sale invoice`
  String get pdf_sale_invoice {
    return Intl.message(
      'Sale invoice',
      name: 'pdf_sale_invoice',
      desc: '',
      args: [],
    );
  }

  /// `Storage invoice`
  String get pdf_storage_invoice {
    return Intl.message(
      'Storage invoice',
      name: 'pdf_storage_invoice',
      desc: '',
      args: [],
    );
  }

  /// `Management`
  String get pdf_management {
    return Intl.message(
      'Management',
      name: 'pdf_management',
      desc: '',
      args: [],
    );
  }

  /// `Tel`
  String get pdf_phone {
    return Intl.message('Tel', name: 'pdf_phone', desc: '', args: []);
  }

  /// `Mr.`
  String get pdf_mr {
    return Intl.message('Mr.', name: 'pdf_mr', desc: '', args: []);
  }

  /// `Issued`
  String get pdf_issued {
    return Intl.message('Issued', name: 'pdf_issued', desc: '', args: []);
  }

  /// `Product summary`
  String get pdf_product_summary {
    return Intl.message(
      'Product summary',
      name: 'pdf_product_summary',
      desc: '',
      args: [],
    );
  }

  /// `Invoice total`
  String get pdf_invoice_total {
    return Intl.message(
      'Invoice total',
      name: 'pdf_invoice_total',
      desc: '',
      args: [],
    );
  }

  /// `Collected`
  String get pdf_collected {
    return Intl.message('Collected', name: 'pdf_collected', desc: '', args: []);
  }

  /// `Remaining`
  String get pdf_remaining {
    return Intl.message('Remaining', name: 'pdf_remaining', desc: '', args: []);
  }

  /// `Weight (kg)`
  String get weight_kg {
    return Intl.message('Weight (kg)', name: 'weight_kg', desc: '', args: []);
  }

  /// `Package weight (kg)`
  String get package_weight_kg {
    return Intl.message(
      'Package weight (kg)',
      name: 'package_weight_kg',
      desc: '',
      args: [],
    );
  }

  /// `Net weight (kg)`
  String get net_weight_kg {
    return Intl.message(
      'Net weight (kg)',
      name: 'net_weight_kg',
      desc: '',
      args: [],
    );
  }

  /// `Price (EGP)`
  String get price_egp {
    return Intl.message('Price (EGP)', name: 'price_egp', desc: '', args: []);
  }

  /// `Total (EGP)`
  String get total_egp {
    return Intl.message('Total (EGP)', name: 'total_egp', desc: '', args: []);
  }

  /// `Total price`
  String get total_price {
    return Intl.message('Total price', name: 'total_price', desc: '', args: []);
  }

  /// `Invoice actions`
  String get invoice_actions {
    return Intl.message(
      'Invoice actions',
      name: 'invoice_actions',
      desc: '',
      args: [],
    );
  }

  /// `Back up invoices`
  String get backup_invoices {
    return Intl.message(
      'Back up invoices',
      name: 'backup_invoices',
      desc: '',
      args: [],
    );
  }

  /// `Save all invoices to a file you can keep safe`
  String get backup_invoices_desc {
    return Intl.message(
      'Save all invoices to a file you can keep safe',
      name: 'backup_invoices_desc',
      desc: '',
      args: [],
    );
  }

  /// `There are no invoices to back up yet`
  String get backup_no_invoices {
    return Intl.message(
      'There are no invoices to back up yet',
      name: 'backup_no_invoices',
      desc: '',
      args: [],
    );
  }

  /// `Could not create the backup`
  String get backup_failed {
    return Intl.message(
      'Could not create the backup',
      name: 'backup_failed',
      desc: '',
      args: [],
    );
  }

  /// `Restore from backup`
  String get restore_invoices {
    return Intl.message(
      'Restore from backup',
      name: 'restore_invoices',
      desc: '',
      args: [],
    );
  }

  /// `Add invoices from a backup file`
  String get restore_invoices_desc {
    return Intl.message(
      'Add invoices from a backup file',
      name: 'restore_invoices_desc',
      desc: '',
      args: [],
    );
  }

  /// `Invoices from the backup will be merged with your saved invoices. A saved invoice with the same ID is replaced by the backup copy. All other saved invoices are kept.`
  String get restore_confirm_message {
    return Intl.message(
      'Invoices from the backup will be merged with your saved invoices. A saved invoice with the same ID is replaced by the backup copy. All other saved invoices are kept.',
      name: 'restore_confirm_message',
      desc: '',
      args: [],
    );
  }

  /// `New invoices`
  String get restore_new_invoices {
    return Intl.message(
      'New invoices',
      name: 'restore_new_invoices',
      desc: '',
      args: [],
    );
  }

  /// `Invoices to replace`
  String get restore_replaced_invoices {
    return Intl.message(
      'Invoices to replace',
      name: 'restore_replaced_invoices',
      desc: '',
      args: [],
    );
  }

  /// `Restore`
  String get restore_action {
    return Intl.message('Restore', name: 'restore_action', desc: '', args: []);
  }

  /// `The backup contains no invoices`
  String get restore_empty_backup {
    return Intl.message(
      'The backup contains no invoices',
      name: 'restore_empty_backup',
      desc: '',
      args: [],
    );
  }

  /// `Backup restored`
  String get restore_done {
    return Intl.message(
      'Backup restored',
      name: 'restore_done',
      desc: '',
      args: [],
    );
  }

  /// `This is not a valid invoice backup`
  String get restore_invalid_backup {
    return Intl.message(
      'This is not a valid invoice backup',
      name: 'restore_invalid_backup',
      desc: '',
      args: [],
    );
  }

  /// `Could not restore the backup`
  String get restore_failed {
    return Intl.message(
      'Could not restore the backup',
      name: 'restore_failed',
      desc: '',
      args: [],
    );
  }

  /// `Link customers`
  String get link_customers {
    return Intl.message(
      'Link customers',
      name: 'link_customers',
      desc: '',
      args: [],
    );
  }

  /// `Debug preview: give each customer a stable ID`
  String get link_customers_desc {
    return Intl.message(
      'Debug preview: give each customer a stable ID',
      name: 'link_customers_desc',
      desc: '',
      args: [],
    );
  }

  /// `A backup is saved first. Invoices whose customer name has a single spelling are linked to a customer record. Names with several spellings are left for you to confirm later.`
  String get link_customers_confirm {
    return Intl.message(
      'A backup is saved first. Invoices whose customer name has a single spelling are linked to a customer record. Names with several spellings are left for you to confirm later.',
      name: 'link_customers_confirm',
      desc: '',
      args: [],
    );
  }

  /// `Link`
  String get link_customers_action {
    return Intl.message(
      'Link',
      name: 'link_customers_action',
      desc: '',
      args: [],
    );
  }

  /// `Invoices linked`
  String get link_customers_linked {
    return Intl.message(
      'Invoices linked',
      name: 'link_customers_linked',
      desc: '',
      args: [],
    );
  }

  /// `Customers created`
  String get link_customers_created {
    return Intl.message(
      'Customers created',
      name: 'link_customers_created',
      desc: '',
      args: [],
    );
  }

  /// `Existing customers reused`
  String get link_customers_reused {
    return Intl.message(
      'Existing customers reused',
      name: 'link_customers_reused',
      desc: '',
      args: [],
    );
  }

  /// `Customers needing confirmation`
  String get link_customers_need_confirmation {
    return Intl.message(
      'Customers needing confirmation',
      name: 'link_customers_need_confirmation',
      desc: '',
      args: [],
    );
  }

  /// `Invoices without a name`
  String get link_customers_unnamed {
    return Intl.message(
      'Invoices without a name',
      name: 'link_customers_unnamed',
      desc: '',
      args: [],
    );
  }

  /// `Could not link customers`
  String get link_customers_failed {
    return Intl.message(
      'Could not link customers',
      name: 'link_customers_failed',
      desc: '',
      args: [],
    );
  }

  /// `Import to ledger`
  String get ledger_import {
    return Intl.message(
      'Import to ledger',
      name: 'ledger_import',
      desc: '',
      args: [],
    );
  }

  /// `Debug preview: copy invoices into the payment ledger`
  String get ledger_import_desc {
    return Intl.message(
      'Debug preview: copy invoices into the payment ledger',
      name: 'ledger_import_desc',
      desc: '',
      args: [],
    );
  }

  /// `A backup is saved first. Invoices that are ready are copied into the ledger in Egyptian pounds (EGP). Your saved invoices are not changed, and invoices that need a decision are skipped.`
  String get ledger_import_confirm {
    return Intl.message(
      'A backup is saved first. Invoices that are ready are copied into the ledger in Egyptian pounds (EGP). Your saved invoices are not changed, and invoices that need a decision are skipped.',
      name: 'ledger_import_confirm',
      desc: '',
      args: [],
    );
  }

  /// `Ready to import`
  String get ledger_import_ready {
    return Intl.message(
      'Ready to import',
      name: 'ledger_import_ready',
      desc: '',
      args: [],
    );
  }

  /// `Held for a decision`
  String get ledger_import_held {
    return Intl.message(
      'Held for a decision',
      name: 'ledger_import_held',
      desc: '',
      args: [],
    );
  }

  /// `Import`
  String get ledger_import_action {
    return Intl.message(
      'Import',
      name: 'ledger_import_action',
      desc: '',
      args: [],
    );
  }

  /// `Invoices imported`
  String get ledger_import_imported {
    return Intl.message(
      'Invoices imported',
      name: 'ledger_import_imported',
      desc: '',
      args: [],
    );
  }

  /// `Already imported`
  String get ledger_import_already {
    return Intl.message(
      'Already imported',
      name: 'ledger_import_already',
      desc: '',
      args: [],
    );
  }

  /// `Skipped: customer not found`
  String get ledger_import_missing_customer {
    return Intl.message(
      'Skipped: customer not found',
      name: 'ledger_import_missing_customer',
      desc: '',
      args: [],
    );
  }

  /// `Accounts created`
  String get ledger_import_accounts {
    return Intl.message(
      'Accounts created',
      name: 'ledger_import_accounts',
      desc: '',
      args: [],
    );
  }

  /// `No invoices are ready to import. Link customers first, or check the held invoices.`
  String get ledger_import_nothing {
    return Intl.message(
      'No invoices are ready to import. Link customers first, or check the held invoices.',
      name: 'ledger_import_nothing',
      desc: '',
      args: [],
    );
  }

  /// `Could not import to the ledger`
  String get ledger_import_failed {
    return Intl.message(
      'Could not import to the ledger',
      name: 'ledger_import_failed',
      desc: '',
      args: [],
    );
  }

  /// `Sign in`
  String get auth_sign_in {
    return Intl.message('Sign in', name: 'auth_sign_in', desc: '', args: []);
  }

  /// `Continue with Google`
  String get auth_continue_with_google {
    return Intl.message(
      'Continue with Google',
      name: 'auth_continue_with_google',
      desc: '',
      args: [],
    );
  }

  /// `Create account`
  String get auth_sign_up {
    return Intl.message(
      'Create account',
      name: 'auth_sign_up',
      desc: '',
      args: [],
    );
  }

  /// `Email`
  String get auth_email {
    return Intl.message('Email', name: 'auth_email', desc: '', args: []);
  }

  /// `Password`
  String get auth_password {
    return Intl.message('Password', name: 'auth_password', desc: '', args: []);
  }

  /// `Confirm password`
  String get auth_confirm_password {
    return Intl.message(
      'Confirm password',
      name: 'auth_confirm_password',
      desc: '',
      args: [],
    );
  }

  /// `Forgot password?`
  String get auth_forgot_password {
    return Intl.message(
      'Forgot password?',
      name: 'auth_forgot_password',
      desc: '',
      args: [],
    );
  }

  /// `Don't have an account?`
  String get auth_no_account {
    return Intl.message(
      'Don\'t have an account?',
      name: 'auth_no_account',
      desc: '',
      args: [],
    );
  }

  /// `Already have an account?`
  String get auth_have_account {
    return Intl.message(
      'Already have an account?',
      name: 'auth_have_account',
      desc: '',
      args: [],
    );
  }

  /// `Show password`
  String get auth_show_password {
    return Intl.message(
      'Show password',
      name: 'auth_show_password',
      desc: '',
      args: [],
    );
  }

  /// `Hide password`
  String get auth_hide_password {
    return Intl.message(
      'Hide password',
      name: 'auth_hide_password',
      desc: '',
      args: [],
    );
  }

  /// `Reset password`
  String get auth_reset_password_title {
    return Intl.message(
      'Reset password',
      name: 'auth_reset_password_title',
      desc: '',
      args: [],
    );
  }

  /// `Enter your email and we will send you a link to reset your password.`
  String get auth_reset_password_intro {
    return Intl.message(
      'Enter your email and we will send you a link to reset your password.',
      name: 'auth_reset_password_intro',
      desc: '',
      args: [],
    );
  }

  /// `Send reset link`
  String get auth_send_reset_link {
    return Intl.message(
      'Send reset link',
      name: 'auth_send_reset_link',
      desc: '',
      args: [],
    );
  }

  /// `Verify your email`
  String get auth_verify_email_title {
    return Intl.message(
      'Verify your email',
      name: 'auth_verify_email_title',
      desc: '',
      args: [],
    );
  }

  /// `We sent a verification link to the address below. Open it, then come back and tap the button.`
  String get auth_verify_email_intro {
    return Intl.message(
      'We sent a verification link to the address below. Open it, then come back and tap the button.',
      name: 'auth_verify_email_intro',
      desc: '',
      args: [],
    );
  }

  /// `Can't find it? Check your spam folder.`
  String get auth_verify_email_spam_hint {
    return Intl.message(
      'Can\'t find it? Check your spam folder.',
      name: 'auth_verify_email_spam_hint',
      desc: '',
      args: [],
    );
  }

  /// `I've verified my email`
  String get auth_verify_email_done {
    return Intl.message(
      'I\'ve verified my email',
      name: 'auth_verify_email_done',
      desc: '',
      args: [],
    );
  }

  /// `Resend email`
  String get auth_verify_email_resend {
    return Intl.message(
      'Resend email',
      name: 'auth_verify_email_resend',
      desc: '',
      args: [],
    );
  }

  /// `Verification email sent.`
  String get auth_verify_email_sent {
    return Intl.message(
      'Verification email sent.',
      name: 'auth_verify_email_sent',
      desc: '',
      args: [],
    );
  }

  /// `You can resend in a minute.`
  String get auth_verify_email_wait {
    return Intl.message(
      'You can resend in a minute.',
      name: 'auth_verify_email_wait',
      desc: '',
      args: [],
    );
  }

  /// `Your email is not verified yet. Open the link in the email, then try again.`
  String get auth_verify_email_not_yet {
    return Intl.message(
      'Your email is not verified yet. Open the link in the email, then try again.',
      name: 'auth_verify_email_not_yet',
      desc: '',
      args: [],
    );
  }

  /// `Use a different account`
  String get auth_verify_email_use_other {
    return Intl.message(
      'Use a different account',
      name: 'auth_verify_email_use_other',
      desc: '',
      args: [],
    );
  }

  /// `Account`
  String get account_manage_title {
    return Intl.message(
      'Account',
      name: 'account_manage_title',
      desc: '',
      args: [],
    );
  }

  /// `Sign-in method`
  String get account_sign_in_method {
    return Intl.message(
      'Sign-in method',
      name: 'account_sign_in_method',
      desc: '',
      args: [],
    );
  }

  /// `Email and password`
  String get account_method_email {
    return Intl.message(
      'Email and password',
      name: 'account_method_email',
      desc: '',
      args: [],
    );
  }

  /// `Google`
  String get account_method_google {
    return Intl.message(
      'Google',
      name: 'account_method_google',
      desc: '',
      args: [],
    );
  }

  /// `Change password`
  String get account_change_password {
    return Intl.message(
      'Change password',
      name: 'account_change_password',
      desc: '',
      args: [],
    );
  }

  /// `We'll email you a link to reset your password.`
  String get account_change_password_hint {
    return Intl.message(
      'We\'ll email you a link to reset your password.',
      name: 'account_change_password_hint',
      desc: '',
      args: [],
    );
  }

  /// `Your password is managed by Google.`
  String get account_change_password_google {
    return Intl.message(
      'Your password is managed by Google.',
      name: 'account_change_password_google',
      desc: '',
      args: [],
    );
  }

  /// `Delete account`
  String get account_delete {
    return Intl.message(
      'Delete account',
      name: 'account_delete',
      desc: '',
      args: [],
    );
  }

  /// `Delete your account?`
  String get account_delete_title {
    return Intl.message(
      'Delete your account?',
      name: 'account_delete_title',
      desc: '',
      args: [],
    );
  }

  /// `This permanently deletes your Arqamy account and sign-in. Invoices, customers and other data stored on this device are not deleted. This cannot be undone.`
  String get account_delete_body {
    return Intl.message(
      'This permanently deletes your Arqamy account and sign-in. Invoices, customers and other data stored on this device are not deleted. This cannot be undone.',
      name: 'account_delete_body',
      desc: '',
      args: [],
    );
  }

  /// `You will be asked to confirm with Google.`
  String get account_delete_google_note {
    return Intl.message(
      'You will be asked to confirm with Google.',
      name: 'account_delete_google_note',
      desc: '',
      args: [],
    );
  }

  /// `Enter your password to confirm`
  String get account_delete_password_hint {
    return Intl.message(
      'Enter your password to confirm',
      name: 'account_delete_password_hint',
      desc: '',
      args: [],
    );
  }

  /// `Delete permanently`
  String get account_delete_confirm {
    return Intl.message(
      'Delete permanently',
      name: 'account_delete_confirm',
      desc: '',
      args: [],
    );
  }

  /// `If an account exists for this email, a reset link has been sent.`
  String get auth_reset_link_sent {
    return Intl.message(
      'If an account exists for this email, a reset link has been sent.',
      name: 'auth_reset_link_sent',
      desc: '',
      args: [],
    );
  }

  /// `Enter your email`
  String get auth_email_required {
    return Intl.message(
      'Enter your email',
      name: 'auth_email_required',
      desc: '',
      args: [],
    );
  }

  /// `Enter a valid email address`
  String get auth_email_invalid {
    return Intl.message(
      'Enter a valid email address',
      name: 'auth_email_invalid',
      desc: '',
      args: [],
    );
  }

  /// `Enter your password`
  String get auth_password_required {
    return Intl.message(
      'Enter your password',
      name: 'auth_password_required',
      desc: '',
      args: [],
    );
  }

  /// `Use at least {count} characters`
  String auth_password_too_short(int count) {
    return Intl.message(
      'Use at least $count characters',
      name: 'auth_password_too_short',
      desc: '',
      args: [count],
    );
  }

  /// `Confirm your password`
  String get auth_confirm_password_required {
    return Intl.message(
      'Confirm your password',
      name: 'auth_confirm_password_required',
      desc: '',
      args: [],
    );
  }

  /// `Passwords do not match`
  String get auth_passwords_do_not_match {
    return Intl.message(
      'Passwords do not match',
      name: 'auth_passwords_do_not_match',
      desc: '',
      args: [],
    );
  }

  /// `Incorrect email or password`
  String get auth_error_wrong_credentials {
    return Intl.message(
      'Incorrect email or password',
      name: 'auth_error_wrong_credentials',
      desc: '',
      args: [],
    );
  }

  /// `This account has been disabled`
  String get auth_error_user_disabled {
    return Intl.message(
      'This account has been disabled',
      name: 'auth_error_user_disabled',
      desc: '',
      args: [],
    );
  }

  /// `An account with this email already exists`
  String get auth_error_email_in_use {
    return Intl.message(
      'An account with this email already exists',
      name: 'auth_error_email_in_use',
      desc: '',
      args: [],
    );
  }

  /// `This password is too weak`
  String get auth_error_weak_password {
    return Intl.message(
      'This password is too weak',
      name: 'auth_error_weak_password',
      desc: '',
      args: [],
    );
  }

  /// `Too many attempts. Try again later.`
  String get auth_error_too_many_requests {
    return Intl.message(
      'Too many attempts. Try again later.',
      name: 'auth_error_too_many_requests',
      desc: '',
      args: [],
    );
  }

  /// `No internet connection. Check your connection and try again.`
  String get auth_error_network {
    return Intl.message(
      'No internet connection. Check your connection and try again.',
      name: 'auth_error_network',
      desc: '',
      args: [],
    );
  }

  /// `Sign-in is not available right now. Try again later.`
  String get auth_error_service_unavailable {
    return Intl.message(
      'Sign-in is not available right now. Try again later.',
      name: 'auth_error_service_unavailable',
      desc: '',
      args: [],
    );
  }

  /// `Google sign-in was cancelled.`
  String get auth_error_google_sign_in_cancelled {
    return Intl.message(
      'Google sign-in was cancelled.',
      name: 'auth_error_google_sign_in_cancelled',
      desc: '',
      args: [],
    );
  }

  /// `Something went wrong. Please try again.`
  String get auth_error_unknown {
    return Intl.message(
      'Something went wrong. Please try again.',
      name: 'auth_error_unknown',
      desc: '',
      args: [],
    );
  }

  /// `Units`
  String get inventory_total_quantity {
    return Intl.message(
      'Units',
      name: 'inventory_total_quantity',
      desc: '',
      args: [],
    );
  }

  /// `Min`
  String get inventory_minimum {
    return Intl.message('Min', name: 'inventory_minimum', desc: '', args: []);
  }

  /// `Appearance`
  String get appearance {
    return Intl.message('Appearance', name: 'appearance', desc: '', args: []);
  }

  /// `System`
  String get system_mode {
    return Intl.message('System', name: 'system_mode', desc: '', args: []);
  }

  /// `Company info shown on invoice`
  String get company_info_on_invoice {
    return Intl.message(
      'Company info shown on invoice',
      name: 'company_info_on_invoice',
      desc: '',
      args: [],
    );
  }

  /// `Other invoice info`
  String get other_invoice_info {
    return Intl.message(
      'Other invoice info',
      name: 'other_invoice_info',
      desc: '',
      args: [],
    );
  }

  /// `PDF Columns`
  String get pdf_columns {
    return Intl.message('PDF Columns', name: 'pdf_columns', desc: '', args: []);
  }

  /// `Excel Columns`
  String get excel_columns {
    return Intl.message(
      'Excel Columns',
      name: 'excel_columns',
      desc: '',
      args: [],
    );
  }

  /// `Show or hide columns in exported invoices`
  String get column_visibility_description {
    return Intl.message(
      'Show or hide columns in exported invoices',
      name: 'column_visibility_description',
      desc: '',
      args: [],
    );
  }

  /// `Invoice #`
  String get column_serial {
    return Intl.message('Invoice #', name: 'column_serial', desc: '', args: []);
  }

  /// `Date`
  String get column_date {
    return Intl.message('Date', name: 'column_date', desc: '', args: []);
  }

  /// `Time`
  String get column_time {
    return Intl.message('Time', name: 'column_time', desc: '', args: []);
  }

  /// `Customer`
  String get column_customer {
    return Intl.message(
      'Customer',
      name: 'column_customer',
      desc: '',
      args: [],
    );
  }

  /// `Type`
  String get column_type {
    return Intl.message('Type', name: 'column_type', desc: '', args: []);
  }

  /// `Product`
  String get column_product {
    return Intl.message('Product', name: 'column_product', desc: '', args: []);
  }

  /// `Weight`
  String get column_weight {
    return Intl.message('Weight', name: 'column_weight', desc: '', args: []);
  }

  /// `Package weight`
  String get column_package_weight {
    return Intl.message(
      'Package weight',
      name: 'column_package_weight',
      desc: '',
      args: [],
    );
  }

  /// `Package count`
  String get column_package_count {
    return Intl.message(
      'Package count',
      name: 'column_package_count',
      desc: '',
      args: [],
    );
  }

  /// `Net weight`
  String get column_net_weight {
    return Intl.message(
      'Net weight',
      name: 'column_net_weight',
      desc: '',
      args: [],
    );
  }

  /// `Price`
  String get column_price {
    return Intl.message('Price', name: 'column_price', desc: '', args: []);
  }

  /// `Total`
  String get column_total {
    return Intl.message('Total', name: 'column_total', desc: '', args: []);
  }

  /// `Show all`
  String get column_show_all {
    return Intl.message(
      'Show all',
      name: 'column_show_all',
      desc: '',
      args: [],
    );
  }

  /// `Invoices`
  String get invoices {
    return Intl.message('Invoices', name: 'invoices', desc: '', args: []);
  }

  /// `History`
  String get history {
    return Intl.message('History', name: 'history', desc: '', args: []);
  }

  /// `Reports`
  String get reports {
    return Intl.message('Reports', name: 'reports', desc: '', args: []);
  }

  /// `Financial Overview`
  String get reports_overview {
    return Intl.message(
      'Financial Overview',
      name: 'reports_overview',
      desc: '',
      args: [],
    );
  }

  /// `Total Sales`
  String get reports_sales_total {
    return Intl.message(
      'Total Sales',
      name: 'reports_sales_total',
      desc: '',
      args: [],
    );
  }

  /// `Total Purchases`
  String get reports_purchases_total {
    return Intl.message(
      'Total Purchases',
      name: 'reports_purchases_total',
      desc: '',
      args: [],
    );
  }

  /// `Total Storage`
  String get reports_storage_total {
    return Intl.message(
      'Total Storage',
      name: 'reports_storage_total',
      desc: '',
      args: [],
    );
  }

  /// `Collected / Paid`
  String get reports_collected {
    return Intl.message(
      'Collected / Paid',
      name: 'reports_collected',
      desc: '',
      args: [],
    );
  }

  /// `Outstanding Balance`
  String get reports_outstanding {
    return Intl.message(
      'Outstanding Balance',
      name: 'reports_outstanding',
      desc: '',
      args: [],
    );
  }

  /// `Invoices`
  String get reports_invoice_count {
    return Intl.message(
      'Invoices',
      name: 'reports_invoice_count',
      desc: '',
      args: [],
    );
  }

  /// `Top Customers`
  String get reports_top_customers {
    return Intl.message(
      'Top Customers',
      name: 'reports_top_customers',
      desc: '',
      args: [],
    );
  }

  /// `Top Products`
  String get reports_top_products {
    return Intl.message(
      'Top Products',
      name: 'reports_top_products',
      desc: '',
      args: [],
    );
  }

  /// `No invoice data yet`
  String get reports_no_data {
    return Intl.message(
      'No invoice data yet',
      name: 'reports_no_data',
      desc: '',
      args: [],
    );
  }

  /// `All time`
  String get reports_all_time {
    return Intl.message(
      'All time',
      name: 'reports_all_time',
      desc: '',
      args: [],
    );
  }

  /// `This month`
  String get reports_this_month {
    return Intl.message(
      'This month',
      name: 'reports_this_month',
      desc: '',
      args: [],
    );
  }

  /// `Today`
  String get reports_today {
    return Intl.message('Today', name: 'reports_today', desc: '', args: []);
  }

  /// `Search by customer or invoice #`
  String get history_search_hint {
    return Intl.message(
      'Search by customer or invoice #',
      name: 'history_search_hint',
      desc: '',
      args: [],
    );
  }

  /// `No saved invoices yet`
  String get history_empty {
    return Intl.message(
      'No saved invoices yet',
      name: 'history_empty',
      desc: '',
      args: [],
    );
  }

  /// `Expenses`
  String get expenses {
    return Intl.message('Expenses', name: 'expenses', desc: '', args: []);
  }

  /// `Expenses & Petty Cash Log`
  String get expenses_title {
    return Intl.message(
      'Expenses & Petty Cash Log',
      name: 'expenses_title',
      desc: '',
      args: [],
    );
  }

  /// `Track operational and tax expenses`
  String get expenses_subtitle {
    return Intl.message(
      'Track operational and tax expenses',
      name: 'expenses_subtitle',
      desc: '',
      args: [],
    );
  }

  /// `Record Expense`
  String get record_expense {
    return Intl.message(
      'Record Expense',
      name: 'record_expense',
      desc: '',
      args: [],
    );
  }

  /// `New Expense Entry`
  String get new_expense_entry {
    return Intl.message(
      'New Expense Entry',
      name: 'new_expense_entry',
      desc: '',
      args: [],
    );
  }

  /// `Save Expense Entry`
  String get save_expense_entry {
    return Intl.message(
      'Save Expense Entry',
      name: 'save_expense_entry',
      desc: '',
      args: [],
    );
  }

  /// `Today's Expenses`
  String get expenses_today {
    return Intl.message(
      'Today\'s Expenses',
      name: 'expenses_today',
      desc: '',
      args: [],
    );
  }

  /// `Month's Expenses`
  String get expenses_month {
    return Intl.message(
      'Month\'s Expenses',
      name: 'expenses_month',
      desc: '',
      args: [],
    );
  }

  /// `Input VAT (15%)`
  String get expenses_input_vat {
    return Intl.message(
      'Input VAT (15%)',
      name: 'expenses_input_vat',
      desc: '',
      args: [],
    );
  }

  /// `Recoverable on return`
  String get expenses_vat_recoverable {
    return Intl.message(
      'Recoverable on return',
      name: 'expenses_vat_recoverable',
      desc: '',
      args: [],
    );
  }

  /// `recorded entries`
  String get expenses_recorded_ops {
    return Intl.message(
      'recorded entries',
      name: 'expenses_recorded_ops',
      desc: '',
      args: [],
    );
  }

  /// `Search by item, description, or vendor...`
  String get expenses_search_hint {
    return Intl.message(
      'Search by item, description, or vendor...',
      name: 'expenses_search_hint',
      desc: '',
      args: [],
    );
  }

  /// `Operational`
  String get expense_category_operational {
    return Intl.message(
      'Operational',
      name: 'expense_category_operational',
      desc: '',
      args: [],
    );
  }

  /// `Bills & Utilities`
  String get expense_category_utilities {
    return Intl.message(
      'Bills & Utilities',
      name: 'expense_category_utilities',
      desc: '',
      args: [],
    );
  }

  /// `Hospitality & Petty`
  String get expense_category_hospitality {
    return Intl.message(
      'Hospitality & Petty',
      name: 'expense_category_hospitality',
      desc: '',
      args: [],
    );
  }

  /// `Cash`
  String get expense_payment_cash {
    return Intl.message(
      'Cash',
      name: 'expense_payment_cash',
      desc: '',
      args: [],
    );
  }

  /// `Card / POS`
  String get expense_payment_card {
    return Intl.message(
      'Card / POS',
      name: 'expense_payment_card',
      desc: '',
      args: [],
    );
  }

  /// `Bank Transfer`
  String get expense_payment_bank {
    return Intl.message(
      'Bank Transfer',
      name: 'expense_payment_bank',
      desc: '',
      args: [],
    );
  }

  /// `Expense Item / Title *`
  String get expense_item_label {
    return Intl.message(
      'Expense Item / Title *',
      name: 'expense_item_label',
      desc: '',
      args: [],
    );
  }

  /// `e.g. Lighting maintenance, cleaning supplies...`
  String get expense_item_hint {
    return Intl.message(
      'e.g. Lighting maintenance, cleaning supplies...',
      name: 'expense_item_hint',
      desc: '',
      args: [],
    );
  }

  /// `Category`
  String get expense_category_label {
    return Intl.message(
      'Category',
      name: 'expense_category_label',
      desc: '',
      args: [],
    );
  }

  /// `Amount *`
  String get expense_amount_label {
    return Intl.message(
      'Amount *',
      name: 'expense_amount_label',
      desc: '',
      args: [],
    );
  }

  /// `Payment Method`
  String get expense_payment_label {
    return Intl.message(
      'Payment Method',
      name: 'expense_payment_label',
      desc: '',
      args: [],
    );
  }

  /// `Vendor / Payee`
  String get expense_vendor_label {
    return Intl.message(
      'Vendor / Payee',
      name: 'expense_vendor_label',
      desc: '',
      args: [],
    );
  }

  /// `Vendor or store name...`
  String get expense_vendor_hint {
    return Intl.message(
      'Vendor or store name...',
      name: 'expense_vendor_hint',
      desc: '',
      args: [],
    );
  }

  /// `Includes 15% VAT (Tax invoice)`
  String get expense_vat_checkbox {
    return Intl.message(
      'Includes 15% VAT (Tax invoice)',
      name: 'expense_vat_checkbox',
      desc: '',
      args: [],
    );
  }

  /// `Tax Recovery`
  String get expense_tax_recovery_badge {
    return Intl.message(
      'Tax Recovery',
      name: 'expense_tax_recovery_badge',
      desc: '',
      args: [],
    );
  }

  /// `Includes 15% VAT`
  String get expense_vat_included_badge {
    return Intl.message(
      'Includes 15% VAT',
      name: 'expense_vat_included_badge',
      desc: '',
      args: [],
    );
  }

  /// `Petty Cash`
  String get expense_petty_cash_badge {
    return Intl.message(
      'Petty Cash',
      name: 'expense_petty_cash_badge',
      desc: '',
      args: [],
    );
  }

  /// `No expenses recorded yet`
  String get expenses_empty {
    return Intl.message(
      'No expenses recorded yet',
      name: 'expenses_empty',
      desc: '',
      args: [],
    );
  }

  /// `Please enter the expense title`
  String get expense_title_required {
    return Intl.message(
      'Please enter the expense title',
      name: 'expense_title_required',
      desc: '',
      args: [],
    );
  }

  /// `Please enter a valid amount`
  String get expense_amount_required {
    return Intl.message(
      'Please enter a valid amount',
      name: 'expense_amount_required',
      desc: '',
      args: [],
    );
  }

  /// `Expense recorded successfully`
  String get expense_saved {
    return Intl.message(
      'Expense recorded successfully',
      name: 'expense_saved',
      desc: '',
      args: [],
    );
  }

  /// `Expense deleted`
  String get expense_deleted {
    return Intl.message(
      'Expense deleted',
      name: 'expense_deleted',
      desc: '',
      args: [],
    );
  }

  /// `Delete this expense entry?`
  String get expense_delete_confirm {
    return Intl.message(
      'Delete this expense entry?',
      name: 'expense_delete_confirm',
      desc: '',
      args: [],
    );
  }

  /// `Today`
  String get today {
    return Intl.message('Today', name: 'today', desc: '', args: []);
  }

  /// `Yesterday`
  String get yesterday {
    return Intl.message('Yesterday', name: 'yesterday', desc: '', args: []);
  }

  /// `Print`
  String get print {
    return Intl.message('Print', name: 'print', desc: '', args: []);
  }

  /// `Print invoice`
  String get print_invoice {
    return Intl.message(
      'Print invoice',
      name: 'print_invoice',
      desc: '',
      args: [],
    );
  }

  /// `Print settings`
  String get print_settings {
    return Intl.message(
      'Print settings',
      name: 'print_settings',
      desc: '',
      args: [],
    );
  }

  /// `Network printer, paper, and print options`
  String get print_settings_desc {
    return Intl.message(
      'Network printer, paper, and print options',
      name: 'print_settings_desc',
      desc: '',
      args: [],
    );
  }

  /// `Network printer`
  String get network_printer {
    return Intl.message(
      'Network printer',
      name: 'network_printer',
      desc: '',
      args: [],
    );
  }

  /// `Protocol`
  String get printer_protocol {
    return Intl.message(
      'Protocol',
      name: 'printer_protocol',
      desc: '',
      args: [],
    );
  }

  /// `Printer IP or host`
  String get printer_host {
    return Intl.message(
      'Printer IP or host',
      name: 'printer_host',
      desc: '',
      args: [],
    );
  }

  /// `Enter an IP address, host name, or a full ipp:// address.`
  String get printer_host_help {
    return Intl.message(
      'Enter an IP address, host name, or a full ipp:// address.',
      name: 'printer_host_help',
      desc: '',
      args: [],
    );
  }

  /// `Port`
  String get printer_port {
    return Intl.message('Port', name: 'printer_port', desc: '', args: []);
  }

  /// `Printer path`
  String get printer_path {
    return Intl.message(
      'Printer path',
      name: 'printer_path',
      desc: '',
      args: [],
    );
  }

  /// `Usually /ipp/print. Ignored when the host is a full URL.`
  String get printer_path_help {
    return Intl.message(
      'Usually /ipp/print. Ignored when the host is a full URL.',
      name: 'printer_path_help',
      desc: '',
      args: [],
    );
  }

  /// `Print directly to the network printer`
  String get printer_direct {
    return Intl.message(
      'Print directly to the network printer',
      name: 'printer_direct',
      desc: '',
      args: [],
    );
  }

  /// `When supported, sends the PDF straight to the address above. Otherwise the system print dialog opens.`
  String get printer_direct_desc {
    return Intl.message(
      'When supported, sends the PDF straight to the address above. Otherwise the system print dialog opens.',
      name: 'printer_direct_desc',
      desc: '',
      args: [],
    );
  }

  /// `Print directly with send button`
  String get printer_print_on_send {
    return Intl.message(
      'Print directly with send button',
      name: 'printer_print_on_send',
      desc: '',
      args: [],
    );
  }

  /// `Automatically print the invoice after it is sent.`
  String get printer_print_on_send_desc {
    return Intl.message(
      'Automatically print the invoice after it is sent.',
      name: 'printer_print_on_send_desc',
      desc: '',
      args: [],
    );
  }

  /// `Printer address`
  String get printer_address {
    return Intl.message(
      'Printer address',
      name: 'printer_address',
      desc: '',
      args: [],
    );
  }

  /// `Test connection`
  String get print_test_connection {
    return Intl.message(
      'Test connection',
      name: 'print_test_connection',
      desc: '',
      args: [],
    );
  }

  /// `Printer is reachable`
  String get print_connection_ok {
    return Intl.message(
      'Printer is reachable',
      name: 'print_connection_ok',
      desc: '',
      args: [],
    );
  }

  /// `Could not reach the printer`
  String get print_connection_failed {
    return Intl.message(
      'Could not reach the printer',
      name: 'print_connection_failed',
      desc: '',
      args: [],
    );
  }

  /// `Find printers`
  String get print_find_printers {
    return Intl.message(
      'Find printers',
      name: 'print_find_printers',
      desc: '',
      args: [],
    );
  }

  /// `No printers found`
  String get print_no_printers {
    return Intl.message(
      'No printers found',
      name: 'print_no_printers',
      desc: '',
      args: [],
    );
  }

  /// `Choose a printer`
  String get print_choose_printer {
    return Intl.message(
      'Choose a printer',
      name: 'print_choose_printer',
      desc: '',
      args: [],
    );
  }

  /// `Print settings saved`
  String get print_settings_saved {
    return Intl.message(
      'Print settings saved',
      name: 'print_settings_saved',
      desc: '',
      args: [],
    );
  }

  /// `The invoice was saved, but printing failed`
  String get print_invoice_failed {
    return Intl.message(
      'The invoice was saved, but printing failed',
      name: 'print_invoice_failed',
      desc: '',
      args: [],
    );
  }

  /// `Invoice sent to the printer`
  String get invoice_printed_successfully {
    return Intl.message(
      'Invoice sent to the printer',
      name: 'invoice_printed_successfully',
      desc: '',
      args: [],
    );
  }

  /// `Printing cancelled`
  String get print_cancelled {
    return Intl.message(
      'Printing cancelled',
      name: 'print_cancelled',
      desc: '',
      args: [],
    );
  }

  /// `Reset print settings`
  String get reset_print_settings {
    return Intl.message(
      'Reset print settings',
      name: 'reset_print_settings',
      desc: '',
      args: [],
    );
  }

  /// `Enter the printer IP address or host name`
  String get enter_printer_host {
    return Intl.message(
      'Enter the printer IP address or host name',
      name: 'enter_printer_host',
      desc: '',
      args: [],
    );
  }

  /// `Enter a valid IP address, host name, or printer URL`
  String get invalid_printer_host {
    return Intl.message(
      'Enter a valid IP address, host name, or printer URL',
      name: 'invalid_printer_host',
      desc: '',
      args: [],
    );
  }

  /// `Enter a port between 1 and 65535`
  String get invalid_printer_port {
    return Intl.message(
      'Enter a port between 1 and 65535',
      name: 'invalid_printer_port',
      desc: '',
      args: [],
    );
  }

  /// `Enter the printer path`
  String get enter_printer_path {
    return Intl.message(
      'Enter the printer path',
      name: 'enter_printer_path',
      desc: '',
      args: [],
    );
  }

  /// `The printer path must start with /`
  String get invalid_printer_path {
    return Intl.message(
      'The printer path must start with /',
      name: 'invalid_printer_path',
      desc: '',
      args: [],
    );
  }

  /// `Enter 1 to 99 copies`
  String get invalid_print_copies {
    return Intl.message(
      'Enter 1 to 99 copies',
      name: 'invalid_print_copies',
      desc: '',
      args: [],
    );
  }

  /// `Paper size`
  String get paper_size {
    return Intl.message('Paper size', name: 'paper_size', desc: '', args: []);
  }

  /// `Orientation`
  String get orientation {
    return Intl.message('Orientation', name: 'orientation', desc: '', args: []);
  }

  /// `Portrait`
  String get portrait {
    return Intl.message('Portrait', name: 'portrait', desc: '', args: []);
  }

  /// `Landscape`
  String get landscape {
    return Intl.message('Landscape', name: 'landscape', desc: '', args: []);
  }

  /// `Copies`
  String get copies {
    return Intl.message('Copies', name: 'copies', desc: '', args: []);
  }

  /// `Print options`
  String get print_options {
    return Intl.message(
      'Print options',
      name: 'print_options',
      desc: '',
      args: [],
    );
  }

  /// `Without direct printing, the system print dialog opens so you can pick the network printer.`
  String get system_print_dialog_note {
    return Intl.message(
      'Without direct printing, the system print dialog opens so you can pick the network printer.',
      name: 'system_print_dialog_note',
      desc: '',
      args: [],
    );
  }
}

class AppLocalizationDelegate extends LocalizationsDelegate<S> {
  const AppLocalizationDelegate();

  List<Locale> get supportedLocales {
    return const <Locale>[
      Locale.fromSubtags(languageCode: 'en'),
      Locale.fromSubtags(languageCode: 'ar'),
    ];
  }

  @override
  bool isSupported(Locale locale) => _isSupported(locale);
  @override
  Future<S> load(Locale locale) => S.load(locale);
  @override
  bool shouldReload(AppLocalizationDelegate old) => false;

  bool _isSupported(Locale locale) {
    for (var supportedLocale in supportedLocales) {
      if (supportedLocale.languageCode == locale.languageCode) {
        return true;
      }
    }
    return false;
  }
}
