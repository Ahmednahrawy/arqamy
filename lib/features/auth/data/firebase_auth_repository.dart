import 'package:arqamy/features/auth/data/firebase_auth_error_mapper.dart';
import 'package:arqamy/features/auth/domain/auth_failure.dart';
import 'package:arqamy/features/auth/domain/auth_repository.dart';
import 'package:arqamy/features/auth/domain/auth_user.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:google_sign_in/google_sign_in.dart';

/// [AuthRepository] backed by Firebase Authentication.
///
/// Supports email/password and Google accounts. `FirebaseAuth.instance` is
/// read lazily, so the app starts even when Firebase failed to initialize;
/// every operation then fails with a mapped [AuthFailureCode] instead of
/// crashing.
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({FirebaseAuth? auth}) : _injectedAuth = auth;

  final FirebaseAuth? _injectedAuth;

  FirebaseAuth get _auth => _injectedAuth ?? FirebaseAuth.instance;

  @override
  AuthUser? get currentUser {
    try {
      return _toAuthUser(_auth.currentUser);
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<AuthUser?> authStateChanges() {
    try {
      return _auth.authStateChanges().map(_toAuthUser);
    } catch (_) {
      // Firebase is unavailable: behave as signed out.
      return Stream<AuthUser?>.value(null);
    }
  }

  @override
  Future<AuthUser> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      return _requireUser(credential.user);
    } catch (error) {
      throw toAuthException(error);
    }
  }

  @override
  Future<AuthUser> signUp({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      return _requireUser(credential.user);
    } catch (error) {
      throw toAuthException(error);
    }
  }

  @override
  Future<AuthUser> signInWithGoogle() async {
    try {
      // Web requires a Google-rendered button instead of this app button. Fail
      // with a mapped message rather than a platform exception there.
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw const AuthException(AuthFailureCode.serviceUnavailable);
      }

      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthException(AuthFailureCode.serviceUnavailable);
      }

      final credential = GoogleAuthProvider.credential(idToken: idToken);
      final userCredential = await _auth.signInWithCredential(credential);
      return _requireUser(userCredential.user);
    } on AuthException {
      rethrow;
    } on GoogleSignInException catch (error) {
      // The Android SDK sometimes reports configuration problems as
      // `canceled`. Keep the user-facing text generic, but log the real
      // platform description so a device run can be diagnosed.
      debugPrint(
        'Google Sign-In failed: code=${error.code.name}, '
        'description=${error.description}',
      );
      throw AuthException(mapGoogleSignInCode(error.code));
    } catch (error) {
      throw toAuthException(error);
    }
  }

  @override
  Future<void> sendPasswordReset({required String email}) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } catch (error) {
      final failure = toAuthException(error);
      // Never reveal whether an account exists.
      if (failure.code == AuthFailureCode.wrongCredentials) return;
      throw failure;
    }
  }

  @override
  Future<void> sendEmailVerification() async {
    try {
      final user = _auth.currentUser;
      if (user == null) throw const AuthException(AuthFailureCode.unknown);
      await user.sendEmailVerification();
    } catch (error) {
      throw toAuthException(error);
    }
  }

  @override
  Future<AuthUser> reloadUser() async {
    try {
      final user = _auth.currentUser;
      if (user == null) throw const AuthException(AuthFailureCode.unknown);
      await user.reload();
      return _requireUser(_auth.currentUser);
    } catch (error) {
      throw toAuthException(error);
    }
  }

  @override
  Future<void> deleteAccount({String? password}) async {
    try {
      final user = _auth.currentUser;
      if (user == null) throw const AuthException(AuthFailureCode.unknown);

      // Deleting is a sensitive operation and Firebase refuses it unless the
      // last sign-in is recent, so confirm the identity again first.
      final credential = await _deletionCredential(user, password);
      await user.reauthenticateWithCredential(credential);
      await user.delete();
    } on AuthException {
      rethrow;
    } on GoogleSignInException catch (error) {
      debugPrint(
        'Google re-authentication failed: code=${error.code.name}, '
        'description=${error.description}',
      );
      throw AuthException(mapGoogleSignInCode(error.code));
    } catch (error) {
      debugPrint('Account deletion error: $error');
      // If the SDK reported an error but the session is already gone, the
      // account was removed. Only report a failure while it still exists.
      if (_auth.currentUser != null) throw toAuthException(error);
    }
      // Make sure this device is signed out, whatever the SDK already did.
    try {
      await _auth.signOut();
    } catch (_) {
    // Already signed out.
    }
    // The account is gone. Also forget the Google session; a plugin failure
    // here must not turn a completed deletion into an error.
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Nothing left to undo.
    }
  }

  @override
  Future<void> signOut() async {
    // Clear the Google session too, so the next Google sign-in asks the user    // instead of silently restoring the previous account. A plugin failure
    // here must not prevent signing out of Firebase.
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Firebase sign-out is still required.
    }

    try {
      await _auth.signOut();
    } catch (error) {
      throw toAuthException(error);
    }
  }

  AuthUser _requireUser(User? user) {
    final mapped = _toAuthUser(user);
    if (mapped == null) throw const AuthException(AuthFailureCode.unknown);
    return mapped;
  }

  AuthUser? _toAuthUser(User? user) {
    if (user == null) return null;
    return AuthUser(
      uid: user.uid,
      email: user.email ?? '',
      emailVerified: user.emailVerified,
      signInMethod: _signInMethodOf(user),
    );
  }

  AuthSignInMethod _signInMethodOf(User user) {
    final providers = user.providerData.map((info) => info.providerId);
    if (providers.contains('password')) return AuthSignInMethod.emailPassword;
    if (providers.contains('google.com')) return AuthSignInMethod.google;
    return AuthSignInMethod.other;
  }

  /// The credential that proves the user's identity again before deletion.
  Future<AuthCredential> _deletionCredential(
    User user,
    String? password,
  ) async {
    switch (_signInMethodOf(user)) {
      case AuthSignInMethod.emailPassword:
        final email = user.email;
        if (email == null || password == null || password.isEmpty) {
          throw const AuthException(AuthFailureCode.wrongCredentials);
        }
        return EmailAuthProvider.credential(email: email, password: password);
      case AuthSignInMethod.google:
        if (!GoogleSignIn.instance.supportsAuthenticate()) {
          throw const AuthException(AuthFailureCode.serviceUnavailable);
        }
        final account = await GoogleSignIn.instance.authenticate();
        final idToken = account.authentication.idToken;
        if (idToken == null || idToken.isEmpty) {
          throw const AuthException(AuthFailureCode.serviceUnavailable);
        }
        return GoogleAuthProvider.credential(idToken: idToken);
      case AuthSignInMethod.other:
        throw const AuthException(AuthFailureCode.serviceUnavailable);
    }
  }
}
