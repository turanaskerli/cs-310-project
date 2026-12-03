import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/recommendation.dart';
import '../services/app_services.dart';
import '../services/match_service.dart';
import 'auth_provider.dart';

/// The Matches tab's state: the current recommendations, plus loading and
/// error. Owner: Turan.
///
/// It listens to [MatchService.watchRecommendations], so a submitted
/// questionnaire, a new student or a hidden card updates every screen that
/// reads it without a manual refresh.
///
/// It is registered app-wide in `AppProviders` and follows [AuthProvider]:
/// it listens only while a student with a verified email is signed in (the
/// security rules refuse everyone else), and starts again from scratch when
/// another student signs in or the email gets verified. A screen tested on
/// its own creates its own from a mock service instead.
class MatchesProvider extends ChangeNotifier {
  final MatchService? _fixedService;
  final AuthProvider? _auth;
  String? _uid;
  bool _verified = false;
  bool _disposed = false;

  /// Whether the current listen already retried once after an error.
  bool _retried = false;
  Timer? _retryTimer;

  /// How long to wait before retrying a failed first load once. Just after
  /// the email is verified, the first reads can still carry the old sign-in
  /// token and be refused; a moment later the new token is in use.
  final Duration retryDelay;
  StreamSubscription<List<Recommendation>>? _subscription;

  List<Recommendation> _all = const [];
  final Set<String> _hidden = {};
  bool _isLoading = true;
  Object? _error;

  /// [service] defaults to [AppServices.matches]. With [auth], the list
  /// follows who is signed in.
  MatchesProvider({
    MatchService? service,
    AuthProvider? auth,
    this.retryDelay = const Duration(seconds: 2),
  }) : _fixedService = service,
       _auth = auth {
    _uid = auth?.user?.uid;
    _verified = auth?.isVerified ?? false;
    auth?.addListener(_onAuthChanged);
    _listen();
  }

  MatchService get service => _fixedService ?? AppServices.matches;

  /// True until the first list arrives, and again while retrying.
  bool get isLoading => _isLoading;

  /// The last load error, or null.
  Object? get error => _error;

  /// The matches to show, best first, without the ones hidden on this phone
  /// that the service has not removed yet.
  List<Recommendation> get matches =>
      _all.where((m) => !_hidden.contains(m.otherUid)).toList();

  /// Hides [otherUid] at once, then saves it. If saving fails, the card comes
  /// back and the error is rethrown so the screen can say so.
  Future<void> dismiss(String otherUid) async {
    _hidden.add(otherUid);
    notifyListeners();
    try {
      await service.dismiss(otherUid);
    } catch (_) {
      _hidden.remove(otherUid);
      _notify();
      rethrow;
    }
  }

  /// Starts listening again, e.g. from the error view's Try again button.
  void refresh() {
    _restart();
    _notify();
  }

  void _restart() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _subscription?.cancel();
    _subscription = null;
    _retried = false;
    _isLoading = true;
    _error = null;
    _listen();
  }

  void _listen() {
    // Matches belong to a signed-in student with a verified email; before
    // that there is nothing to load (and the rules would refuse it).
    if (_auth != null && (_auth.user == null || !_auth.isVerified)) {
      _isLoading = false;
      return;
    }
    _subscription = service.watchRecommendations().listen(
      (list) {
        _all = list;
        // Cards the service has removed no longer need hiding here.
        _hidden.retainWhere((uid) => list.any((m) => m.otherUid == uid));
        _isLoading = false;
        _error = null;
        _notify();
      },
      onError: (Object e) {
        // A first failure retries once by itself before the error view
        // shows; the list stays loading meanwhile.
        if (!_retried && _all.isEmpty) {
          _retried = true;
          _subscription?.cancel();
          _subscription = null;
          _retryTimer = Timer(retryDelay, () {
            _retryTimer = null;
            if (!_disposed) _listen();
          });
          return;
        }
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
    // verified: drop the old list and start again.
    _all = const [];
    _hidden.clear();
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
    _retryTimer?.cancel();
    _subscription?.cancel();
    super.dispose();
  }
}
