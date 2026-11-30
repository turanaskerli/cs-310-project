import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/recommendation.dart';
import '../services/app_services.dart';
import '../services/match_service.dart';

/// The Matches tab's state: the current recommendations, plus loading and
/// error. Owner: Turan.
///
/// It listens to [MatchService.watchRecommendations], so a submitted
/// questionnaire, a new student or a hidden card updates every screen that
/// reads it without a manual refresh. Register it in the app-wide
/// MultiProvider with `ChangeNotifierProvider(create: (_) => MatchesProvider())`.
class MatchesProvider extends ChangeNotifier {
  final MatchService _service;
  StreamSubscription<List<Recommendation>>? _subscription;

  List<Recommendation> _all = const [];
  final Set<String> _hidden = {};
  bool _isLoading = true;
  Object? _error;

  /// Defaults to [AppServices.matches].
  MatchesProvider({MatchService? service})
    : _service = service ?? AppServices.matches {
    _listen();
  }

  MatchService get service => _service;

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
      await _service.dismiss(otherUid);
    } catch (_) {
      _hidden.remove(otherUid);
      notifyListeners();
      rethrow;
    }
  }

  /// Starts listening again, e.g. from the error view's Try again button.
  void refresh() {
    _subscription?.cancel();
    _isLoading = true;
    _error = null;
    notifyListeners();
    _listen();
  }

  void _listen() {
    _subscription = _service.watchRecommendations().listen(
      (list) {
        _all = list;
        // Cards the service has removed no longer need hiding here.
        _hidden.retainWhere((uid) => list.any((m) => m.otherUid == uid));
        _isLoading = false;
        _error = null;
        notifyListeners();
      },
      onError: (Object e) {
        _isLoading = false;
        _error = e;
        notifyListeners();
      },
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
