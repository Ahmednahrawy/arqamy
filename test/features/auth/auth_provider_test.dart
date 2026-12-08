import 'dart:async';

import 'package:arqamy/features/auth/domain/auth_failure.dart';
import 'package:arqamy/features/auth/domain/auth_user.dart';
import 'package:arqamy/features/auth/providers/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_auth_repository.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

/// Signs up fine but cannot send the verification email.
class _VerificationFailsRepository extends FakeAuthRepository {
  @override
  Future<void> sendEmailVerification() async {
    throw const AuthException(AuthFailureCode.networkUnavailable);
  }
}

/// Reports a failure instead of a sign-in state.
class _FailingStateRepository extends FakeAuthRepository {
  @override
  Stream<AuthUser?> authStateChanges() =>
      Stream<AuthUser?>.error(StateError('boom'));
}

/// Records the email it receives, then behaves like the fake.
class _RecordingRepository extends FakeAuthRepository {
  String? lastSignInEmail;

  @override
  Future<AuthUser> signIn({required String email, required String password}) {
    lastSignInEmail = email;
    return super.signIn(email: email, password: password);
  }
}

/// Holds every sign-in open until [gate] completes.
class _GatedRepository extends FakeAuthRepository {
  final Completer<void> gate = Completer<void>();
  int signInCalls = 0;

  @override
  Future<AuthUser> signIn({
    required String email,
    required String password,
  }) async {
    signInCalls++;
    await gate.future;
    return super.signIn(email: email, password: password);
  }
}

/// Fails with an error that is not an [AuthException].
class _ThrowingRepository extends FakeAuthRepository {
  @override
  Future<AuthUser> signIn({
    required String email,
    required String password,
  }) async {
    throw StateError('boom');
  }
}

