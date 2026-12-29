import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../models/recommendation.dart';
import '../../providers/connections_provider.dart';
import '../../services/online_action.dart';
import 'match_card.dart';

/// Sends [match] a roommate request and returns the message to show. Used by
/// the Request button on Matches and Send request on Match detail.
///
/// Two students have at most one open request or chat, so asking again only
/// says what is already there.
Future<String> sendMatchRequest(
  BuildContext context,
  Recommendation match,
) async {
  final connections = context.read<ConnectionsProvider>();
  final name = match.otherSummary.name;
  final alreadyOpen = connections.connectionWith(match.otherUid) != null;
  try {
    final connection = await connections.sendRequest(
      otherUid: match.otherUid,
      other: match.otherSummary,
      score: match.score,
    );
    if (connection.isAccepted) return 'You already have a chat with $name';
    if (connection.fromUid == match.otherUid) {
      return '$name already sent you a request. Answer it in Requests';
    }
    return alreadyOpen
        ? 'You already sent $name a request'
        : 'Request sent to $name';
  } on OfflineException catch (e) {
    return 'Could not send your request to $name. ${e.message}';
  } catch (_) {
    return 'Could not send your request to $name';
  }
}

/// What the student already has with [otherUid], from the shared requests
/// and chats; none when there is no [connections] or nothing is open.
MatchRequestState matchRequestState(
  ConnectionsProvider? connections,
  String otherUid,
) {
  final c = connections?.connectionWith(otherUid);
  if (c == null) return MatchRequestState.none;
  if (c.isAccepted) return MatchRequestState.chatting;
  return c.fromUid == otherUid
      ? MatchRequestState.received
      : MatchRequestState.sent;
}
