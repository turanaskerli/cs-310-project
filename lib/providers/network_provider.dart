import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/app_services.dart';
import '../services/network_service.dart';
import 'auth_provider.dart';

/// Whether the app is offline, for the banner on every screen. Owner: Arda.
///
/// It is registered in `AppProviders` and follows [AuthProvider]: it listens
/// only while a student with a verified email is signed in, because only then
/// is there saved data on screen that can be out of date.
class NetworkProvider extends ChangeNotifier {
  final NetworkService? _fixedService;
  final AuthProvider? _auth;

  /// How long the connection must be gone before [isOffline] turns true.
  /// Firestore always answers from the cache first, so without this the
  /// banner would flash each time the app opens.
  final Duration delay;

  String? _uid;
  bool _verified = false;
  bool _isOffline = false;
  bool _disposed = false;
  Timer? _timer;
  StreamSubscription<bool>? _subscription;

  /// [service] defaults to [AppServices.network].
  NetworkProvider({
    NetworkService? service,
    AuthProvider? auth,
    this.delay = const Duration(seconds: 3),
  }) : _fixedService = service,
       _auth = auth {
    _uid = auth?.user?.uid;
    _verified = auth?.isVerified ?? false;
    auth?.addListener(_onAuthChanged);
    _listen();
  }

  bool get isOffline => _isOffline;

  void _listen() {
    if (_auth != null && (_auth.user == null || !_auth.isVerified)) return;
    _subscription = (_fixedService ?? AppServices.network).watchOnline().listen(
      _onChanged,
      // A refused read says nothing about the connection.
      onError: (Object _) => _onChanged(true),
    );
  }

  void _onChanged(bool online) {
    if (online) {
      _timer?.cancel();
      _timer = null;
      _setOffline(false);
    } else if (!_isOffline) {
      _timer ??= Timer(delay, () {
        _timer = null;
        _setOffline(true);
      });
    }
  }

  void _setOffline(bool offline) {
    if (_disposed || offline == _isOffline) return;
    _isOffline = offline;
    notifyListeners();
  }

  void _onAuthChanged() {
    final uid = _auth?.user?.uid;
    final verified = _auth?.isVerified ?? false;
    if (uid == _uid && verified == _verified) return;
    _uid = uid;
    _verified = verified;
    _stop();
    _setOffline(false);
    _listen();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _subscription?.cancel();
    _subscription = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _auth?.removeListener(_onAuthChanged);
    _stop();
    super.dispose();
  }
}
