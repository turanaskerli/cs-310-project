import 'package:flutter/material.dart';

import '../../models/connection.dart';
import '../../providers/connections_provider.dart';
import '../../services/connection_service.dart';
import '../../services/online_action.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_spacing.dart';
import '../../utils/app_text_styles.dart';
import '../../widgets/matches/match_card.dart';
import '../../widgets/state_views.dart';

/// Requests. Owner: Arda.
///
/// Screen 12 (tab): roommate requests in two tabs. Incoming requests can be
/// accepted, which opens a chat, or declined; outgoing ones can be
/// cancelled. Swiping a card left declines or cancels it, after a
/// confirmation.
///
/// The lists come from the app-wide [ConnectionsProvider], so a request sent
/// from Matches, or one another student sends, shows up here at once.
class RequestsScreen extends StatefulWidget {
  /// Shows this service through a [ConnectionsProvider] of its own instead
  /// of the app-wide one, e.g. a mock in a screen test.
  final ConnectionService? service;

  const RequestsScreen({super.key, this.service});

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen> {
  late final ConnectionsProvider _connections;
  late final bool _ownsProvider;

  @override
  void initState() {
    super.initState();
    final lookup = connectionsFor(context, service: widget.service);
    _connections = lookup.provider;
    _ownsProvider = lookup.owned;
    _connections.start();
  }

  @override
  void dispose() {
    if (_ownsProvider) _connections.dispose();
    super.dispose();
  }

  String _nameOf(Connection c) => c.otherSummary(_connections.currentUid).name;

  /// Runs [action] (the provider takes the card off the list at once and
  /// puts it back if it fails), then shows [done], or [failed]
  /// and what to do about it.
  Future<void> _answer(
    Connection c,
    Future<void> Function(Connection c) action, {
    required String done,
    required String failed,
  }) async {
    try {
      await action(c);
      _showMessage(done);
    } catch (e) {
      _showMessage(failureMessage(failed, e));
    }
  }

  void _accept(Connection c) => _answer(
    c,
    _connections.accept,
    done: 'You and ${_nameOf(c)} are connected. Say hi in Chats!',
    failed: 'Could not accept the request.',
  );

  void _decline(Connection c) => _answer(
    c,
    _connections.decline,
    done: 'Request from ${_nameOf(c)} declined',
    failed: 'Could not decline the request.',
  );

  void _cancel(Connection c) => _answer(
    c,
    _connections.cancel,
    done: 'Request to ${_nameOf(c)} cancelled',
    failed: 'Could not cancel the request.',
  );

  Future<bool> _confirmDecline(Connection c) => _confirm(
    title: "Decline ${_nameOf(c)}'s request?",
    text: 'The request is removed and no chat is opened.',
    action: 'Decline',
  );

  Future<bool> _confirmCancel(Connection c) => _confirm(
    title: 'Cancel your request to ${_nameOf(c)}?',
    text: 'You can send a new one later from Matches.',
    action: 'Cancel request',
  );

  Future<bool> _confirm({
    required String title,
    required String text,
    required String action,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  static String _tabLabel(String name, List<Connection>? list) =>
      list == null || list.isEmpty ? name : '$name (${list.length})';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _connections,
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final incoming = _connections.incoming;
    final outgoing = _connections.outgoing;
    final myUid = _connections.currentUid;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Requests'),
          bottom: TabBar(
            tabs: [
              Tab(text: _tabLabel('Incoming', incoming)),
              Tab(text: _tabLabel('Outgoing', outgoing)),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _RequestList(
              requests: incoming,
              error: _connections.incomingError,
              onRetry: _connections.refresh,
              myUid: myUid,
              emptyIcon: Icons.inbox_outlined,
              emptyTitle: 'No new requests',
              emptyText:
                  'When another student sends you a roommate request, it '
                  'shows up here.',
              swipeLabel: 'Decline',
              confirmSwipe: _confirmDecline,
              onSwiped: _decline,
              actionsBuilder: (c) => [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      if (await _confirmDecline(c)) _decline(c);
                    },
                    child: const Text('Decline'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: FilledButton(
                    onPressed: () => _accept(c),
                    child: const Text('Accept'),
                  ),
                ),
              ],
            ),
            _RequestList(
              requests: outgoing,
              error: _connections.outgoingError,
              onRetry: _connections.refresh,
              myUid: myUid,
              emptyIcon: Icons.send_outlined,
              emptyTitle: 'No pending requests',
              emptyText:
                  'Send a request from a match to get to know them. It waits '
                  'here until they answer.',
              swipeLabel: 'Cancel',
              confirmSwipe: _confirmCancel,
              onSwiped: _cancel,
              actionsBuilder: (c) => [
                Expanded(
                  child: Text(
                    'Waiting for a reply',
                    style: AppTextStyles.bodySmall,
                  ),
                ),
                // The theme makes buttons full width, so it needs a bound.
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      if (await _confirmCancel(c)) _cancel(c);
                    },
                    child: const Text('Cancel request'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One tab: a loading spinner, an error, an empty message or the cards.
class _RequestList extends StatelessWidget {
  final List<Connection>? requests;
  final Object? error;
  final VoidCallback onRetry;
  final String myUid;
  final IconData emptyIcon;
  final String emptyTitle;
  final String emptyText;
  final String swipeLabel;
  final Future<bool> Function(Connection) confirmSwipe;
  final void Function(Connection) onSwiped;
  final List<Widget> Function(Connection) actionsBuilder;

  const _RequestList({
    required this.requests,
    required this.error,
    required this.onRetry,
    required this.myUid,
    required this.emptyIcon,
    required this.emptyTitle,
    required this.emptyText,
    required this.swipeLabel,
    required this.confirmSwipe,
    required this.onSwiped,
    required this.actionsBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final list = requests;
    if (error != null && list == null) {
      return ErrorView(
        message:
            'Could not load your requests. Check your connection and try '
            'again.',
        onRetry: onRetry,
      );
    }
    if (list == null) return const LoadingView();
    if (list.isEmpty) {
      return _Message(icon: emptyIcon, title: emptyTitle, text: emptyText);
    }
    final now = DateTime.now();
    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.screenPadding),
      itemCount: list.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
      itemBuilder: (context, i) {
        final c = list[i];
        return Dismissible(
          key: ValueKey(c.id),
          direction: DismissDirection.endToStart,
          confirmDismiss: (_) => confirmSwipe(c),
          onDismissed: (_) => onSwiped(c),
          background: _SwipeBackground(label: swipeLabel),
          child: _RequestCard(
            connection: c,
            myUid: myUid,
            sentAgo: sentAgo(c.createdAt, now),
            actions: actionsBuilder(c),
          ),
        );
      },
    );
  }
}

/// The other student's photo, name, program, score and when the request was
/// sent, with the tab's buttons underneath.
class _RequestCard extends StatelessWidget {
  final Connection connection;
  final String myUid;
  final String? sentAgo;
  final List<Widget> actions;

  const _RequestCard({
    required this.connection,
    required this.myUid,
    required this.sentAgo,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final s = connection.otherSummary(myUid);
    final score = connection.score;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                MatchAvatar(photoUrl: s.photoUrl, name: s.name, size: 48),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.name,
                        style: AppTextStyles.heading,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        s.year > 0
                            ? '${s.program} · Year ${s.year}'
                            : s.program,
                        style: AppTextStyles.bodySmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (sentAgo != null)
                        Text(sentAgo!, style: AppTextStyles.caption),
                    ],
                  ),
                ),
                if (score != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  ScoreBadge(score: score),
                ],
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Row(children: actions),
          ],
        ),
      ),
    );
  }
}

/// "Sent 2 h ago", "Sent yesterday", "Sent 12 Nov"; null if [sentAt] is
/// unknown.
@visibleForTesting
String? sentAgo(DateTime? sentAt, DateTime now) {
  if (sentAt == null) return null;
  final d = now.difference(sentAt);
  if (d.inMinutes < 1) return 'Sent just now';
  if (d.inHours < 1) return 'Sent ${d.inMinutes} min ago';
  if (d.inDays < 1) return 'Sent ${d.inHours} h ago';
  if (d.inDays < 2) return 'Sent yesterday';
  if (d.inDays < 7) return 'Sent ${d.inDays} days ago';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return 'Sent ${sentAt.day} ${months[sentAt.month - 1]}';
}

class _SwipeBackground extends StatelessWidget {
  final String label;

  const _SwipeBackground({required this.label});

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
        label,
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
