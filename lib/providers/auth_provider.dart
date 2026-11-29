import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/auth_service.dart';

/// App-wide sign-in state. Owner: Murad (Package B).
///
/// Wraps [AuthService.authStateChanges] in a [ChangeNotifier], so any widget
/// can read the signed-in user with `context.watch<AuthProvider>().user`
/// and rebuild when it changes. Screens also call the auth actions through
/// it, so no screen talks to Firebase directly.
class AuthProvider extends ChangeNotifier {
  final AuthService _service;
  late final StreamSubscription<AuthUser?> _subscription;
  AuthUser? _user;

  /// Starts with the account Firebase restored from the last session, so the
  /// sign-in check can decide on the very first frame.
  AuthProvider(this._service) : _user = _service.currentUser {
    _subscription = _service.authStateChanges().listen(_update);
  }

  AuthUser? get user => _user;
  bool get isSignedIn => _user != null;
  bool get isVerified => _user?.emailVerified ?? false;

  void _update(AuthUser? user) {
    final unchanged =
        user?.uid == _user?.uid && user?.emailVerified == _user?.emailVerified;
    _user = user;
    if (!unchanged) notifyListeners();
  }

  // The actions below pass straight to the service; the stream above then
  // updates [user]. Each one throws AuthException with a friendly message.

  Future<AuthUser> signUp({required String email, required String password}) =>
      _service.signUp(email: email, password: password);

  Future<AuthUser> logIn({required String email, required String password}) =>
      _service.logIn(email: email, password: password);

  Future<void> logOut() => _service.logOut();

  Future<void> resendVerificationEmail() => _service.resendVerificationEmail();

  Future<bool> reloadAndCheckVerified() => _service.reloadAndCheckVerified();

  Future<void> sendPasswordReset(String email) =>
      _service.sendPasswordReset(email);

  Future<void> deleteAccount() => _service.deleteAccount();

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
