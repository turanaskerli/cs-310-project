import 'package:firebase_auth/firebase_auth.dart';

import '../auth_service.dart';

/// [AuthService] backed by Firebase Authentication (email and password).
///
/// Every Firebase error is turned into an [AuthException] with a friendly
/// message, so screens only ever catch one exception type.
class FirebaseAuthService implements AuthService {
  final FirebaseAuth _auth;

  FirebaseAuthService({FirebaseAuth? auth})
    : _auth = auth ?? FirebaseAuth.instance;

  static AuthUser? _toAuthUser(User? user) => user == null
      ? null
      : AuthUser(
          uid: user.uid,
          email: user.email ?? '',
          emailVerified: user.emailVerified,
        );

  /// Runs a Firebase call and converts its errors.
  Future<T> _run<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on FirebaseAuthException catch (e) {
      throw AuthException.fromCode(e.code);
    }
  }

  User get _signedInUser {
    final user = _auth.currentUser;
    if (user == null) throw AuthException.fromCode('no-current-user');
    return user;
  }

  // userChanges() also fires when the account is reloaded, so screens see
  // emailVerified turn true without logging in again.
  @override
  Stream<AuthUser?> authStateChanges() => _auth.userChanges().map(_toAuthUser);

  @override
  AuthUser? get currentUser => _toAuthUser(_auth.currentUser);

  @override
  Future<AuthUser> signUp({required String email, required String password}) {
    checkSignUpInput(email, password);
    return _run(() async {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: _normalize(email),
        password: password,
      );
      final user = credential.user!;
      await user.sendEmailVerification();
      return _toAuthUser(user)!;
    });
  }

  @override
  Future<void> resendVerificationEmail() =>
      _run(() => _signedInUser.sendEmailVerification());

  @override
  Future<bool> reloadAndCheckVerified() => _run(() async {
    await _signedInUser.reload();
    final user = _auth.currentUser;
    if (user == null || !user.emailVerified) return false;
    // The security rules read email_verified from the ID token, which only
    // changes when the token is refreshed, so refresh it now.
    await user.getIdToken(true);
    return true;
  });

  @override
  Future<AuthUser> logIn({required String email, required String password}) =>
      _run(() async {
        final credential = await _auth.signInWithEmailAndPassword(
          email: _normalize(email),
          password: password,
        );
        return _toAuthUser(credential.user)!;
      });

  @override
  Future<void> logOut() => _run(_auth.signOut);

  @override
  Future<void> sendPasswordReset(String email) =>
      _run(() => _auth.sendPasswordResetEmail(email: _normalize(email)));

  static String _normalize(String email) => email.trim().toLowerCase();
}
