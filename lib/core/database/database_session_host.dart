import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:arqamy/features/orderscreen/data/repositories/invoice_repository.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart' as model;
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

/// Owns the active operational database and every service bound to it.
///
/// A future restore can replace [session] as one unit instead of leaving
/// repositories or widgets attached to a closed database connection.
class DatabaseSessionHost extends ChangeNotifier {
  DatabaseSessionHost._({
    required this.databasePath,
    required DatabaseSession session,
    required this.coordinator,
  }) : _session = session;

  final String databasePath;
  final DatabaseOperationCoordinator coordinator;
  final DatabaseSession _session;
  final int _generation = 0;
  bool _closed = false;

  DatabaseSession get session => _session;
  int get generation => _generation;
  DatabaseSessionState get state => coordinator.state;

  static Future<DatabaseSessionHost> open({
    required String databasePath,
    String currencyCode = 'EGP',
  }) async {
    final coordinator = DatabaseOperationCoordinator();
    final database = await AppDatabase.open(path: databasePath);
    try {
      await database.ensureInitialCurrency();
      final session = _createSession(
        database: database,
        databasePath: databasePath,
        currencyCode: currencyCode,
        coordinator: coordinator,
      );
      return DatabaseSessionHost._(
        databasePath: databasePath,
        session: session,
        coordinator: coordinator,
      );
    } catch (_) {
      await database.close();
      rethrow;
    }
  }

  static DatabaseSession _createSession({
    required AppDatabase database,
    required String databasePath,
    required String currencyCode,
    required DatabaseOperationCoordinator coordinator,
  }) {
    final repository = CoordinatedInvoiceRepository(
      DriftInvoiceRepository(database, currencyCode: currencyCode),
      coordinator: coordinator,
    );
    final invoiceProvider = InvoiceProvider.withRepository(repository);
    final backupService = FullDatabaseBackupService(
      database: database,
      sourceDatabasePath: databasePath,
    );
    return DatabaseSession(
      database: database,
      invoiceRepository: repository,
      invoiceProvider: invoiceProvider,
      backupService: backupService,
    );
  }

  /// Closes the owned session after all admitted database operations drain.
  Future<void> close() async {
    if (_closed) return;
    await coordinator.beginRecovery();
    try {
      _session.invoiceProvider.dispose();
      await _session.database.close();
      coordinator.markClosed();
      _closed = true;
    } catch (_) {
      coordinator.markFailed();
      rethrow;
    }
  }
}

/// Serializes invoice repository operations against session recovery.
class CoordinatedInvoiceRepository implements InvoiceRepository {
  CoordinatedInvoiceRepository(this._delegate, {required this.coordinator});

  final InvoiceRepository _delegate;
  final DatabaseOperationCoordinator coordinator;

  @override
  Future<List<model.Invoice>> getAll() => coordinator.run(_delegate.getAll);

  @override
  Future<model.Invoice?> getById(String invoiceId) =>
      coordinator.run(() => _delegate.getById(invoiceId));

  @override
  Future<void> insert(model.Invoice invoice) =>
      coordinator.run(() => _delegate.insert(invoice));

  @override
  Future<void> update(model.Invoice invoice) =>
      coordinator.run(() => _delegate.update(invoice));

  @override
  Future<void> upsertAll(List<model.Invoice> invoices) =>
      coordinator.run(() => _delegate.upsertAll(invoices));

  @override
  Future<void> delete(String invoiceId) =>
      coordinator.run(() => _delegate.delete(invoiceId));

  @override
  Future<int> assignCustomerIds(Map<String, String> customerIdByInvoiceId) =>
      coordinator.run(() => _delegate.assignCustomerIds(customerIdByInvoiceId));
}

/// All runtime dependencies that must be replaced together on recovery.
class DatabaseSession {
  const DatabaseSession({
    required this.database,
    required this.invoiceRepository,
    required this.invoiceProvider,
    required this.backupService,
  });

  final AppDatabase database;
  final InvoiceRepository invoiceRepository;
  final InvoiceProvider invoiceProvider;
  final FullDatabaseBackupService backupService;
}

/// Rebinds database-dependent providers whenever the host publishes a new
/// session generation. The host remains the sole owner of session lifecycle.
class DatabaseSessionScope extends StatelessWidget {
  const DatabaseSessionScope({
    super.key,
    required this.host,
    required this.child,
  });

  final DatabaseSessionHost host;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final session = host.session;
        return Provider<DatabaseSessionHost>.value(
          value: host,
          child: Provider<AppDatabase>.value(
            value: session.database,
            child: Provider<InvoiceRepository>.value(
              value: session.invoiceRepository,
              child: ChangeNotifierProvider<InvoiceProvider>.value(
                value: session.invoiceProvider,
                child: Provider<FullDatabaseBackupService>.value(
                  value: session.backupService,
                  child: KeyedSubtree(
                    key: ValueKey<int>(host.generation),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
