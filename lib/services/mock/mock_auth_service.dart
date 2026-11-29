import 'dart:async';

import '../auth_service.dart';

/// In-memory [AuthService] for widget tests and for running the app without
/// Firebase. Any valid university email and password logs in.
class MockAuthService implements AuthService {
  /// Simulated network delay, so screens show their loading state.
  final Duration delay;

  /// Set this to make the next call fail with that error (then it resets),
  /// e.g. `AuthException.fromCode('invalid-credential')`.
  AuthException? nextError;

  /// Whether accounts that log in have a verified email.
  final bool verifiedOnLogIn;

  AuthUser? _user;
  final _changes = StreamController<AuthUser?>.broadcast();

  /// Whether "I've verified" finds the email verified (as if the student
  /// opened the link). Set false to test the "not verified yet" message.
  final bool linkOpened;

  MockAuthService({
    this.delay = const Duration(milliseconds: 300),
    this.verifiedOnLogIn = true,
    this.linkOpened = true,
    AuthUser? signedInAs,
  }) : _user = signedInAs;

  Future<void> _step() async {
    await Future<void>.delayed(delay);
    final error = nextError;
    if (error != null) {
      nextError = null;
      throw error;
    }
  }

  void _set(AuthUser? user) {
    _user = user;
    _changes.add(user);
  }

  @override
  Stream<AuthUser?> authStateChanges() async* {
    yield _user;
    yield* _changes.stream;
  }

  @override
  AuthUser? get currentUser => _user;

  @override
  Future<AuthUser> signUp({
    required String email,
    required String password,
  }) async {
    checkSignUpInput(email, password);
    await _step();
    final user = AuthUser(
      uid: 'mock_${email.trim().toLowerCase().hashCode.abs()}',
      email: email.trim().toLowerCase(),
      emailVerified: false,
    );
    _set(user);
    return user;
  }

  @override
  Future<void> resendVerificationEmail() async {
    await _step();
    if (_user == null) throw AuthException.fromCode('no-current-user');
  }

  /// The mock pretends the student opened the link before tapping
  /// "I've verified", so the flow can continue.
  @override
  Future<bool> reloadAndCheckVerified() async {
    await _step();
    final user = _user;
    if (user == null) throw AuthException.fromCode('no-current-user');
    if (!linkOpened) return false;
    _set(AuthUser(uid: user.uid, email: user.email, emailVerified: true));
    return true;
  }

  @override
  Future<AuthUser> logIn({
    required String email,
    required String password,
  }) async {
    await _step();
    final user = AuthUser(
      uid: 'mock_${email.trim().toLowerCase().hashCode.abs()}',
      email: email.trim().toLowerCase(),
      emailVerified: verifiedOnLogIn,
    );
    _set(user);
    return user;
  }

  @override
  Future<void> logOut() async {
    await _step();
    _set(null);
  }

  @override
  Future<void> sendPasswordReset(String email) => _step();

  /// Like [logOut], this works even when nobody is signed in, so screens
  /// that skip the log-in step in tests can still be tested.
  @override
  Future<void> deleteAccount() async {
    await _step();
    _set(null);
  }
}
