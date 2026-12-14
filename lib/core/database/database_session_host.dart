import 'dart:io';

import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:arqamy/features/orderscreen/data/repositories/invoice_repository.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

/// Owns the active operational database and every service bound to it.
///
/// A future restore can replace [session] as one unit instead of leaving
/// repositories or widgets attached to a closed database connection.
class DatabaseSessionHost extends ChangeNotifier {
  DatabaseSessionHost._({
    required String databasePath,
    required DatabaseSession session,
    DatabaseOperationCoordinator? coordinator,
  }) : databasePath = databasePath,
       _session = session,
       coordinator = coordinator ?? DatabaseOperationCoordinator();

  final String databasePath;
  final DatabaseOperationCoordinator coordinator;
  DatabaseSession _session;
  int _generation = 0;
  bool _disposed = false;

  DatabaseSession get session => _session;
  int get generation => _generation;
  DatabaseSessionState get state => coordinator.state;

  static Future<DatabaseSessionHost> open({
    required String databasePath,
    String currencyCode = 'EGP',
  }) async {
    final database = await AppDatabase.open(path: databasePath);
    try {
      await database.ensureInitialCurrency();
      final session = _createSession(
        database: database,
        databasePath: databasePath,
        currencyCode: currencyCode,
      );
      return DatabaseSessionHost._(
        databasePath: databasePath,
        session: session,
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
  }) {
    final repository = DriftInvoiceRepository(
      database,
      currencyCode: currencyCode,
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
    if (_disposed) return;
    await coordinator.beginRecovery();
    try {
      _session.invoiceProvider.dispose();
      await _session.database.close();
      coordinator.markClosed();
      _disposed = true;
    } catch (_) {
      coordinator.markFailed();
      rethrow;
    }
  }

  @override
  void dispose() {
    // Async database shutdown must be explicit through close().
    _disposed = true;
    super.dispose();
  }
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
