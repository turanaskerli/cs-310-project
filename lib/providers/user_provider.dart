import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../services/app_services.dart';
import '../services/user_service.dart';
import 'auth_provider.dart';

/// The signed-in student's own profile, app-wide. Owner: Bassam.
///
/// It listens to [UserService.watchCurrentUser], so a saved edit shows on
/// every screen that reads `context.watch<UserProvider>().user` without a
/// manual refresh.
///
/// It is registered in `AppProviders` and follows [AuthProvider]: it listens
/// only while a student with a verified email is signed in (the security
/// rules refuse everyone else), and starts again from scratch when another
/// student signs in or the email gets verified. A screen tested on its own
/// creates its own from a mock service instead.
class UserProvider extends ChangeNotifier {
  final UserService? _fixedService;
  final AuthProvider? _auth;
  String? _uid;
  bool _verified = false;
  bool _disposed = false;
  StreamSubscription<AppUser?>? _subscription;

  AppUser? _user;
  bool _isLoading = true;
  Object? _error;

  /// [service] defaults to [AppServices.users]. With [auth], the profile
  /// follows who is signed in.
  UserProvider({UserService? service, AuthProvider? auth})
    : _fixedService = service,
      _auth = auth {
    _uid = auth?.user?.uid;
    _verified = auth?.isVerified ?? false;
    auth?.addListener(_onAuthChanged);
    _listen();
  }

  UserService get service => _fixedService ?? AppServices.users;

  /// The current profile, or null before the student creates one.
  AppUser? get user => _user;

  /// True until the profile first arrives.
  bool get isLoading => _isLoading;

  /// The last load error, or null.
  Object? get error => _error;

  /// Saves [user]; every listener then gets the saved profile.
  Future<void> save(AppUser user) => service.saveProfile(user);

  /// Starts listening again, e.g. from an error view's Try again button.
  void refresh() {
    _restart();
    _notify();
  }

  void _restart() {
    _subscription?.cancel();
    _subscription = null;
    _isLoading = true;
    _error = null;
    _listen();
  }

  void _listen() {
    // Only a signed-in student with a verified email has a profile to load
    // (and the rules would refuse anyone else).
    if (_auth != null && (_auth.user == null || !_auth.isVerified)) {
      _isLoading = false;
      return;
    }
    _subscription = service.watchCurrentUser().listen(
      (user) {
        _user = user;
        _isLoading = false;
        _error = null;
        _notify();
      },
      onError: (Object e) {
        _isLoading = false;
        _error = e;
        _notify();
      },
    );
  }

  void _onAuthChanged() {
    final uid = _auth?.user?.uid;
    final verified = _auth?.isVerified ?? false;
    if (uid == _uid && verified == _verified) return;
    _uid = uid;
    _verified = verified;
    // Someone else or nobody is signed in now, or the email was just
    // verified: drop the old profile and start again.
    _user = null;
    _restart();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _auth?.removeListener(_onAuthChanged);
    _subscription?.cancel();
    super.dispose();
  }
}
