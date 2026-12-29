import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../models/connection.dart';
import '../../models/recommendation.dart';
import '../connection_service.dart';
import '../online_action.dart';

/// Roommate requests, chats and the roommate confirmation in Firestore.
/// Owner: Arda (Package D).
///
/// Every pair of students has one document, `connections/{uidA_uidB}` (the
/// two uids sorted, see [Connection.idFor]), so two open requests between
/// the same students can never exist. Its `users` array lets one
/// `array-contains` query find a student's connections, and the security
/// rules use it to decide who may read and change the document.
///
/// Every change of status runs in a transaction that reads the document
/// first, so two phones acting at the same moment (one accepts while the
/// other cancels, both confirm) cannot leave it in a wrong state. The
/// security rules allow exactly the same steps (see `firestore.rules`).
///
/// A transaction needs the server, so without a connection these actions
/// stop after [timeLimit] with an [OfflineException].
class FirebaseConnectionService implements ConnectionService {
  static const connectionsCollection = 'connections';
  static const usersCollection = 'users';
  static const privateCollection = 'private';

  /// Statuses in which the two students can chat.
  static const chatStatuses = ['accepted', 'confirmed'];

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  /// How long an action waits for the server; shorter in tests.
  final Duration timeLimit;

  FirebaseConnectionService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    this.timeLimit = onlineTimeLimit,
  }) : _db = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _connections =>
      _db.collection(connectionsCollection);

  /// Empty while nobody is signed in, so a screen can still build.
  @override
  String get currentUid => _auth.currentUser?.uid ?? '';

  String get _uid {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Sign in before using requests and chats.');
    }
    return user.uid;
  }

  /// Every connection of [uid]. The security rules only let a student list
  /// connections that contain their uid, so every query starts here.
  Query<Map<String, dynamic>> _mine(String uid) =>
      _connections.where('users', arrayContains: uid);

  @override
  Stream<List<Connection>> watchIncomingRequests() => _watch(
    (uid) => _mine(uid)
        .where('toUid', isEqualTo: uid)
        .where('status', isEqualTo: ConnectionStatus.pending.name),
    (c) => c.createdAt,
  );

  @override
  Stream<List<Connection>> watchOutgoingRequests() => _watch(
    (uid) => _mine(uid)
        .where('fromUid', isEqualTo: uid)
        .where('status', isEqualTo: ConnectionStatus.pending.name),
    (c) => c.createdAt,
  );

  /// The latest activity is the last message, or the moment the request was
  /// accepted when nobody has written yet.
  @override
  Stream<List<Connection>> watchChats() => _watch(
    (uid) => _mine(uid).where('status', whereIn: chatStatuses),
    (c) => c.lastMessage != null ? c.lastMessageAt : c.respondedAt,
  );

  @override
  Stream<Connection?> watchConnection(String connectionId) =>
      _connections.doc(connectionId).snapshots().asyncMap((snapshot) async {
        final c = _parse(snapshot.id, snapshot.data());
        final me = _auth.currentUser?.uid;
        if (c == null || me == null) return c;
        return (await _withCurrentProfiles([c], me)).single;
      });

  /// The signed-in student's connections matching [query], newest [time]
  /// first.
  ///
  /// The lists are short, so they are sorted here instead of with
  /// `orderBy`. A [time] that is null is a server timestamp still on its
  /// way (a request I just sent or accepted, a message I just wrote), so it
  /// sorts as the newest; the update that brings the real time sorts it
  /// again.
  Stream<List<Connection>> _watch(
    Query<Map<String, dynamic>> Function(String uid) query,
    DateTime? Function(Connection c) time,
  ) {
    final String uid;
    try {
      uid = _uid;
    } on StateError catch (e, s) {
      return Stream.error(e, s);
    }
    return query(uid).snapshots().asyncMap(
      (snapshot) async => (await _withCurrentProfiles([
        for (final doc in snapshot.docs) ?_parse(doc.id, doc.data()),
      ], uid))..sort((a, b) => _newestFirst(time(a), time(b))),
    );
  }

  /// [connections] with the other student's name and photo taken from their
  /// profile as it is now.
  ///
  /// A request stores a copy of both students' card details from the moment
  /// it was sent, so the lists load in one query. That copy goes stale when
  /// a student later changes their photo or name, so every list shows the
  /// current `users/{uid}` profile instead, read once per student. The
  /// stored copy is still used when the profile is gone (a deleted account),
  /// has no name yet, or cannot be read (offline).
  Future<List<Connection>> _withCurrentProfiles(
    List<Connection> connections,
    String me,
  ) async {
    final others = {for (final c in connections) c.otherUid(me)};
    if (others.isEmpty) return connections;
    final current = <String, OtherSummary>{};
    await Future.wait([
      for (final uid in others)
        _currentSummary(uid).then((summary) {
          if (summary != null) current[uid] = summary;
        }),
    ]);
    return [
      for (final c in connections)
        switch (current[c.otherUid(me)]) {
          null => c,
          final summary when c.fromUid == me => c.copyWith(toSummary: summary),
          final summary => c.copyWith(fromSummary: summary),
        },
    ];
  }

  /// The card details in [uid]'s profile, or null when there is no usable
  /// profile to read.
  Future<OtherSummary?> _currentSummary(String uid) async {
    try {
      final profile = await _db.collection(usersCollection).doc(uid).get();
      final data = profile.data();
      if (data == null) return null;
      final summary = summaryFromProfile(data);
      return summary.name.isEmpty ? null : summary;
    } on FirebaseException {
      return null;
    }
  }

  /// Sends a request, or returns the open connection (pending, accepted or
  /// confirmed, in either direction) that already exists between the two
  /// students. The check and the write run in one transaction, so tapping
  /// twice, or both students sending at once, still makes one request.
  @override
  Future<Connection> sendRequest({
    required String otherUid,
    required OtherSummary other,
    int? score,
  }) async {
    final me = _uid;
    if (otherUid.isEmpty || otherUid == me) {
      throw ArgumentError.value(
        otherUid,
        'otherUid',
        'must be another student',
      );
    }
    return runOnline(
      () => _sendRequest(me, otherUid, other, score),
      limit: timeLimit,
    );
  }

  Future<Connection> _sendRequest(
    String me,
    String otherUid,
    OtherSummary other,
    int? score,
  ) async {
    final mine = await _mySummary(me);
    final ref = _connections.doc(Connection.idFor(me, otherUid));

    return _db.runTransaction((transaction) async {
      final existing = _parse(ref.id, (await transaction.get(ref)).data());
      if (existing != null && (existing.isPending || existing.isAccepted)) {
        return existing;
      }

      // A declined, cancelled or ended connection is replaced by the new
      // request; the rules allow that only with a complete pending request.
      final request = Connection(
        id: ref.id,
        fromUid: me,
        toUid: otherUid,
        fromSummary: mine,
        toSummary: other,
        score: score?.clamp(0, 100).toInt(),
        unreadCount: {me: 0, otherUid: 0},
        createdAt: DateTime.now(),
      );
      transaction.set(ref, {
        'users': request.members,
        'fromUid': me,
        'toUid': otherUid,
        'fromSummary': mine.toMap(),
        'toSummary': other.toMap(),
        'status': ConnectionStatus.pending.name,
        if (request.score != null) 'score': request.score,
        'confirmedBy': <String>[],
        'unreadCount': request.unreadCount,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return request;
    });
  }

  @override
  Future<void> accept(String connectionId) => _change(connectionId, (c, me) {
    if (!c.isPending || c.toUid != me) {
      throw StateError('Only pending requests sent to you can be accepted.');
    }
    return {
      'status': ConnectionStatus.accepted.name,
      'respondedAt': FieldValue.serverTimestamp(),
    };
  });

  @override
  Future<void> decline(String connectionId) => _change(connectionId, (c, me) {
    if (!c.isPending || c.toUid != me) {
      throw StateError('Only pending requests sent to you can be declined.');
    }
    return {
      'status': ConnectionStatus.declined.name,
      'respondedAt': FieldValue.serverTimestamp(),
    };
  });

  @override
  Future<void> cancel(String connectionId) => _change(connectionId, (c, me) {
    if (!c.isPending || c.fromUid != me) {
      throw StateError('Only your own pending requests can be cancelled.');
    }
    return {
      'status': ConnectionStatus.cancelled.name,
      'respondedAt': FieldValue.serverTimestamp(),
    };
  });

  /// Ending changes only the status, the same write as blocking and
  /// deleting an account (Package B), so one rule covers all three.
  @override
  Future<void> end(String connectionId) => _change(connectionId, (c, me) {
    if (!c.isPending && !c.isAccepted) {
      throw StateError('Only open connections can be ended.');
    }
    return {'status': ConnectionStatus.ended.name};
  });

  /// Adds me to `confirmedBy`. The second student to confirm also sets the
  /// status to `confirmed`, which is what lets each of them read the
  /// other's `private/{uid}` details.
  @override
  Future<Connection> confirmRoommate(String connectionId) async {
    final me = _uid;
    final ref = _connections.doc(connectionId);
    return _transact((transaction) async {
      final c = _memberOf(ref.id, (await transaction.get(ref)).data(), me);
      if (!c.isAccepted) {
        throw StateError('Only accepted connections can be confirmed.');
      }
      if (c.isConfirmed || c.hasConfirmed(me)) return c;

      final confirmedBy = [...c.confirmedBy, me];
      final both = c.members.every(confirmedBy.contains);
      transaction.update(ref, {
        'confirmedBy': confirmedBy,
        if (both) 'status': ConnectionStatus.confirmed.name,
        if (both) 'confirmedAt': FieldValue.serverTimestamp(),
      });
      return c.copyWith(
        confirmedBy: confirmedBy,
        status: both ? ConnectionStatus.confirmed : null,
      );
    });
  }

  /// Reads the partner's `private/{uid}` document. The security rules allow
  /// it only once the connection is confirmed, so before that this returns
  /// null without asking.
  @override
  Future<RoommateContact?> getPartnerContact(String connectionId) async {
    final me = _uid;
    final snapshot = await _connections.doc(connectionId).get();
    final c = _parse(snapshot.id, snapshot.data());
    if (c == null ||
        !c.members.contains(me) ||
        c.status != ConnectionStatus.confirmed) {
      return null;
    }
    final details = await _db
        .collection(privateCollection)
        .doc(c.otherUid(me))
        .get();
    final data = details.data() ?? const <String, dynamic>{};
    return RoommateContact(
      // Empty when the partner has not added it; the screen says so.
      studentId: _text(data['studentId']) ?? '',
      phone: _text(data['phone']),
      instagram: _text(data['instagram']),
    );
  }

  /// Sets my unread count to 0. Reads it first, so opening a chat with
  /// nothing new costs no write.
  @override
  Future<void> markRead(String connectionId) async {
    final me = _uid;
    final ref = _connections.doc(connectionId);
    final unreadCount = (await ref.get()).data()?['unreadCount'];
    final unread = unreadCount is Map ? unreadCount[me] : null;
    if (unread is num && unread > 0) {
      await ref.update({
        FieldPath(['unreadCount', me]): 0,
      });
    }
  }

  /// Runs [change] on the current connection inside a transaction and
  /// writes the fields it returns.
  Future<void> _change(
    String connectionId,
    Map<String, Object?> Function(Connection c, String me) change,
  ) async {
    final me = _uid;
    final ref = _connections.doc(connectionId);
    await _transact((transaction) async {
      final c = _memberOf(ref.id, (await transaction.get(ref)).data(), me);
      transaction.update(ref, change(c, me));
    });
  }

  /// A transaction that gives up after [timeLimit] without a connection.
  Future<T> _transact<T>(Future<T> Function(Transaction) handler) =>
      runOnline(() => _db.runTransaction(handler), limit: timeLimit);

  /// The public part of my profile, copied into the request so both
  /// students' lists load without reading profiles.
  Future<OtherSummary> _mySummary(String uid) async {
    final profile = await _db.collection(usersCollection).doc(uid).get();
    final summary = summaryFromProfile(profile.data() ?? const {});
    if (summary.name.isNotEmpty) return summary;
    // No saved profile yet: use the name in the university email address.
    return OtherSummary(
      name: nameFromEmail(_auth.currentUser?.email ?? ''),
      photoUrl: summary.photoUrl,
      program: summary.program,
      year: summary.year,
    );
  }

  /// The card details of a `users/{uid}` profile.
  static OtherSummary summaryFromProfile(Map<String, dynamic> user) =>
      OtherSummary(
        name: _text(user['fullName']) ?? _text(user['name']) ?? '',
        photoUrl: _text(user['photoUrl']),
        program: _text(user['program']) ?? '',
        year: (user['year'] as num?)?.toInt() ?? 0,
      );

  /// "ayse.yilmaz@sabanciuniv.edu" -> "Ayse Yilmaz".
  static String nameFromEmail(String email) {
    final words = email
        .split('@')
        .first
        .split(RegExp(r'[._\-]+'))
        .where((w) => w.isNotEmpty);
    final name = words
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .join(' ');
    return name.isEmpty ? 'Sabancı student' : name;
  }

  /// The connection, if [me] is one of its students; otherwise a
  /// [StateError], as if it did not exist.
  static Connection _memberOf(
    String id,
    Map<String, dynamic>? data,
    String me,
  ) {
    final c = _parse(id, data);
    if (c == null || !c.members.contains(me)) {
      throw StateError('No connection with id $id');
    }
    return c;
  }

  /// Null for a missing document, or one that is not a valid connection
  /// (for example one edited by hand in the console), so one bad document
  /// cannot break a whole list.
  static Connection? _parse(String id, Map<String, dynamic>? data) {
    if (data == null) return null;
    try {
      return Connection.fromMap(data, id: id);
    } catch (_) {
      return null;
    }
  }

  static String? _text(Object? value) {
    final text = value is String ? value.trim() : null;
    return text == null || text.isEmpty ? null : text;
  }

  /// Newest first; an unknown time (still on its way to the server) is
  /// newest of all.
  static int _newestFirst(DateTime? a, DateTime? b) {
    if (a == null) return b == null ? 0 : -1;
    if (b == null) return 1;
    return b.compareTo(a);
  }
}
