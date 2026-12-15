import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:arqamy/features/orderscreen/data/repositories/invoice_repository.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart' as model;
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

typedef DatabaseSessionOpener = Future<AppDatabase> Function(String path);
typedef DatabaseSessionInitializer =
    Future<void> Function(AppDatabase database);

/// Owns the active operational database and every service bound to it.
class DatabaseSessionHost extends ChangeNotifier {
  DatabaseSessionHost._({
    required String databasePath,
    required DatabaseSession session,
    required this.coordinator,
    required DatabaseSessionOpener databaseOpener,
    required DatabaseSessionInitializer sessionInitializer,
    required String currencyCode,
  }) : _currencyCode = currencyCode,
       _databasePath = databasePath,
       _session = session,
       _databaseOpener = databaseOpener,
       _sessionInitializer = sessionInitializer;

  String _databasePath;
  final String _currencyCode;
  String get databasePath => _databasePath;

  final DatabaseOperationCoordinator coordinator;
  final DatabaseSessionOpener _databaseOpener;
  final DatabaseSessionInitializer _sessionInitializer;
  DatabaseSession? _session;
  int _generation = 0;
  bool _closed = false;

  DatabaseSession get session {
    final current = _session;
    if (current == null ||
        (state != DatabaseSessionState.ready &&
            !coordinator.hasCurrentOperationLease)) {
      throw StateError('No usable database session is currently available.');
    }
    return current;
  }

  int get generation => _generation;
  DatabaseSessionState get state => coordinator.state;

