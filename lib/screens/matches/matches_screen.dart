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

/// Matches. Owner: Turan.
///
/// Screen 11 (tab): suggested roommates as cards, best score first. Swipe a
/// card or tap ✕ to hide it; tap it to open Match detail.
class MatchesScreen extends StatefulWidget {
  /// For a screen tested on its own: the screen then creates its own
  /// [MatchesProvider] around this service instead of using the app-wide one.
  final MatchService? service;

  const MatchesScreen({super.key, this.service});

  @override
  State<MatchesScreen> createState() => _MatchesScreenState();
}

class _MatchesScreenState extends State<MatchesScreen> {
  /// The app-wide provider from `AppProviders`, or one of the screen's own
  /// when [MatchesScreen.service] is given or none is registered.
  late final MatchesProvider _matches;
  late final bool _ownsProvider;

  @override
  void initState() {
    super.initState();
    final shared = widget.service == null
        ? context.read<MatchesProvider?>()
        : null;
    _ownsProvider = shared == null;
    _matches =
        shared ??
        MatchesProvider(service: widget.service ?? AppServices.matches);
  }

  @override
  void dispose() {
    if (_ownsProvider) _matches.dispose();
    super.dispose();
  }

  Future<void> _hide(Recommendation match) async {
    _showMessage('${match.otherSummary.name} is hidden from your matches');
    try {
      await _matches.dismiss(match.otherUid);
    } catch (_) {
      if (mounted) _showMessage('Could not hide ${match.otherSummary.name}');
    }
  }

  void _open(Recommendation match) =>
      Navigator.pushNamed(context, AppRoutes.matchDetail, arguments: match);

  /// Students whose request is on its way, so a double tap sends one.
  final Set<String> _sending = {};

  Future<void> _request(Recommendation match) async {
    if (!_sending.add(match.otherUid)) return;
    final message = await sendMatchRequest(context, match);
    _sending.remove(match.otherUid);
    if (mounted) _showMessage(message);
  }

  /// What the student already has with [match], from the shared
  /// requests and chats; none when they are not loaded.
  MatchRequestState _requestState(
    ConnectionsProvider? connections,
    Recommendation match,
  ) {
    final c = connections?.connectionWith(match.otherUid);
    if (c == null) return MatchRequestState.none;
    if (c.isAccepted) return MatchRequestState.chatting;
    return c.fromUid == match.otherUid
        ? MatchRequestState.received
        : MatchRequestState.sent;
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Matches')),
      body: ListenableBuilder(
        listenable: _matches,
        builder: (context, _) {
          if (_matches.error != null) {
            return ErrorView(
              message:
                  'Could not load your matches. Check your connection and '
                  'try again.',
              onRetry: _matches.refresh,
            );
          }
          if (_matches.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          final matches = _matches.matches;
          if (matches.isEmpty) {
            return const _Message(
              icon: Icons.people_outline,
              title: 'No matches yet',
              text:
                  'Matches appear here when you have finished the '
                  'questionnaire and students with a similar lifestyle have '
                  'too. Students you hide stay hidden.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenPadding,
              0,
              AppSpacing.screenPadding,
              AppSpacing.lg,
            ),
            itemCount: matches.length + 1,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
            itemBuilder: (context, i) {
              if (i == 0) {
                return Text(
                  '${matches.length} suggested roommates, best match first',
                  style: AppTextStyles.bodySmall,
                );
              }
              final match = matches[i - 1];
              final connections = context.watch<ConnectionsProvider?>();
              return Dismissible(
                key: ValueKey(match.otherUid),
                direction: DismissDirection.endToStart,
                onDismissed: (_) => _hide(match),
                background: const _HideBackground(),
                child: MatchCard(
                  match: match,
                  onOpen: () => _open(match),
                  onHide: () => _hide(match),
                  onRequest: () => _request(match),
                  requestState: _requestState(connections, match),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _HideBackground extends StatelessWidget {
  const _HideBackground();

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppSpacing.radius),
      ),
      child: Text(
        'Hide',
        style: AppTextStyles.button.copyWith(color: AppColors.error),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;

  const _Message({required this.icon, required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: AppColors.textSecondary),
            const SizedBox(height: AppSpacing.lg),
            Text(
              title,
              style: AppTextStyles.heading,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              text,
              style: AppTextStyles.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
