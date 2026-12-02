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
/// it listens only while someone is signed in, and starts again from scratch
/// when another student signs in. A screen tested on its own creates its own
/// from a mock service instead.
class MatchesProvider extends ChangeNotifier {
  final MatchService? _fixedService;
  final AuthProvider? _auth;
  String? _uid;
  bool _disposed = false;
  StreamSubscription<List<Recommendation>>? _subscription;

  List<Recommendation> _all = const [];
  final Set<String> _hidden = {};
  bool _isLoading = true;
  Object? _error;

  /// [service] defaults to [AppServices.matches]. With [auth], the list
  /// follows who is signed in.
  MatchesProvider({MatchService? service, AuthProvider? auth})
    : _fixedService = service,
      _auth = auth {
    _uid = auth?.user?.uid;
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
    _subscription?.cancel();
    _isLoading = true;
    _error = null;
    _listen();
    _notify();
  }

  void _listen() {
    // Matches belong to a signed-in student; while nobody is signed in there
    // is nothing to load.
    if (_auth != null && _auth.user == null) {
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
        _isLoading = false;
        _error = e;
        _notify();
      },
    );
  }

  void _onAuthChanged() {
    final uid = _auth?.user?.uid;
    if (uid == _uid) return; // e.g. only the email was verified
    _uid = uid;
    // Someone else, or nobody, is signed in now: drop the old list.
    _subscription?.cancel();
    _subscription = null;
    _all = const [];
    _hidden.clear();
    _isLoading = true;
    _error = null;
    _listen();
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
