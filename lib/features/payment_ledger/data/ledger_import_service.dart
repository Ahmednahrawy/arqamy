import 'package:arqamy/core/services/invoice_backup_service.dart';
import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/features/payment_ledger/data/ledger_foundation.dart';
import 'package:arqamy/features/payment_ledger/data/ledger_import_executor.dart';
import 'package:arqamy/features/payment_ledger/data/ledger_import_planner.dart';

/// Connects the import planner and executor to the app's saved invoices.
class LedgerImportService {
  const LedgerImportService._();

  /// Confirmed by the owner for every existing invoice (Decision 38).
  static const currency = LedgerCurrency(
    code: 'EGP',
    minorUnitScale: 2,
    displayName: 'Egyptian pound',
  );

  /// Reads the saved invoices and proposes an import. Writes nothing.
  static Future<LedgerImportPlan> preview(DatabaseSessionHost host) {
    return host.coordinator.run(() async {
      final provider = host.session.invoiceProvider;
      await provider.loadInvoices();
      return LedgerImportPlanner(currency: currency).plan(provider.invoices);
    });
  }

  /// Writes [plan] into the active session after creating the invoice backup.
  static Future<LedgerImportResult> run(
    DatabaseSessionHost host,
    LedgerImportPlan plan,
  ) {
    return host.coordinator.run(() async {
      final session = host.session;
      return LedgerImportExecutor(
        session.database,
        backup: () async {
          await InvoiceBackupService.saveLocalBackup(session.invoiceProvider);
        },
      ).execute(plan);
    });
  }
}
