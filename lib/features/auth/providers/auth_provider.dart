import 'dart:async';

import 'package:arqamy/features/auth/domain/auth_failure.dart';
import 'package:arqamy/features/auth/domain/auth_repository.dart';
import 'package:arqamy/features/auth/domain/auth_user.dart';
import 'package:arqamy/features/auth/domain/auth_validators.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Holds the sign-in state and runs account operations for the auth screens.
///
/// Each operation returns true on success. On failure it returns false and
/// sets [failure], which the UI maps to a localized message. While an
/// operation runs, [isBusy] is true and further operations are ignored, so a
/// double tap on a submit button cannot send two requests.
class AuthProvider extends ChangeNotifier {
  /// Saved preference that lets the app be used without an account.
  static const String skipSignInKey = 'auth_skip_sign_in';

  AuthProvider(AuthRepository repository)
    : _repository = repository,
      _user = repository.currentUser {
    _subscription = _repository.authStateChanges().listen(
      _onAuthState,
      onError: _onAuthStateError,
    );
  }

  final AuthRepository _repository;
  late final StreamSubscription<AuthUser?> _subscription;

  AuthUser? _user;
  bool _isBusy = false;
  bool _disposed = false;
  bool _skipped = false;
  bool _isReady = false;
  AuthFailureCode? _failure;

  AuthUser? get user => _user;
  bool get isSignedIn => _user != null;

  /// True when the user chose to continue without signing in.
  bool get isSkipped => _skipped;

  /// Whether the app may be opened: with a confirmed account, or as a guest.
  /// A signed-in account must confirm its email address first.
  bool get canUseApp => isSignedIn ? !needsEmailVerification : _skipped;

  /// Whether the saved sign-in state has been reported yet. Until then it is
  /// not known whether a user is signed in, so the gate shows a loading
  /// screen instead of the login screen.
  bool get isReady => _isReady;
  bool get isBusy => _isBusy;

  /// True for a signed-in account whose email address is not confirmed yet.
  bool get needsEmailVerification {
    final current = _user;
    return current != null && !current.emailVerified;
  }

  /// The reason the last operation failed, or null.
  AuthFailureCode? get failure => _failure;

  Future<bool> signIn({required String email, required String password}) {
    return _run(() async {
      _user = await _repository.signIn(
        email: AuthValidators.normalizeEmail(email),
        password: password,
      );
      await _clearSkipPreference();
    });
  }

  Future<bool> signUp({required String email, required String password}) {
    return _run(() async {
      _user = await _repository.signUp(
        email: AuthValidators.normalizeEmail(email),
        password: password,
      );
      await _clearSkipPreference();
      await _sendVerificationAfterSignUp();
    });
  }

  /// Signs in with Google through the repository, with the same busy and
  /// failure handling as the email/password flow.
  Future<bool> signInWithGoogle() {
    return _run(() async {
      _user = await _repository.signInWithGoogle();
      await _clearSkipPreference();
    });
  }

  /// Sends (or re-sends) the verification email to the signed-in user.
  Future<bool> sendVerificationEmail() {
    return _run(_repository.sendEmailVerification);
  }

  /// Reloads the signed-in user from the backend, to pick up an email address
  /// that was confirmed after sign-in.
  Future<bool> refreshUser() {
    return _run(() async {
      _user = await _repository.reloadUser();
    });
  }

  Future<bool> sendPasswordReset({required String email}) {
    return _run(
      () => _repository.sendPasswordReset(
        email: AuthValidators.normalizeEmail(email),
      ),
    );
  }

  Future<bool> signOut() {
    return _run(() async {
      await _repository.signOut();
      _user = null;
      await _clearSkipPreference();
    });
  }

  /// Permanently deletes the signed-in account after the user confirms their
  /// identity ([password] for email accounts). Data on the device is kept.
  Future<bool> deleteAccount({String? password}) {
    return _run(() async {
      await _repository.deleteAccount(password: password);
      _user = null;
      await _clearSkipPreference();
    });
  }

  /// Restores the saved "continue without signing in" choice at startup.
  Future<void> loadSkipPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _skipped = prefs.getBool(skipSignInKey) ?? false;
    } catch (_) {
      _skipped = false;
    }
    _notify();
  }

  /// Enters the app as a guest and remembers the choice for next launch.
  Future<void> skipSignIn() async {
    if (_skipped) return;
    _skipped = true;
    // Switch to the app immediately; persistence can finish in the background.
    _notify();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(skipSignInKey, true);
    } catch (_) {
      // The in-memory choice still works for this session.
    }
  }

  /// Best effort: a failed send does not undo the new account, because the
  /// verification screen offers a resend.
  Future<void> _sendVerificationAfterSignUp() async {
    try {
      await _repository.sendEmailVerification();
    } catch (_) {
      // The user can resend from the verification screen.
    }
  }

  Future<void> _clearSkipPreference() async {
    if (!_skipped) return;
    _skipped = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(skipSignInKey);
    } catch (_) {
      // The in-memory state is already cleared.
    }
  }

  /// Lets a form hide an old error as soon as the user edits a field.
  void clearFailure() {
    if (_failure == null) return;
    _failure = null;
    _notify();
  }

  Future<bool> _run(Future<void> Function() action) async {
    if (_isBusy) return false;
    _isBusy = true;
    _failure = null;
    _notify();
    try {
      await action();
      return true;
    } on AuthException catch (error) {
      _failure = error.code;
      return false;
    } catch (_) {
      _failure = AuthFailureCode.unknown;
      return false;
    } finally {
      _isBusy = false;
      _notify();
    }
  }

  void _onAuthState(AuthUser? user) {
    final wasReady = _isReady;
    _isReady = true;
    if (user == _user && wasReady) return;
    _user = user;
    _notify();
  }

  void _onAuthStateError(Object error) {
    if (_isReady) return;
    _isReady = true;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
