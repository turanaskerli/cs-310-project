import 'package:flutter/foundation.dart';

import '../models/answer_set.dart';
import '../models/question.dart';
import '../services/app_services.dart';
import '../services/questionnaire_service.dart';
import 'auth_provider.dart';

/// The questionnaire's shared state: the questions and the signed-in
/// student's saved answers, plus loading and error. Owner: Turan.
///
/// Questionnaire, Dealbreakers and Review and submit all read and save
/// through this one provider, so a draft saved on one page is what the next
/// page shows, and submitting marks the answers as final everywhere.
/// Matching then runs on the submitted answers, and [MatchesProvider] picks
/// the new list up from its live stream without a manual refresh.
///
/// It is registered app-wide in `AppProviders` and follows [AuthProvider]:
/// when someone else signs in, the previous student's answers are dropped.
/// A screen tested on its own creates its own from a mock service instead.
class QuestionnaireProvider extends ChangeNotifier {
  final QuestionnaireService? _fixedService;
  final AuthProvider? _auth;
  String? _uid;
  bool _disposed = false;

  List<QuestionSection>? _sections;
  AnswerSet? _answers;
  bool _isLoading = false;
  Object? _error;

  /// Counts loads, so an answer that arrives after a newer load (or after
  /// another student signed in) is ignored.
  int _loadId = 0;

  /// [service] defaults to [AppServices.questionnaire]. With [auth], the
  /// saved answers follow who is signed in.
  QuestionnaireProvider({QuestionnaireService? service, AuthProvider? auth})
    : _fixedService = service,
      _auth = auth {
    _uid = auth?.user?.uid;
    auth?.addListener(_onAuthChanged);
  }

  QuestionnaireService get service =>
      _fixedService ?? AppServices.questionnaire;

  /// Every section in display order, dealbreakers included; null until the
  /// first [load] finishes.
  List<QuestionSection>? get sections => _sections;

  /// The saved answers (draft or submitted), or null if there are none yet.
  AnswerSet? get answers => _answers;

  /// True once the student has submitted the questionnaire.
  bool get isSubmitted => _answers != null && !_answers!.isDraft;

  bool get isLoading => _isLoading;

  /// The last load error, or null.
  Object? get error => _error;

  /// Loads the questions (once) and the latest saved answers. Never throws:
  /// a failure is kept in [error] for the screen's error view.
  Future<void> load() async {
    final id = ++_loadId;
    // No notification here: screens call this from initState, during a
    // build. Listeners hear about it once the load finishes.
    _isLoading = true;
    _error = null;
    try {
      final sections = _sections ?? await service.getQuestions();
      final saved = await service.getMyAnswers();
      if (id != _loadId || _disposed) return;
      _sections = sections;
      _answers = saved;
    } catch (e) {
      if (id != _loadId || _disposed) return;
      _error = e;
    }
    _isLoading = false;
    _notify();
  }

  /// Saves unfinished answers; merges with the ones saved before. Throws if
  /// saving fails, so the screen can say so.
  Future<void> saveDraft(
    Map<String, num?> answers, {
    List<String>? dealbreakers,
  }) async {
    await service.saveDraft(answers, dealbreakers: dealbreakers);
    final before = _answers ?? const AnswerSet();
    _answers = before.copyWith(
      answers: {...before.answers, ...answers},
      dealbreakers: dealbreakers,
      isDraft: true,
    );
    _notify();
  }

  /// Submits the finished questionnaire, which starts matching. Throws if
  /// saving fails.
  Future<void> submit(
    Map<String, num?> answers,
    List<String> dealbreakers,
  ) async {
    await service.saveAnswers(answers, dealbreakers);
    _answers = AnswerSet(
      answers: Map.of(answers),
      dealbreakers: List.of(dealbreakers),
      isDraft: false,
    );
    _notify();
  }

  void _onAuthChanged() {
    final uid = _auth?.user?.uid;
    if (uid == _uid) return;
    _uid = uid;
    // Another student, or nobody: forget the old answers. The questions are
    // the same for everyone, so they stay.
    _loadId++;
    _answers = null;
    _error = null;
    _isLoading = false;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _auth?.removeListener(_onAuthChanged);
    super.dispose();
  }
}