void main() {
  late FakeAuthRepository repository;
  late AuthProvider provider;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repository = FakeAuthRepository();
    provider = AuthProvider(repository);
    addTearDown(repository.dispose);
    addTearDown(provider.dispose);
  });

  test('starts signed out and idle', () {
    expect(provider.user, isNull);
    expect(provider.isSignedIn, isFalse);
    expect(provider.isBusy, isFalse);
    expect(provider.failure, isNull);
  });

  test('starts signed in when the repository already has a user', () async {
    final existing = FakeAuthRepository();
    addTearDown(existing.dispose);
    await existing.signUp(email: 'a@b.co', password: 'password1');

    final restored = AuthProvider(existing);
    addTearDown(restored.dispose);

    expect(restored.isSignedIn, isTrue);
    expect(restored.user?.email, 'a@b.co');
  });

  test('signUp signs the user in and notifies listeners', () async {
    var notifications = 0;
    provider.addListener(() => notifications++);

    final ok = await provider.signUp(email: 'a@b.co', password: 'password1');

    expect(ok, isTrue);
    expect(provider.isSignedIn, isTrue);
    expect(provider.user?.email, 'a@b.co');
    expect(provider.failure, isNull);
    expect(provider.isBusy, isFalse);
    expect(notifications, greaterThanOrEqualTo(2));
  });

  test('a failed signIn reports the failure code', () async {
    final ok = await provider.signIn(email: 'nobody@b.co', password: 'x');

    expect(ok, isFalse);
    expect(provider.failure, AuthFailureCode.wrongCredentials);
    expect(provider.user, isNull);
    expect(provider.isBusy, isFalse);
  });

  test('a new attempt clears the previous failure', () async {
    await provider.signIn(email: 'nobody@b.co', password: 'x');
    expect(provider.failure, isNotNull);

    final ok = await provider.signUp(email: 'a@b.co', password: 'password1');

    expect(ok, isTrue);
    expect(provider.failure, isNull);
  });

  test('clearFailure removes the failure and notifies once', () async {
    await provider.signIn(email: 'nobody@b.co', password: 'x');
    var notifications = 0;
    provider.addListener(() => notifications++);

    provider.clearFailure();
    provider.clearFailure();

    expect(provider.failure, isNull);
    expect(notifications, 1);
  });

  test('an unexpected error becomes the unknown failure', () async {
    final throwing = _ThrowingRepository();
    addTearDown(throwing.dispose);
    final throwingProvider = AuthProvider(throwing);
    addTearDown(throwingProvider.dispose);

    final ok = await throwingProvider.signIn(email: 'a@b.co', password: 'x');

    expect(ok, isFalse);
    expect(throwingProvider.failure, AuthFailureCode.unknown);
    expect(throwingProvider.isBusy, isFalse);
  });

  test('normalizes the email before calling the repository', () async {
    final recording = _RecordingRepository();
    addTearDown(recording.dispose);
    await recording.signUp(email: 'a@b.co', password: 'password1');
    await recording.signOut();
    final recordingProvider = AuthProvider(recording);
    addTearDown(recordingProvider.dispose);

    final ok = await recordingProvider.signIn(
      email: '  A@B.CO ',
      password: 'password1',
    );

    expect(ok, isTrue);
    expect(recording.lastSignInEmail, 'a@b.co');
  });

  test('sendPasswordReset succeeds without signing in', () async {
    final ok = await provider.sendPasswordReset(email: ' Nobody@B.co ');

    expect(ok, isTrue);
    expect(repository.passwordResetRequests, ['nobody@b.co']);
    expect(provider.isSignedIn, isFalse);
  });

  test('sendPasswordReset reports a backend failure', () async {
    repository.failNextWith = AuthFailureCode.networkUnavailable;

    final ok = await provider.sendPasswordReset(email: 'a@b.co');

    expect(ok, isFalse);
    expect(provider.failure, AuthFailureCode.networkUnavailable);
  });

  test('signOut clears the user', () async {
    await provider.signUp(email: 'a@b.co', password: 'password1');

    final ok = await provider.signOut();

    expect(ok, isTrue);
    expect(provider.isSignedIn, isFalse);
    expect(provider.user, isNull);
  });

  test('follows sign-in state changes made outside the provider', () async {
    final user = await repository.signUp(
      email: 'a@b.co',
      password: 'password1',
    );
    await settle();

    expect(provider.user, user);

    await repository.signOut();
    await settle();

    expect(provider.user, isNull);
  });

  test('ignores a second operation while one is running', () async {
    final gated = _GatedRepository();
    addTearDown(gated.dispose);
    await gated.signUp(email: 'a@b.co', password: 'password1');
    await gated.signOut();
    final gatedProvider = AuthProvider(gated);
    addTearDown(gatedProvider.dispose);

    final first = gatedProvider.signIn(email: 'a@b.co', password: 'password1');
    expect(gatedProvider.isBusy, isTrue);

    final second = await gatedProvider.signIn(
      email: 'a@b.co',
      password: 'password1',
    );
    expect(second, isFalse);
    expect(gated.signInCalls, 1);

    gated.gate.complete();

    expect(await first, isTrue);
    expect(gatedProvider.isBusy, isFalse);
    expect(gatedProvider.isSignedIn, isTrue);
  });

  test('finishing after dispose does not throw', () async {
    final gated = _GatedRepository();
    addTearDown(gated.dispose);
    await gated.signUp(email: 'a@b.co', password: 'password1');
    await gated.signOut();
    final disposedProvider = AuthProvider(gated);

    final pending = disposedProvider.signIn(
      email: 'a@b.co',
      password: 'password1',
    );
    disposedProvider.dispose();
    gated.gate.complete();

    expect(await pending, isTrue);
  });

  test('skipping sign in is remembered across providers', () async {
    await provider.loadSkipPreference();
    expect(provider.isSkipped, isFalse);
    expect(provider.canUseApp, isFalse);

    await provider.skipSignIn();

    expect(provider.isSkipped, isTrue);
    expect(provider.canUseApp, isTrue);
    expect(provider.isSignedIn, isFalse);

    final restored = AuthProvider(repository);
    addTearDown(restored.dispose);
    await restored.loadSkipPreference();
    expect(restored.isSkipped, isTrue);
    expect(restored.canUseApp, isTrue);
  });

  test('signing in clears the saved skip preference', () async {
    repository.confirmEmail('a@b.co');
    await repository.signUp(email: 'a@b.co', password: 'password1');
    await repository.signOut();
    await provider.skipSignIn();
    expect(provider.isSkipped, isTrue);

    expect(
      await provider.signIn(email: 'a@b.co', password: 'password1'),
      isTrue,
    );

    expect(provider.isSkipped, isFalse);
    expect(provider.canUseApp, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(AuthProvider.skipSignInKey), isFalse);
  });

  test('signing up clears the saved skip preference', () async {
    await provider.skipSignIn();

    expect(
      await provider.signUp(email: 'a@b.co', password: 'password1'),
      isTrue,
    );

    expect(provider.isSkipped, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(AuthProvider.skipSignInKey), isFalse);
  });

  test(
    'Google sign-in signs in and clears the saved skip preference',
    () async {
      await provider.skipSignIn();
      expect(provider.isSkipped, isTrue);

      expect(await provider.signInWithGoogle(), isTrue);

      expect(provider.isSkipped, isFalse);
      expect(provider.isSignedIn, isTrue);
      expect(provider.user?.email, 'google.user@example.com');
      expect(provider.failure, isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(AuthProvider.skipSignInKey), isFalse);
    },
  );

  test('a failed Google sign-in reports the failure code', () async {
    repository.failNextWith = AuthFailureCode.googleSignInCancelled;

    expect(await provider.signInWithGoogle(), isFalse);

    expect(provider.failure, AuthFailureCode.googleSignInCancelled);
    expect(provider.user, isNull);
    expect(provider.isBusy, isFalse);
  });

  test('becomes ready once the saved state is reported', () async {
    final fresh = FakeAuthRepository();
    addTearDown(fresh.dispose);
    final readyProvider = AuthProvider(fresh);
    addTearDown(readyProvider.dispose);

    expect(readyProvider.isReady, isFalse);
    await settle();

    expect(readyProvider.isReady, isTrue);
    expect(readyProvider.isSignedIn, isFalse);
  });

  test('becomes ready when the state stream fails', () async {
    final failing = _FailingStateRepository();
    addTearDown(failing.dispose);
    final failingProvider = AuthProvider(failing);
    addTearDown(failingProvider.dispose);

    await settle();

    expect(failingProvider.isReady, isTrue);
    expect(failingProvider.isSignedIn, isFalse);
  });

  test('becomes ready once the saved state is reported', () async {
    final fresh = FakeAuthRepository();
    addTearDown(fresh.dispose);
    final readyProvider = AuthProvider(fresh);
    addTearDown(readyProvider.dispose);

    expect(readyProvider.isReady, isFalse);
    await settle();

    expect(readyProvider.isReady, isTrue);
    expect(readyProvider.isSignedIn, isFalse);
  });

  test('becomes ready when the state stream fails', () async {
    final failing = _FailingStateRepository();
    addTearDown(failing.dispose);
    final failingProvider = AuthProvider(failing);
    addTearDown(failingProvider.dispose);

    await settle();

    expect(failingProvider.isReady, isTrue);
    expect(failingProvider.isSignedIn, isFalse);
  });

  group('email verification', () {
    test('sign-up sends a verification email and needs verification', () async {
      await provider.signUp(email: 'a@b.co', password: 'password1');

      expect(repository.verificationEmailsSent, ['a@b.co']);
      expect(provider.needsEmailVerification, isTrue);
    });

    test('a failed verification email does not undo the sign-up', () async {
      final failing = _VerificationFailsRepository();
      addTearDown(failing.dispose);
      final failingProvider = AuthProvider(failing);
      addTearDown(failingProvider.dispose);

      final ok = await failingProvider.signUp(
        email: 'a@b.co',
        password: 'password1',
      );

      expect(ok, isTrue);
      expect(failingProvider.isSignedIn, isTrue);
      expect(failingProvider.failure, isNull);
      expect(failingProvider.needsEmailVerification, isTrue);
    });

    test('refreshUser picks up a confirmed email', () async {
      await provider.signUp(email: 'a@b.co', password: 'password1');
      repository.confirmEmail('a@b.co');
      expect(provider.needsEmailVerification, isTrue);

      final ok = await provider.refreshUser();

      expect(ok, isTrue);
      expect(provider.needsEmailVerification, isFalse);
      expect(provider.user?.emailVerified, isTrue);
    });

    test('sendVerificationEmail sends another email', () async {
      await provider.signUp(email: 'a@b.co', password: 'password1');

      final ok = await provider.sendVerificationEmail();

      expect(ok, isTrue);
      expect(repository.verificationEmailsSent, ['a@b.co', 'a@b.co']);
    });

    test('sendVerificationEmail reports a failure', () async {
      await provider.signUp(email: 'a@b.co', password: 'password1');
      repository.failNextWith = AuthFailureCode.tooManyRequests;

      final ok = await provider.sendVerificationEmail();

      expect(ok, isFalse);
      expect(provider.failure, AuthFailureCode.tooManyRequests);
    });

    test('a Google account does not need verification', () async {
      await provider.signInWithGoogle();

      expect(provider.isSignedIn, isTrue);
      expect(provider.needsEmailVerification, isFalse);
    });

    test('signed out: nothing to verify, and refreshing fails', () async {
      expect(provider.needsEmailVerification, isFalse);

      final ok = await provider.refreshUser();

      expect(ok, isFalse);
      expect(provider.failure, AuthFailureCode.unknown);
    });
  });
  group('account deletion', () {
    test('an email account is deleted with its password', () async {
      await provider.signUp(email: 'a@b.co', password: 'password1');
      expect(provider.user?.signInMethod, AuthSignInMethod.emailPassword);

      final ok = await provider.deleteAccount(password: 'password1');

      expect(ok, isTrue);
      expect(provider.isSignedIn, isFalse);
      expect(repository.hasAccount('a@b.co'), isFalse);
      expect(repository.deletedAccounts, ['a@b.co']);
    });

    test('a wrong password keeps the account', () async {
      await provider.signUp(email: 'a@b.co', password: 'password1');

      final ok = await provider.deleteAccount(password: 'wrong-password');

      expect(ok, isFalse);
      expect(provider.failure, AuthFailureCode.wrongCredentials);
      expect(provider.isSignedIn, isTrue);
      expect(repository.hasAccount('a@b.co'), isTrue);
    });

    test('no password keeps an email account', () async {
      await provider.signUp(email: 'a@b.co', password: 'password1');

      final ok = await provider.deleteAccount();

      expect(ok, isFalse);
      expect(provider.failure, AuthFailureCode.wrongCredentials);
      expect(repository.hasAccount('a@b.co'), isTrue);
    });

    test('a Google account is deleted without a password', () async {
      await provider.signInWithGoogle();
      expect(provider.user?.signInMethod, AuthSignInMethod.google);

      final ok = await provider.deleteAccount();

      expect(ok, isTrue);
      expect(provider.isSignedIn, isFalse);
    });

    test('a deleted account can no longer sign in', () async {
      await provider.signUp(email: 'a@b.co', password: 'password1');
      await provider.deleteAccount(password: 'password1');

      final ok = await provider.signIn(email: 'a@b.co', password: 'password1');

      expect(ok, isFalse);
      expect(provider.failure, AuthFailureCode.wrongCredentials);
    });

    test('a backend failure keeps the account', () async {
      await provider.signUp(email: 'a@b.co', password: 'password1');
      repository.failNextWith = AuthFailureCode.networkUnavailable;

      final ok = await provider.deleteAccount(password: 'password1');

      expect(ok, isFalse);
      expect(provider.failure, AuthFailureCode.networkUnavailable);
      expect(provider.isSignedIn, isTrue);
    });

    test('deleting while signed out fails', () async {
      final ok = await provider.deleteAccount(password: 'password1');

      expect(ok, isFalse);
      expect(provider.failure, AuthFailureCode.unknown);
    });
  });
}
