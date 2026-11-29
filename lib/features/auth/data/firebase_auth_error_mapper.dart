import 'package:arqamy/features/auth/domain/auth_failure.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart'
    show GoogleSignInExceptionCode;

/// Maps a Firebase Auth error code to the backend-independent failure code.
///
/// Unknown accounts and wrong passwords share one code, so the app never
/// reveals whether an email address is registered.
AuthFailureCode mapFirebaseAuthCode(String code) {
  return switch (code) {
    'invalid-email' => AuthFailureCode.invalidEmail,
    'user-not-found' ||
    'wrong-password' ||
    'invalid-credential' ||
    'invalid-login-credentials' => AuthFailureCode.wrongCredentials,
    'user-disabled' => AuthFailureCode.userDisabled,
    'email-already-in-use' => AuthFailureCode.emailAlreadyInUse,
    'weak-password' => AuthFailureCode.weakPassword,
    'too-many-requests' => AuthFailureCode.tooManyRequests,
    'network-request-failed' => AuthFailureCode.networkUnavailable,
    'operation-not-allowed' => AuthFailureCode.serviceUnavailable,
    _ => AuthFailureCode.unknown,
  };
}

/// Maps a Google Sign-In failure to the backend-independent failure code.
///
/// The platform interface can add codes without a breaking change, so this
/// keeps a fallback instead of relying on exhaustive matching.
AuthFailureCode mapGoogleSignInCode(GoogleSignInExceptionCode code) {
  return switch (code) {
    GoogleSignInExceptionCode.canceled ||
    GoogleSignInExceptionCode.interrupted ||
    GoogleSignInExceptionCode.uiUnavailable =>
      AuthFailureCode.googleSignInCancelled,
    GoogleSignInExceptionCode.clientConfigurationError ||
    GoogleSignInExceptionCode.providerConfigurationError =>
      AuthFailureCode.serviceUnavailable,
    GoogleSignInExceptionCode.userMismatch => AuthFailureCode.wrongCredentials,
    _ => AuthFailureCode.unknown,
  };
}

/// Converts anything thrown by the Firebase SDK into an [AuthException].
AuthException toAuthException(Object error) {
  if (error is AuthException) return error;
  if (error is FirebaseAuthException) {
    return AuthException(mapFirebaseAuthCode(error.code));
  }
  if (error is FirebaseException) {
    // Other Firebase errors, for example `no-app` when initialization failed.
    return AuthException(
      error.code == 'network-request-failed'
          ? AuthFailureCode.networkUnavailable
          : AuthFailureCode.serviceUnavailable,
    );
  }
  return const AuthException(AuthFailureCode.unknown);
}
