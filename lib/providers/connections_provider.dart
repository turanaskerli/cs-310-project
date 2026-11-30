import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models/connection.dart';
import '../models/recommendation.dart';
import '../services/app_services.dart';
import '../services/chat_service.dart';
import '../services/connection_service.dart';
import 'auth_provider.dart';

/// The signed-in student's roommate requests and chats, shared by every
/// screen. Owner: Arda (Package D).
///
/// It listens to [ConnectionService]'s Incoming, Outgoing and Chats streams
/// once for the whole app, so:
///
/// - a request sent from Matches shows in Requests at once;
/// - accepting moves it from Requests to Chats;
/// - the request and unread counts on the bottom tabs follow every change,
///   including the other student's (Firestore pushes them).
///
/// It is registered app-wide in `AppProviders` and follows [AuthProvider]:
/// signing out drops the lists, and the next student's screens start them
/// again with [start]. A screen tested on its own creates its own from a
/// mock service instead.
///
/// To send a request (Matches and Match detail):
/// ```dart
/// await context.read<ConnectionsProvider>().sendRequest(
///   otherUid: match.otherUid,
///   other: match.otherSummary,
///   score: match.score,
/// );
/// ```
class ConnectionsProvider extends ChangeNotifier {
  final ConnectionService? _fixedService;
  final ChatService? _fixedChat;
  final AuthProvider? _auth;

  /// The signed-in uid the lists belong to, when following [_auth].
  String? _uid;

  /// The service the open subscriptions use.
  ConnectionService? _active;
  final List<StreamSubscription<List<Connection>>> _subscriptions = [];

  /// A screen asked for the lists ([start]).
  bool _wanted = false;
  bool _listening = false;
  bool _disposed = false;

  /// Null until the first list arrives.
  List<Connection>? _incoming;
  List<Connection>? _outgoing;
  List<Connection>? _chats;
  Object? _incomingError;
  Object? _outgoingError;
  Object? _chatsError;

  /// Requests answered here leave the lists at once, before the service's
  /// update arrives (a swiped card must not stay on screen). Keyed by id
  /// and creation time, because a later request between the same two
  /// students reuses the id.
  final Set<String> _hidden = {};

  /// [service] and [chat] default to [AppServices.connections] and
  /// [AppServices.chat]. With [auth], the lists follow who is signed in.
  ConnectionsProvider({
    ConnectionService? service,
    ChatService? chat,
    AuthProvider? auth,
  }) : _fixedService = service,
       _fixedChat = chat,
       _auth = auth {
    _uid = auth?.user?.uid;
    auth?.addListener(_onAuthChanged);
  }

  ConnectionService get service =>
      _active ?? _fixedService ?? AppServices.connections;

  /// Used by the Chat screen for the messages of one connection.
  ChatService get chat => _fixedChat ?? AppServices.chat;

  /// The signed-in student's uid, for [Connection]'s viewer helpers.
  String get currentUid => service.currentUid;

  /// Pending requests other students sent me, newest first; null while
  /// loading.
  List<Connection>? get incoming => _visible(_incoming);

  /// Pending requests I sent, newest first; null while loading.
  List<Connection>? get outgoing => _visible(_outgoing);

  /// Open chats (accepted or confirmed), latest activity first; null while
  /// loading.
  List<Connection>? get chats => _chats;

  Object? get incomingError => _incomingError;
  Object? get outgoingError => _outgoingError;
  Object? get chatsError => _chatsError;

  /// For the badge on the Requests tab.
  int get incomingCount => incoming?.length ?? 0;

  /// Chats with messages I have not read, for the badge on the Chats tab.
  int get unreadChatCount {
    final uid = currentUid;
    return _chats?.where((c) => c.hasUnreadFor(uid)).length ?? 0;
  }

  /// My open request or chat with [otherUid], if there is one, e.g. to show
  /// "Request sent" instead of a Request button.
  Connection? connectionWith(String otherUid) {
    final uid = currentUid;
    for (final list in [incoming, outgoing, chats]) {
      for (final c in list ?? const <Connection>[]) {
        if (c.otherUid(uid) == otherUid) return c;
      }
    }
    return null;
  }

  /// Starts listening, once. Screens call it in `initState`. While nobody
  /// is signed in it waits, and starts as soon as someone is.
  void start() {
    _wanted = true;
    _listenIfReady();
  }

