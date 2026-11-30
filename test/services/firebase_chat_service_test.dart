import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/services/firebase/firebase_chat_service.dart';
import 'package:roommate_finder/services/firebase/firebase_connection_service.dart';

void main() {
  const me = 'aaa';
  const other = 'zzz';
  const id = 'aaa_zzz';

  late FakeFirebaseFirestore db;
  late FirebaseChatService chat;

  MockFirebaseAuth authAs(String uid) => MockFirebaseAuth(
    signedIn: true,
    mockUser: MockUser(uid: uid, email: '$uid@sabanciuniv.edu'),
  );

  setUp(() {
    db = FakeFirebaseFirestore();
    chat = FirebaseChatService(firestore: db, auth: authAs(me));
  });

  Future<Map<String, dynamic>> connection() async =>
      (await db.collection('connections').doc(id).get()).data()!;

  Future<void> seedConnection({String status = 'accepted'}) =>
      db.collection('connections').doc(id).set({
        'users': [other, me],
        'fromUid': other,
        'toUid': me,
        'fromSummary': {'name': 'Zeynep'},
        'toSummary': {'name': 'Arda'},
        'status': status,
        'confirmedBy': <String>[],
        'unreadCount': {me: 0, other: 0},
        // Before any message the tests send (those get the current time).
        'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
      });

  test('sendMessage saves the message and the chat summary together', () async {
    await seedConnection();

    final sent = await chat.sendMessage(id, '  Hi Zeynep!  ');

    expect(sent.text, 'Hi Zeynep!');
    expect(sent.isMine(me), isTrue);
    final stored = await db
        .collection('connections')
        .doc(id)
        .collection('messages')
        .doc(sent.id)
        .get();
    expect(stored.data()!['senderUid'], me);
    expect(stored.data()!['text'], 'Hi Zeynep!');
    expect(stored.data()!['sentAt'], isA<Timestamp>());

    final summary = await connection();
    expect(summary['lastMessage'], 'Hi Zeynep!');
    expect(summary['lastMessageSenderUid'], me);
    expect(summary['lastMessageAt'], isA<Timestamp>());
    // One more unread message for the partner, none for me.
    expect(summary['unreadCount'], {me: 0, other: 1});

    await chat.sendMessage(id, 'Are you free tomorrow?');
    expect((await connection())['unreadCount'], {me: 0, other: 2});
  });

  test('watchMessages lists the conversation oldest first, live', () async {
    await seedConnection();
    final theirChat = FirebaseChatService(firestore: db, auth: authAs(other));
    final lists = <List<String>>[];
    final subscription = chat
        .watchMessages(id)
        .listen((l) => lists.add([for (final m in l) m.text]));
    addTearDown(subscription.cancel);
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 20));

    await settle();
    expect(lists.last, isEmpty);

    await chat.sendMessage(id, 'Hi!');
    await settle();
    await theirChat.sendMessage(id, 'Hello :)');
    await settle();

    expect(lists.last, ['Hi!', 'Hello :)']);
    final messages = await chat.watchMessages(id).first;
    expect(messages.first.isMine(me), isTrue);
    expect(messages.last.isMine(me), isFalse);
    expect(messages.every((m) => m.connectionId == id), isTrue);
  });

  test('markRead after a message clears my unread count', () async {
    await seedConnection();
    final theirChat = FirebaseChatService(firestore: db, auth: authAs(other));
    await theirChat.sendMessage(id, 'Hello!');
    expect((await connection())['unreadCount'], {me: 1, other: 0});

    await FirebaseConnectionService(
      firestore: db,
      auth: authAs(me),
    ).markRead(id);

    expect((await connection())['unreadCount'], {me: 0, other: 0});
  });

  test('a confirmed chat stays open', () async {
    await seedConnection(status: 'confirmed');
    await chat.sendMessage(id, 'Roommates!');
    expect((await connection())['lastMessage'], 'Roommates!');
  });

  test('empty, too long, or not in an open chat: nothing is sent', () async {
    await expectLater(chat.sendMessage(id, '   '), throwsArgumentError);
    await expectLater(
      chat.sendMessage(id, 'x' * (FirebaseChatService.maxLength + 1)),
      throwsArgumentError,
    );

    // No such chat.
    await expectLater(chat.sendMessage(id, 'Hi'), throwsStateError);

    for (final status in ['pending', 'declined', 'ended']) {
      await seedConnection(status: status);
      await expectLater(chat.sendMessage(id, 'Hi'), throwsStateError);
    }
    final messages = await db
        .collection('connections')
        .doc(id)
        .collection('messages')
        .get();
    expect(messages.docs, isEmpty);
  });

  test('someone outside the chat cannot write to it', () async {
    await seedConnection();
    final outsider = FirebaseChatService(firestore: db, auth: authAs('mmm'));
    await expectLater(outsider.sendMessage(id, 'Hi'), throwsStateError);
  });

  test('a new request after an ended chat starts with no messages', () async {
    await seedConnection();
    // A message from the earlier chat, before this request was sent.
    await db.collection('connections').doc(id).collection('messages').add({
      'senderUid': other,
      'text': 'From our old chat',
      'sentAt': Timestamp.fromDate(DateTime(2025, 12, 1)),
    });
    await chat.sendMessage(id, 'Hi again!');

    final messages = await chat.watchMessages(id).first;
    expect(messages.map((m) => m.text), ['Hi again!']);
  });

  test('a long message in Turkish or with emoji is accepted', () async {
    await seedConnection();
    // 1000 characters, as the Chat screen allows; emoji take 2 units each.
    await chat.sendMessage(id, 'ş' * 500 + '😀' * 500);
    expect((await connection())['lastMessage'], hasLength(1500));
  });

  test('a message that cannot be read is skipped', () async {
    await seedConnection();
    await db.collection('connections').doc(id).collection('messages').add({
      'text': 'no sender',
      'sentAt': Timestamp.now(),
    });
    await chat.sendMessage(id, 'Hi');

    final messages = await chat.watchMessages(id).first;
    expect(messages.map((m) => m.text), ['Hi']);
  });
}