  static Future<DatabaseSessionHost> open({
    required String databasePath,
    String currencyCode = 'EGP',
    DatabaseSessionOpener? databaseOpener,
    DatabaseSessionInitializer? sessionInitializer,
  }) async {
    final opener = databaseOpener ?? _openDatabase;
    final initializer = sessionInitializer ?? _initializeDatabase;
    final coordinator = DatabaseOperationCoordinator();
    final database = await opener(databasePath);
    try {
      await initializer(database);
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
        databaseOpener: opener,
        sessionInitializer: initializer,
        currencyCode: currencyCode,
      );
    } catch (_) {
      await database.close();
      rethrow;
    }
  }

  static Future<AppDatabase> _openDatabase(String path) =>
      AppDatabase.open(path: path);

  static Future<void> _initializeDatabase(AppDatabase database) =>
      database.ensureInitialCurrency();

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

  /// Replaces the complete session after draining admitted database work.
  ///
  /// This controls in-memory session replacement only; it does not replace or
  /// restore database files. The target database must already be in place.
  Future<void> replaceSession({String? databasePath}) async {
    if (_closed) {
      throw StateError('A closed database session host cannot be reopened.');
    }

    final targetPath = databasePath ?? _databasePath;
    await coordinator.beginRecovery();

    try {
      final previous = _session;
      _session = null;
      if (previous != null) {
        previous.invoiceProvider.dispose();
        await previous.database.close();
      }

      final replacementSession = await buildRecoverySession(
        databasePath: targetPath,
      );
      publishRecoverySession(
        replacementSession,
        databasePath: targetPath,
      );
    } catch (_) {
      _session = null;
      if (coordinator.state == DatabaseSessionState.recovering) {
        coordinator.markFailed();
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Opens and initializes a session without making it visible to the app.
  ///
  /// This is available only after the active session has been detached and
  /// while the coordinator remains in recovery mode. A failed attempt leaves
  /// the coordinator recovering so a restore owner can try another database.
  Future<DatabaseSession> buildRecoverySession({
    String? databasePath,
  }) async {
    if (coordinator.state != DatabaseSessionState.recovering ||
        _session != null) {
      throw StateError(
        'A recovery session can only be built while the host is recovering '
        'and has no published session.',
      );
    }

    final targetPath = databasePath ?? _databasePath;
    AppDatabase? database;
    try {
      database = await _databaseOpener(targetPath);
      await _sessionInitializer(database);
      final session = _createSession(
        database: database,
        databasePath: targetPath,
        currencyCode: _currencyCode,
        coordinator: coordinator,
      );
      _pendingRecoverySessions.add(session);
      return session;
    } catch (_) {
      if (database != null) {
        try {
          await database.close();
        } catch (_) {
          // Preserve the original open or initialization failure.
        }
      }
      rethrow;
    }
  }

  final Set<DatabaseSession> _pendingRecoverySessions = {};

  /// Publishes a successfully built recovery session and reopens the gate.
  ///
  /// Only sessions created by [buildRecoverySession] can be published.
  void publishRecoverySession(
    DatabaseSession session, {
    String? databasePath,
  }) {
    if (coordinator.state != DatabaseSessionState.recovering ||
        _session != null ||
        !_pendingRecoverySessions.remove(session)) {
      throw StateError('The recovery session is not eligible for publication.');
    }

    _session = session;
    _databasePath = databasePath ?? _databasePath;
    _generation++;
    coordinator.markReady();
    notifyListeners();
  }

  /// Disposes a recovery session that failed validation or initialization.
  Future<void> discardRecoverySession(DatabaseSession session) async {
    if (!_pendingRecoverySessions.remove(session)) {
      throw StateError('The session is not an unpublished recovery session.');
    }
    session.invoiceProvider.dispose();
    await session.database.close();
  }

  /// Enters recovery and returns the current session for a controlled restore.
  ///
  /// The returned session remains usable by the restore owner for the safety
  /// backup while new application operations are blocked.
  Future<DatabaseSession> beginRestoreRecovery() async {
    if (_closed) {
      throw StateError('A closed database session host cannot be restored.');
    }
    final current = _session;
    if (current == null) {
      throw StateError('No active database session is available for restore.');
    }
    await coordinator.beginRecovery();
    notifyListeners();
    return current;
  }

  /// Detaches and closes the active session while the coordinator is recovering.
  ///
  /// The coordinator deliberately remains in recovering state. A later restore
  /// stage must publish a validated replacement session or mark recovery failed.
  Future<void> closeSessionForRestore() async {
    if (coordinator.state != DatabaseSessionState.recovering) {
      throw StateError('The database session is not in recovery mode.');
    }
    final current = _session;
    if (current == null) {
      throw StateError('The database session has already been detached.');
    }

    _session = null;
    try {
      current.invoiceProvider.dispose();
      await current.database.close();
    } catch (_) {
      coordinator.markFailed();
      notifyListeners();
      rethrow;
    }
    notifyListeners();
  }

  /// Cancels recovery before the active session has been detached.
  void cancelRestoreRecovery() {
    if (coordinator.state != DatabaseSessionState.recovering ||
        _session == null) {
      throw StateError(
        'Restore recovery cannot be cancelled after the session is detached.',
      );
    }
    coordinator.markReady();
    notifyListeners();
  }

  /// Blocks the host after a restore preparation failure that cannot safely
  /// return to normal operation.
  void failRestoreRecovery() {
    if (coordinator.state != DatabaseSessionState.recovering) {
      throw StateError('The database session is not in recovery mode.');
    }
    coordinator.markFailed();
    notifyListeners();
  }

  /// Closes the owned session after all admitted database operations drain.
  Future<void> close() async {
    if (_closed) return;
    await coordinator.beginRecovery();
    try {
      final current = _session;
      _session = null;
      current?.invoiceProvider.dispose();
      await current?.database.close();
      coordinator.markClosed();
      _closed = true;
      notifyListeners();
    } catch (_) {
      coordinator.markFailed();
      notifyListeners();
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
        if (host.state != DatabaseSessionState.ready) {
          return const SizedBox.shrink();
        }
        final session = host.session;
        return ChangeNotifierProvider<DatabaseSessionHost>.value(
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
