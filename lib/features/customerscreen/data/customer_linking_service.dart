import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/core/services/invoice_backup_service.dart';
import 'package:arqamy/features/customerscreen/data/customer_linker.dart';
import 'package:arqamy/features/customerscreen/data/customer_registry.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Runs customer linking against the application's active database session.
class CustomerLinkingService {
  const CustomerLinkingService._();

  static Future<String> ledgerDatabasePath() async {
    final directory = await getApplicationDocumentsDirectory();
    return p.join(directory.path, 'ledger', 'arqamy_ledger.sqlite');
  }

  static Future<CustomerLinkResult> linkCustomers(
    DatabaseSessionHost host,
  ) {
    return host.coordinator.run(() async {
      final session = host.session;
      final provider = session.invoiceProvider;
      final linker = CustomerLinker(
        provider: provider,
        registry: CustomerRegistry(session.database),
        backup: () async {
          await InvoiceBackupService.saveLocalBackup(provider);
        },
      );
      return linker.linkAutomaticMatches();
    });
  }
}