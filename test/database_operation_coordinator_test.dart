import 'dart:async';

import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DatabaseOperationCoordinator', () {
    test('waits for admitted operations before recovery continues', () async {
      final coordinator = DatabaseOperationCoordinator();
      final operationStarted = Completer<void>();
      final finishOperation = Completer<void>();

      final operation = coordinator.run(() async {
        operationStarted.complete();
        await finishOperation.future;
        return 'finished';
      });
      await operationStarted.future;

      var recoveryCompleted = false;
      final recovery = coordinator.beginRecovery().then((_) {
        recoveryCompleted = true;
      });

      expect(coordinator.state, DatabaseSessionState.recovering);
      expect(coordinator.activeOperations, 1);
      expect(recoveryCompleted, isFalse);

      finishOperation.complete();
      expect(await operation, 'finished');
      await recovery;

      expect(recoveryCompleted, isTrue);
      expect(coordinator.activeOperations, 0);
    });

    test(
      'allows nested admitted work to finish after recovery begins',
      () async {
        final coordinator = DatabaseOperationCoordinator();
        final started = Completer<void>();
        final release = Completer<void>();

        final operation = coordinator.run(() async {
          started.complete();
          await release.future;
          return coordinator.run(() async => 'nested result');
        });

        await started.future;
        final recovery = coordinator.beginRecovery();
        release.complete();

        await expectLater(operation, completion('nested result'));
        await recovery;
        expect(coordinator.activeOperations, 0);
      },
    );

    test('rejects new operations as soon as recovery starts', () async {
      final coordinator = DatabaseOperationCoordinator();

      await coordinator.beginRecovery();

      await expectLater(
        coordinator.run(() async => 'not allowed'),
        throwsA(isA<StateError>()),
      );
    });

    test(
      'allows operations again after a successful recovery transition',
      () async {
        final coordinator = DatabaseOperationCoordinator();

        await coordinator.beginRecovery();
        coordinator.markReady();

        expect(coordinator.state, DatabaseSessionState.ready);
        expect(await coordinator.run(() async => 42), 42);
      },
    );

    test('rejects invalid state transitions', () async {
      final coordinator = DatabaseOperationCoordinator();

      expect(() => coordinator.markReady(), throwsStateError);
      expect(() => coordinator.markFailed(), returnsNormally);
      expect(() => coordinator.beginRecovery(), throwsStateError);
      await expectLater(
        coordinator.run(() async => 1),
        throwsA(isA<StateError>()),
      );
    });

    test('does not allow failure while an operation is active', () async {
      final coordinator = DatabaseOperationCoordinator();
      final finishOperation = Completer<void>();

      final operation = coordinator.run(() async {
        await finishOperation.future;
      });

      expect(() => coordinator.markFailed(), throwsStateError);

      finishOperation.complete();
      await operation;
      coordinator.markFailed();

      expect(coordinator.state, DatabaseSessionState.failed);
    });

    test('closed sessions permanently reject new operations', () async {
      final coordinator = DatabaseOperationCoordinator();

      await coordinator.beginRecovery();
      coordinator.markClosed();

      expect(coordinator.state, DatabaseSessionState.closed);
      await expectLater(
        coordinator.run(() async => null),
        throwsA(isA<StateError>()),
      );
    });
  });
}
