import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/question.dart';
import '../../providers/questionnaire_provider.dart';
import '../../services/app_services.dart';
import '../../services/questionnaire_service.dart';
import '../../utils/app_routes.dart';
import '../../utils/app_spacing.dart';
import '../../utils/app_text_styles.dart';
import '../../widgets/questionnaire/question_card.dart';
import '../../widgets/questionnaire/section_progress.dart';
import '../../widgets/state_views.dart';

/// Dealbreakers. Owner: Turan.
///
/// Screen 9, the last questionnaire section: whether the student smokes,
/// vapes or has overnight guests, then which of these they would refuse in a
/// roommate. "None of these" clears the other choices.
///
/// Changes are also saved as a draft without asking, when the app goes to the
/// background and when the screen closes.
class DealbreakersScreen extends StatefulWidget {
  /// For a screen tested on its own: used instead of the app-wide
  /// [QuestionnaireProvider].
  final QuestionnaireService? service;

  const DealbreakersScreen({super.key, this.service});

  @override
  State<DealbreakersScreen> createState() => _DealbreakersScreenState();
}

class _DealbreakersScreenState extends State<DealbreakersScreen>
    with WidgetsBindingObserver {
  static const _sectionId = 'dealbreakers';

  /// The app-wide questionnaire state from `AppProviders`, or one of the
  /// screen's own when [DealbreakersScreen.service] is given or none is registered.
  late final QuestionnaireProvider _questionnaire;
  late final bool _ownsProvider;

  QuestionSection? _section;
  int _totalSections = 0;
  final Map<String, num?> _answers = {};
  final Set<String> _dealbreakers = {};

  /// "None of these" is a choice of its own, so an empty list can mean either
  /// "not answered" or "nothing is a dealbreaker".
  bool _noneChosen = false;
  Object? _loadError;

  /// The questions loaded, but there is no dealbreakers section.
  bool _missing = false;
  bool _saving = false;

  /// True when some answers are not saved yet.
  bool _unsaved = false;

  @override
  void initState() {
    super.initState();
    final shared = widget.service == null
        ? context.read<QuestionnaireProvider?>()
        : null;
    _ownsProvider = shared == null;
    _questionnaire =
        shared ??
        QuestionnaireProvider(
          service: widget.service ?? AppServices.questionnaire,
        );
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _autosave();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autosave();
    if (_ownsProvider) _questionnaire.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loadError = null;
      _missing = false;
    });
    await _questionnaire.load();
    if (!mounted) return;
    final sections = _questionnaire.sections;
    final saved = _questionnaire.answers;
    final error = _questionnaire.error;
    if (error != null || sections == null) {
      setState(
        () => _loadError = error ?? StateError('The questions did not load.'),
      );
      return;
    }
    final section = sections.where((s) => s.id == _sectionId).firstOrNull;
    if (section == null) {
      setState(() => _missing = true);
      return;
    }
    setState(() {
      _totalSections = sections.length;
      _section = section;
      if (saved != null) {
        _answers.addAll(saved.answers);
        _dealbreakers.addAll(saved.dealbreakers);
        _noneChosen =
            saved.dealbreakers.isEmpty &&
            _attributeQuestions.any((q) => saved.answers.containsKey(q.id));
      }
    });
  }

  List<Question> get _attributeQuestions => [
    for (final q in _section?.questions ?? const <Question>[])
      if (!q.isDealbreakerSelection) q,
  ];

  Question? get _selectionQuestion {
    for (final q in _section?.questions ?? const <Question>[]) {
      if (q.isDealbreakerSelection) return q;
    }
    return null;
  }

  bool get _isComplete =>
      _attributeQuestions
          .where((q) => !q.optional)
          .every((q) => _answers.containsKey(q.id)) &&
      (_dealbreakers.isNotEmpty || _noneChosen);

  void _setAnswer(String questionId, num? value) => setState(() {
    _answers[questionId] = value;
    _unsaved = true;
  });

  void _toggle(QuestionOption option) {
    setState(() {
      _unsaved = true;
      if (option.exclusive) {
        _noneChosen = !_noneChosen;
        if (_noneChosen) _dealbreakers.clear();
        return;
      }
      final key = option.stringValue!;
      _noneChosen = false;
      if (!_dealbreakers.remove(key)) _dealbreakers.add(key);
    });
  }

  /// Saves this page's answers and the dealbreaker choices as a draft.
  Future<void> _saveDraftNow() => _questionnaire.saveDraft({
    for (final q in _attributeQuestions)
      if (_answers.containsKey(q.id)) q.id: _answers[q.id],
  }, dealbreakers: _dealbreakers.toList());

  /// Saves unsaved answers in the background, without a message. If it
  /// fails, the answers stay unsaved and the next save tries again.
  void _autosave() {
    if (!_unsaved || _section == null) return;
    _unsaved = false;
    _saveDraftNow().catchError((Object _) {
      _unsaved = true;
    });
  }

  Future<bool> _save({bool showMessage = true}) async {
    setState(() => _saving = true);
    try {
      _unsaved = false;
      await _saveDraftNow();
      if (mounted && showMessage) _showMessage('Draft saved');
      return true;
    } catch (_) {
      _unsaved = true;
      if (mounted) _showMessage('Could not save your answers. Try again.');
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _next() async {
    if (await _save(showMessage: false) && mounted) {
      Navigator.pushNamed(context, AppRoutes.reviewSubmit);
    }
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final section = _section;
    if (section == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Dealbreakers')),
        body: _loadError != null
            ? ErrorView(
                message:
                    'Could not load the questions. Check your connection '
                    'and try again.',
                onRetry: _load,
              )
            : _missing
            ? EmptyView(
                icon: Icons.quiz_outlined,
                title: 'No dealbreaker questions',
                message:
                    'This part of the questionnaire is not available right '
                    'now. Try again later.',
                actionLabel: 'Try again',
                onAction: _load,
              )
            : const LoadingView(message: 'Loading the questions...'),
      );
    }

    final selection = _selectionQuestion;
    final complete = _isComplete;
    return Scaffold(
      appBar: AppBar(
        title: Text(section.title),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('Save draft'),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenPadding,
              0,
              AppSpacing.screenPadding,
              AppSpacing.md,
            ),
            child: SectionProgress(
              number: _totalSections,
              total: _totalSections,
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenPadding,
                0,
                AppSpacing.screenPadding,
                AppSpacing.lg,
              ),
              children: [
                for (final q in _attributeQuestions) ...[
                  QuestionCard(
                    question: q,
                    answered: _answers.containsKey(q.id),
                    value: _answers[q.id],
                    onChanged: (v) => _setAnswer(q.id, v),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (selection != null) _selectionCard(selection),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenPadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!complete) ...[
                const Text(
                  'Answer every question and pick at least one option',
                  style: AppTextStyles.caption,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.maybePop(context),
                      child: const Text('Back'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: FilledButton(
                      onPressed: complete && !_saving ? _next : null,
                      child: const Text('Next'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _selectionCard(Question question) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              question.text,
              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: AppSpacing.md),
            for (final option in question.options)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: OptionTile(
                  label: option.label,
                  checkbox: true,
                  selected: option.exclusive
                      ? _noneChosen
                      : _dealbreakers.contains(option.stringValue),
                  onTap: () => _toggle(option),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