  /// Listens again from scratch, e.g. from an error view's Try again.
  void refresh() {
    _stop();
    notifyListeners();
    _listenIfReady();
  }

  /// Sends a request. It shows in Outgoing as soon as the service has it.
  /// If the two students already have an open request or chat, that one is
  /// returned instead (check [Connection.fromUid] to see who sent it).
  Future<Connection> sendRequest({
    required String otherUid,
    required OtherSummary other,
    int? score,
  }) => service.sendRequest(otherUid: otherUid, other: other, score: score);

  /// Accepts an incoming request; it moves to [chats].
  Future<void> accept(Connection c) => _answer(c, service.accept);

  /// Declines an incoming request.
  Future<void> decline(Connection c) => _answer(c, service.decline);

  /// Takes back an outgoing request.
  Future<void> cancel(Connection c) => _answer(c, service.cancel);

  /// Hides [c] at once, then runs [action]. If it fails, the card comes
  /// back and the error is rethrown so the screen can say so.
  Future<void> _answer(
    Connection c,
    Future<void> Function(String connectionId) action,
  ) async {
    final key = _key(c);
    _hidden.add(key);
    notifyListeners();
    try {
      await action(c.id);
    } catch (_) {
      _hidden.remove(key);
      if (!_disposed) notifyListeners();
      rethrow;
    }
  }

  void _listenIfReady() {
    if (_listening || _disposed || !_wanted) return;
    final auth = _auth;
    if (auth != null && auth.user == null) return;
    _listening = true;

    // A Firestore listener stops after an error, so the list is dropped
    // too: the screen then shows the error with Try again, instead of a
    // list (and badges) that silently stop updating.
    final service = _active = _fixedService ?? AppServices.connections;
    _subscriptions.addAll([
      service.watchIncomingRequests().listen(
        (list) => _update(() {
          _incoming = list;
          _incomingError = null;
        }),
        onError: (Object e) => _update(() {
          _incoming = null;
          _incomingError = e;
        }),
      ),
      service.watchOutgoingRequests().listen(
        (list) => _update(() {
          _outgoing = list;
          _outgoingError = null;
        }),
        onError: (Object e) => _update(() {
          _outgoing = null;
          _outgoingError = e;
        }),
      ),
      service.watchChats().listen(
        (list) => _update(() {
          _chats = list;
          _chatsError = null;
        }),
        onError: (Object e) => _update(() {
          _chats = null;
          _chatsError = e;
        }),
      ),
    ]);
  }

  void _update(VoidCallback change) {
    if (_disposed) return;
    change();
    notifyListeners();
  }

  void _onAuthChanged() {
    final uid = _auth?.user?.uid;
    if (uid == _uid) return; // e.g. only the email was verified
    _uid = uid;
    // Someone else, or nobody, is signed in now: drop the old lists.
    _stop();
    if (uid == null) _wanted = false;
    notifyListeners();
    _listenIfReady();
  }

  void _stop() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _subscriptions.clear();
    _listening = false;
    _active = null;
    _incoming = _outgoing = _chats = null;
    _incomingError = _outgoingError = _chatsError = null;
    _hidden.clear();
  }

  List<Connection>? _visible(List<Connection>? list) =>
      list?.where((c) => !_hidden.contains(_key(c))).toList();

  static String _key(Connection c) =>
      '${c.id}@${c.createdAt?.microsecondsSinceEpoch}';

  @override
  void dispose() {
    _disposed = true;
    _auth?.removeListener(_onAuthChanged);
    _stop();
    super.dispose();
  }
}

/// The [ConnectionsProvider] a screen should use, read once in `initState`:
///
/// - a new one around [service] when the screen was given one (a screen
///   test);
/// - otherwise the app-wide one from `AppProviders`;
/// - otherwise (no app-wide one) a new one around the default services.
///
/// When [ConnectionsProviderLookup.owned] is true, the screen disposes it.
ConnectionsProviderLookup connectionsFor(
  BuildContext context, {
  ConnectionService? service,
}) {
  if (service == null) {
    final shared = Provider.of<ConnectionsProvider?>(context, listen: false);
    if (shared != null) return (provider: shared, owned: false);
  }
  return (provider: ConnectionsProvider(service: service), owned: true);
}

typedef ConnectionsProviderLookup = ({
  ConnectionsProvider provider,
  bool owned,
});
