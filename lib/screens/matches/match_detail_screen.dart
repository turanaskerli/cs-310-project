import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/recommendation.dart';
import '../../providers/connections_provider.dart';
import '../../providers/matches_provider.dart';
import '../../services/app_services.dart';
import '../../services/match_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_routes.dart';
import '../../utils/app_spacing.dart';
import '../../utils/app_text_styles.dart';
import '../../widgets/matches/match_card.dart';
import '../../widgets/matches/send_request.dart';
import '../../widgets/state_views.dart';
import 'report_block_screen.dart';

/// Match detail. Owner: Turan.
///
/// Screen 15: the full profile of one match with the reasons for the score
/// and side-by-side trait bars, plus Send request and Report or block.
/// Opened from Matches with the [Recommendation] as the route argument.
///
/// It uses the app-wide [MatchesProvider], so blocking someone here also
/// hides their card on Matches at once.
class MatchDetailScreen extends StatefulWidget {
  /// For a screen tested on its own: used instead of the app-wide
  /// [MatchesProvider]. Defaults to [AppServices.matches] when neither is
  /// there.
  final MatchService? service;

  const MatchDetailScreen({super.key, this.service});

  @override
  State<MatchDetailScreen> createState() => _MatchDetailScreenState();
}

class _MatchDetailScreenState extends State<MatchDetailScreen> {
  /// The app-wide matches state, when the screen runs inside the app.
  MatchesProvider? _matches;
  late MatchService _service;
  Recommendation? _match;
  Future<List<TraitComparison>>? _comparison;
  bool _sending = false;
  bool _blocking = false;

