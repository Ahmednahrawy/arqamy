import 'package:arqamy/features/auth/domain/auth_user.dart';

/// Account operations the app needs, independent of the backend.
///
/// Implementations must report every failure as an `AuthException`. They must
/// not let backend-specific exceptions escape.
abstract class AuthRepository {
  /// The signed-in user, or null when signed out.
  AuthUser? get currentUser;

  /// Emits the current state first, then every sign-in and sign-out.
  Stream<AuthUser?> authStateChanges();

  Future<AuthUser> signIn({required String email, required String password});

  Future<AuthUser> signUp({required String email, required String password});

  /// Signs in with the Google account chosen in the native account picker.
  Future<AuthUser> signInWithGoogle();

  /// Succeeds even when the email has no account, so the app never reveals
  /// which addresses are registered.
  Future<void> sendPasswordReset({required String email});

  /// Sends a verification email to the signed-in user.
  Future<void> sendEmailVerification();

  /// Reloads the signed-in user from the backend and returns the fresh state,
  /// so an email address confirmed after sign-in is picked up.
  Future<AuthUser> reloadUser();

  Future<void> signOut();

  /// Permanently deletes the signed-in account.
  ///
  /// The account first confirms its identity again: an email account needs its
  /// [password], a Google account goes through the account picker. Fails with
  /// `wrongCredentials` when the confirmation is wrong. Data stored on the
  /// device is not touched.
  Future<void> deleteAccount({String? password});
}