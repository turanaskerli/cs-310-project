import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../models/connection.dart';
import '../../models/message.dart';
import '../chat_service.dart';

/// Chat messages in Firestore, at `connections/{id}/messages/{messageId}`.
/// Owner: Arda (Package D).
///
/// Sending writes the message and the connection's chat summary (last
/// message, its time, and one more unread message for the partner) in one
/// batch: either both are saved or neither is, so the Chats list and the
/// conversation always agree. The security rules check both writes.
///
/// The unread count is cleared with `ConnectionService.markRead`, because it
/// lives on the connection document.
class FirebaseChatService implements ChatService {
  static const connectionsCollection = 'connections';
  static const messagesCollection = 'messages';

  /// Same limit as the security rules and the Chat screen's text field.
  static const maxLength = 1000;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  FirebaseChatService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _db = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  /// Empty while nobody is signed in, so a screen can still build.
  @override
  String get currentUid => _auth.currentUser?.uid ?? '';

  String get _uid {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Sign in before chatting.');
    return user.uid;
  }

  DocumentReference<Map<String, dynamic>> _connection(String connectionId) =>
      _db.collection(connectionsCollection).doc(connectionId);

  CollectionReference<Map<String, dynamic>> _messages(String connectionId) =>
      _connection(connectionId).collection(messagesCollection);

  /// Oldest first. A message I just sent shows at once, before the server
  /// has saved it: Firestore keeps it last until its time is known, and
  /// [Message.fromMap] uses the current time meanwhile.
  @override
  Stream<List<Message>> watchMessages(String connectionId) =>
      _messages(connectionId)
          .orderBy('sentAt')
          .snapshots()
          .map(
            (snapshot) => [
              for (final doc in snapshot.docs)
                ?_parse(connectionId, doc.id, doc.data()),
            ],
          );

  @override
  Future<Message> sendMessage(String connectionId, String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(text, 'text', 'Message is empty');
    }
    if (trimmed.length > maxLength) {
      throw ArgumentError.value(
        text,
        'text',
        'must be at most $maxLength characters',
      );
    }
    final me = _uid;

    // The Chat screen is already listening to this document, so this read
    // normally comes from the phone's cache.
    final connectionRef = _connection(connectionId);
    final data = (await connectionRef.get()).data();
    final connection = data == null
        ? null
        : Connection.fromMap(data, id: connectionId);
    if (connection == null ||
        !connection.isAccepted ||
        !connection.members.contains(me)) {
      throw StateError('Can only chat in an accepted connection');
    }

    final messageRef = _messages(connectionId).doc();
    final batch = _db.batch()
      ..set(messageRef, {
        'senderUid': me,
        'text': trimmed,
        'sentAt': FieldValue.serverTimestamp(),
      })
      ..update(connectionRef, {
        'lastMessage': trimmed,
        'lastMessageSenderUid': me,
        'lastMessageAt': FieldValue.serverTimestamp(),
        FieldPath(['unreadCount', connection.otherUid(me)]):
            FieldValue.increment(1),
      });
    await batch.commit();

    return Message(
      id: messageRef.id,
      connectionId: connectionId,
      senderUid: me,
      text: trimmed,
      sentAt: DateTime.now(),
    );
  }

  /// Null for a message that cannot be read (for example one edited by hand
  /// in the console), so it cannot break the whole conversation.
  static Message? _parse(
    String connectionId,
    String id,
    Map<String, dynamic> data,
  ) {
    try {
      return Message.fromMap({...data, 'connectionId': connectionId}, id: id);
    } catch (_) {
      return null;
    }
  }
}
