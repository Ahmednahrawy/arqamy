import 'dart:async';

/// Coordinates database work with application-level recovery.
///
/// Operations started while the session is ready are allowed to finish.
/// Once recovery begins, new operations are rejected and recovery waits for
/// every operation already in flight to complete.
class DatabaseOperationCoordinator {
  static final Object _operationLeaseZoneKey = Object();

  DatabaseSessionState _state = DatabaseSessionState.ready;
  int _activeOperations = 0;
  Completer<void>? _drained;

  DatabaseSessionState get state => _state;
  int get activeOperations => _activeOperations;
  bool get isAcceptingOperations => _state == DatabaseSessionState.ready;
  bool get hasCurrentOperationLease =>
      identical(Zone.current[_operationLeaseZoneKey], this);

  Future<T> run<T>(Future<T> Function() operation) async {
    // A nested operation is part of the already-admitted outer operation.
    // It must be allowed to finish even if recovery starts in the meantime.
    if (identical(Zone.current[_operationLeaseZoneKey], this)) {
      return operation();
    }

    if (!isAcceptingOperations) {
      throw StateError(
        'Database operations are unavailable while the session is '
        '${_state.name}.',
      );
    }

    _activeOperations++;
    try {
      return await runZoned<Future<T>>(
        operation,
        zoneValues: {_operationLeaseZoneKey: this},
      );
    } finally {
      _activeOperations--;
      if (_activeOperations == 0 && _drained != null) {
        _drained!.complete();
        _drained = null;
      }
    }
  }

  /// Stops admitting work and completes after all admitted work has drained.
  Future<void> beginRecovery() async {
    if (_state != DatabaseSessionState.ready) {
      throw StateError(
        'Cannot begin recovery while the session is ${_state.name}.',
      );
    }

    _state = DatabaseSessionState.recovering;
    if (_activeOperations == 0) return;

    _drained = Completer<void>();
    await _drained!.future;
  }

  /// Reopens the operation gate after the owner has published a valid session.
  void markReady() {
    if (_state != DatabaseSessionState.recovering) {
      throw StateError('Only a recovering database session can become ready.');
    }
    if (_activeOperations != 0) {
      throw StateError(
        'Cannot mark the database ready while operations remain.',
      );
    }
    _state = DatabaseSessionState.ready;
  }

  /// Permanently rejects new operations after unrecoverable shutdown.
  void markFailed() {
    if (_activeOperations != 0) {
      throw StateError(
        'Cannot fail the database session while operations remain.',
      );
    }
    _state = DatabaseSessionState.failed;
  }

  /// Permanently closes the operation gate after orderly shutdown.
  void markClosed() {
    if (_activeOperations != 0) {
      throw StateError(
        'Cannot close the database session while operations remain.',
      );
    }
    _state = DatabaseSessionState.closed;
  }
}

enum DatabaseSessionState { ready, recovering, failed, closed }