  @override
  void initState() {
    super.initState();
    _matches = widget.service == null ? context.read<MatchesProvider?>() : null;
    _service = widget.service ?? _matches?.service ?? AppServices.matches;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_match != null) return;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Recommendation) {
      _match = args;
      // The match usually carries its comparison; load it if it does not.
      _comparison = args.comparison.isNotEmpty
          ? Future.value(args.comparison)
          : _service.getComparison(args.otherUid);
    }
  }

  /// Loads the comparison again after it failed.
  void _retryComparison() => setState(() {
    _comparison = _service.getComparison(_match!.otherUid);
  });

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _sendRequest() async {
    setState(() => _sending = true);
    final message = await sendMatchRequest(context, _match!);
    if (!mounted) return;
    setState(() => _sending = false);
    _showMessage(message);
  }

  /// Opens Report or block. If the user blocked this student, hides them
  /// from Matches and goes back there.
  Future<void> _openReport() async {
    final match = _match!;
    final result = await Navigator.pushNamed<Object?>(
      context,
      AppRoutes.reportBlock,
      arguments: match,
    );
    if (result is! ReportBlockResult || !result.isBlocked || !mounted) return;
    setState(() => _blocking = true);
    try {
      // Through the provider when there is one, so the card leaves Matches
      // at once.
      final matches = _matches;
      if (matches != null) {
        await matches.dismiss(match.otherUid);
      } else {
        await _service.dismiss(match.otherUid);
      }
    } catch (_) {
      // The block itself is saved, and blocked students are left out of
      // matches, so the card still goes away once the list updates.
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('${match.otherSummary.name} is blocked')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final match = _match;
    if (match == null) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyView(
          icon: Icons.person_off_outlined,
          title: 'Match not available',
          message:
              'This student is no longer in your matches. Go back to see '
              'your current matches.',
          actionLabel: 'Back to Matches',
          onAction: () => Navigator.maybePop(context),
        ),
      );
    }

    final s = match.otherSummary;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenPadding,
                  0,
                  AppSpacing.screenPadding,
                  AppSpacing.lg,
                ),
                children: [
                  _Header(match: match),
                  const SizedBox(height: AppSpacing.lg),
                  _Section(
                    title: 'Why you match',
                    children: [
                      if (match.reasons.isEmpty)
                        const Text(
                          'Your answers are similar overall.',
                          style: AppTextStyles.bodySmall,
                        ),
                      for (final reason in match.reasons)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                          child: MatchReason(text: reason),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  FutureBuilder<List<TraitComparison>>(
                    future: _comparison,
                    builder: (context, snapshot) => _Comparison(
                      otherName: s.name.split(' ').first,
                      traits: snapshot.data,
                      failed: snapshot.hasError,
                      onRetry: _retryComparison,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenPadding,
                AppSpacing.sm,
                AppSpacing.screenPadding,
                AppSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _RequestButton(
                    state: matchRequestState(
                      context.watch<ConnectionsProvider?>(),
                      match.otherUid,
                    ),
                    onPressed: _sending || _blocking ? null : _sendRequest,
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.error,
                    ),
                    onPressed: _blocking ? null : _openReport,
                    child: const Text('Report or block'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Send request, or what the student already has with this match: a sent
/// request (disabled), one to answer, or a chat.
class _RequestButton extends StatelessWidget {
  final MatchRequestState state;
  final VoidCallback? onPressed;

  const _RequestButton({required this.state, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    if (state == MatchRequestState.none) {
      return FilledButton(
        onPressed: onPressed,
        child: const Text('Send request'),
      );
    }
    return FilledButton.tonal(
      // Tapping still says what is there and where.
      onPressed: state == MatchRequestState.sent ? null : onPressed,
      child: Text(state.label),
    );
  }
}

class _Header extends StatelessWidget {
  final Recommendation match;

  const _Header({required this.match});

  @override
  Widget build(BuildContext context) {
    final s = match.otherSummary;
    return Row(
      children: [
        MatchAvatar(photoUrl: s.photoUrl, name: s.name, size: 72),
        const SizedBox(width: AppSpacing.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.name, style: AppTextStyles.title),
              const SizedBox(height: AppSpacing.xs),
              Text(
                s.year > 0 ? '${s.program} · Year ${s.year}' : s.program,
                style: AppTextStyles.bodySmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppSpacing.sm),
                ),
                child: Text(
                  '${match.score}% match',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: AppTextStyles.heading),
            const SizedBox(height: AppSpacing.md),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Two bars per trait: the user's own value and the match's, on the 1–5
/// scale the matching engine uses.
class _Comparison extends StatelessWidget {
  final String otherName;

  /// Null while loading.
  final List<TraitComparison>? traits;

  /// Loading the comparison failed; [onRetry] tries again.
  final bool failed;
  final VoidCallback onRetry;

  const _Comparison({
    required this.otherName,
    required this.traits,
    required this.failed,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final traits = this.traits;
    return _Section(
      title: 'How you compare',
      children: [
        Row(
          children: [
            const _Legend(label: 'You', color: AppColors.primary),
            const SizedBox(width: AppSpacing.sm),
            _Legend(label: otherName, color: AppColors.accent),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (failed) ...[
          const Text(
            'Could not load the comparison. Check your connection and try '
            'again.',
            style: AppTextStyles.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.sm),
          Center(
            child: OutlinedButton(
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
          ),
        ] else if (traits == null)
          const Center(child: CircularProgressIndicator())
        else if (traits.isEmpty)
          const Text(
            'No answers to compare yet.',
            style: AppTextStyles.bodySmall,
            textAlign: TextAlign.center,
          )
        else
          for (final t in traits) ...[
            Text(t.label, style: AppTextStyles.caption),
            const SizedBox(height: AppSpacing.xs),
            _Bar(value: t.mine, color: AppColors.primary),
            const SizedBox(height: AppSpacing.xs),
            _Bar(value: t.theirs, color: AppColors.accent),
            const SizedBox(height: AppSpacing.md),
          ],
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  final String label;
  final Color color;

  const _Legend({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppSpacing.lg),
      ),
      child: Text(
        label,
        style: AppTextStyles.caption.copyWith(color: AppColors.surface),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  final double value;
  final Color color;

  const _Bar({required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSpacing.xs),
      child: LinearProgressIndicator(
        value: (value / 5).clamp(0, 1),
        minHeight: 6,
        color: color,
        backgroundColor: AppColors.border,
      ),
    );
  }
}
