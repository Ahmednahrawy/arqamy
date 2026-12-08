/// How an account signs in. It decides how the account re-confirms its
/// identity for sensitive actions such as deleting the account.
enum AuthSignInMethod { emailPassword, google, other }

/// The signed-in account, independent of the authentication backend.
class AuthUser {
  const AuthUser({
    required this.uid,
    required this.email,
    this.emailVerified = false,
    this.signInMethod = AuthSignInMethod.emailPassword,
  });

  final String uid;
  final String email;
  final bool emailVerified;
  final AuthSignInMethod signInMethod;

  @override
  bool operator ==(Object other) =>
      other is AuthUser &&
      other.uid == uid &&
      other.email == email &&
      other.emailVerified == emailVerified &&
      other.signInMethod == signInMethod;

  @override
  int get hashCode => Object.hash(uid, email, emailVerified, signInMethod);

  @override
  String toString() => 'AuthUser(uid: $uid)';
}