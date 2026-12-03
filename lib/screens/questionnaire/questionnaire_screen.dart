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

/// Questionnaire. Owner: Turan.
///
/// Screen 8: one section per page with a progress bar, Back/Next and Save
/// draft. Previously saved answers are filled in, so it also works as Edit
/// answers. The dealbreakers section has its own screen, which comes next.
///
/// Changes are also saved as a draft without asking: on Next, when the app
/// goes to the background and when the screen closes. A draft reopens on the
/// first page that is not finished yet.
class QuestionnaireScreen extends StatefulWidget {
  /// For a screen tested on its own: used instead of the app-wide
  /// [QuestionnaireProvider].
  final QuestionnaireService? service;

  const QuestionnaireScreen({super.key, this.service});

  @override
  State<QuestionnaireScreen> createState() => _QuestionnaireScreenState();
}

class _QuestionnaireScreenState extends State<QuestionnaireScreen>
    with WidgetsBindingObserver {
  static const _dealbreakersSection = 'dealbreakers';

  /// The app-wide questionnaire state from `AppProviders`, or one of the
  /// screen's own when [QuestionnaireScreen.service] is given or none is registered.
  late final QuestionnaireProvider _questionnaire;
  late final bool _ownsProvider;

  List<QuestionSection>? _sections;

  /// All sections, including dealbreakers, so the counter reads "of 9".
  int _totalSections = 0;
  final Map<String, num?> _answers = {};
  int _page = 0;
  Object? _loadError;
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
    setState(() => _loadError = null);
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
    setState(() {
      _totalSections = sections.length;
      _sections = sections.where((s) => s.id != _dealbreakersSection).toList();
      if (saved != null) _answers.addAll(saved.answers);
      if (saved != null && saved.isDraft) {
        // Continue where the student stopped.
        final firstUnfinished = _sections!.indexWhere(
          (s) => !_isPageComplete(s),
        );
        if (firstUnfinished > 0) _page = firstUnfinished;
      }
    });
  }

  bool _isPageComplete(QuestionSection section) => section.questions
      .where((q) => !q.optional)
      .every((q) => _answers.containsKey(q.id));

  void _setAnswer(String questionId, num? value) => setState(() {
    _answers[questionId] = value;
    _unsaved = true;
  });

  /// Saves unsaved answers in the background, without a message. If it
  /// fails, the answers stay unsaved and the next save tries again.
  void _autosave() {
    if (!_unsaved || _sections == null) return;
    _unsaved = false;
    _questionnaire.saveDraft(Map.of(_answers)).catchError((Object _) {
      _unsaved = true;
    });
  }

  Future<void> _saveDraft({bool showMessage = true}) async {
    setState(() => _saving = true);
    try {
      _unsaved = false;
      await _questionnaire.saveDraft(Map.of(_answers));
      if (mounted && showMessage) _showMessage('Draft saved');
    } catch (_) {
      _unsaved = true;
      if (mounted) _showMessage('Could not save your answers. Try again.');
      rethrow;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _next() async {
    final sections = _sections!;
    if (_page < sections.length - 1) {
      _autosave();
      setState(() => _page++);
      return;
    }
    try {
      await _saveDraft(showMessage: false);
    } catch (_) {
      return;
    }
    if (mounted) Navigator.pushNamed(context, AppRoutes.dealbreakers);
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final sections = _sections;
    if (sections == null || sections.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Questionnaire')),
        body: _loadError != null
            ? ErrorView(
                message:
                    'Could not load the questions. Check your connection '
                    'and try again.',
                onRetry: _load,
              )
            : sections == null
            ? const LoadingView(message: 'Loading the questions...')
            : EmptyView(
                icon: Icons.quiz_outlined,
                title: 'No questions yet',
                message:
                    'The questionnaire is not available right now. Try '
                    'again later.',
                actionLabel: 'Try again',
                onAction: _load,
              ),
      );
    }

    final section = sections[_page];
    final complete = _isPageComplete(section);
    return Scaffold(
      appBar: AppBar(
        title: Text(section.title),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => _saveDraft().catchError((_) {}),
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
            child: SectionProgress(number: _page + 1, total: _totalSections),
          ),
          Expanded(
            child: ListView(
              // A new key per section starts each page at the top.
              key: ValueKey(section.id),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenPadding,
                0,
                AppSpacing.screenPadding,
                AppSpacing.lg,
              ),
              children: [
                for (final q in section.questions) ...[
                  QuestionCard(
                    question: q,
                    answered: _answers.containsKey(q.id),
                    value: _answers[q.id],
                    onChanged: (v) => _setAnswer(q.id, v),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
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
                  'Answer every question on this page to continue',
                  style: AppTextStyles.caption,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              Row(
                children: [
                  if (_page > 0) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => setState(() => _page--),
                        child: const Text('Back'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                  ],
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
}
