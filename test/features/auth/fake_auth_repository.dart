import 'dart:async';

import 'package:arqamy/features/auth/domain/auth_failure.dart';
import 'package:arqamy/features/auth/domain/auth_repository.dart';
import 'package:arqamy/features/auth/domain/auth_user.dart';

/// In-memory [AuthRepository] for tests.
///
/// It behaves the way the real backend is expected to: emails are
/// case-insensitive, unknown accounts and wrong passwords give the same
/// failure, and password reset never reveals whether an account exists.
class FakeAuthRepository implements AuthRepository {
  /// The shortest password the backend itself accepts.
  static const int minBackendPasswordLength = 6;

  final Map<String, String> _passwordsByEmail = {};
  final Map<String, String> _uidsByEmail = {};
  final StreamController<AuthUser?> _changes =
      StreamController<AuthUser?>.broadcast();
  AuthUser? _currentUser;
  int _nextUid = 1;

  /// When set, the next sign-in, sign-up, password-reset or sign-out call
  /// fails with this code. The setting clears itself after that one call.
  AuthFailureCode? failNextWith;

  /// Normalized emails passed to [sendPasswordReset], in call order.
  final List<String> passwordResetRequests = <String>[];

  /// Emails that received a verification email, in call order.
  final List<String> verificationEmailsSent = <String>[];

  final Set<String> _verifiedEmails = <String>{};
  final Set<String> _googleEmails = <String>{};

  /// Emails of accounts removed by [deleteAccount], in call order.
  final List<String> deletedAccounts = <String>[];

  /// Whether an account with this email still exists.
  bool hasAccount(String email) =>
      _passwordsByEmail.containsKey(_normalize(email));

  /// Simulates the user opening the link in the verification email. The
  /// signed-in user only sees it after [reloadUser], as with a real backend.
  void confirmEmail(String email) => _verifiedEmails.add(_normalize(email));
  @override
  AuthUser? get currentUser => _currentUser;

  @override
  Stream<AuthUser?> authStateChanges() {
    late final StreamController<AuthUser?> controller;
    StreamSubscription<AuthUser?>? subscription;
    controller = StreamController<AuthUser?>(
      onListen: () {
        // Runs synchronously when someone starts listening, so no change can
        // slip in between the first value and the subscription.
        controller.add(_currentUser);
        subscription = _changes.stream.listen(
          controller.add,
          onDone: controller.close,
        );
      },
      onCancel: () => subscription?.cancel(),
    );
    return controller.stream;
  }

  @override
  Future<AuthUser> signIn({
    required String email,
    required String password,
  }) async {
    _throwInjectedFailure();
    final key = _normalize(email);
    final stored = _passwordsByEmail[key];
    if (stored == null || stored != password) {
      throw const AuthException(AuthFailureCode.wrongCredentials);
    }
    return _setCurrent(_userFor(key));
  }

  @override
  Future<AuthUser> signInWithGoogle() async {
    final failure = failNextWith;
    failNextWith = null;
    if (failure != null) throw AuthException(failure);

    const email = 'google.user@example.com';
    const password = 'google-sign-in';
    _googleEmails.add(_normalize(email));
    _verifiedEmails.add(_normalize(email));
    if (!_passwordsByEmail.containsKey(_normalize(email))) {
      await signUp(email: email, password: password);
    }
    return signIn(email: email, password: password);
  }

  @override
  Future<AuthUser> signUp({
    required String email,
    required String password,
  }) async {
    _throwInjectedFailure();
    final key = _normalize(email);
    if (!key.contains('@')) {
      throw const AuthException(AuthFailureCode.invalidEmail);
    }
    if (_passwordsByEmail.containsKey(key)) {
      throw const AuthException(AuthFailureCode.emailAlreadyInUse);
    }
    if (password.length < minBackendPasswordLength) {
      throw const AuthException(AuthFailureCode.weakPassword);
    }
    final uid = 'uid-${_nextUid++}';
    _passwordsByEmail[key] = password;
    _uidsByEmail[key] = uid;
    return _setCurrent(_userFor(key));
  }

  @override
  Future<void> sendPasswordReset({required String email}) async {
    _throwInjectedFailure();
    passwordResetRequests.add(_normalize(email));
  }

  @override
  Future<void> sendEmailVerification() async {
    _throwInjectedFailure();
    final user = _currentUser;
    if (user == null) throw const AuthException(AuthFailureCode.unknown);
    verificationEmailsSent.add(user.email);
  }

  @override
  Future<AuthUser> reloadUser() async {
    _throwInjectedFailure();
    final user = _currentUser;
    if (user == null) throw const AuthException(AuthFailureCode.unknown);
    return _setCurrent(_userFor(user.email));
  }

  @override
  Future<void> signOut() async {
    _throwInjectedFailure();
    _currentUser = null;
    _changes.add(null);
  }

  @override
  Future<void> deleteAccount({String? password}) async {
    _throwInjectedFailure();
    final user = _currentUser;
    if (user == null) throw const AuthException(AuthFailureCode.unknown);
    if (user.signInMethod == AuthSignInMethod.emailPassword &&
        _passwordsByEmail[user.email] != password) {
      throw const AuthException(AuthFailureCode.wrongCredentials);
    }
    _passwordsByEmail.remove(user.email);
    _uidsByEmail.remove(user.email);
    _verifiedEmails.remove(user.email);
    _googleEmails.remove(user.email);
    deletedAccounts.add(user.email);
    _currentUser = null;
    _changes.add(null);
  }

  Future<void> dispose() => _changes.close();
  AuthUser _setCurrent(AuthUser user) {
    _currentUser = user;
    _changes.add(user);
    return user;
  }

  AuthUser _userFor(String key) => AuthUser(
    uid: _uidsByEmail[key]!,
    email: key,
    emailVerified: _verifiedEmails.contains(key),
    signInMethod: _googleEmails.contains(key)
        ? AuthSignInMethod.google
        : AuthSignInMethod.emailPassword,
  );

  String _normalize(String email) => email.trim().toLowerCase();
  void _throwInjectedFailure() {
    final failure = failNextWith;
    if (failure == null) return;
    failNextWith = null;
    throw AuthException(failure);
  }
}
