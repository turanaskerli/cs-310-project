import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/models/connection.dart';
import 'package:roommate_finder/models/message.dart';
import 'package:roommate_finder/models/recommendation.dart';
import 'package:roommate_finder/providers/auth_provider.dart';
import 'package:roommate_finder/providers/connections_provider.dart';
import 'package:roommate_finder/services/firebase/firebase_connection_service.dart';
import 'package:roommate_finder/services/mock/mock_auth_service.dart';
import 'package:roommate_finder/services/mock/mock_connection_service.dart';

/// Accepting always fails, as if the phone were offline.
class _OfflineConnectionService extends MockConnectionService {
  _OfflineConnectionService() : super(delay: Duration.zero);

  @override
  Future<void> accept(String connectionId) async => throw StateError('offline');
}

/// The Chats list fails to load the first time only.
class _FlakyConnectionService extends MockConnectionService {
  _FlakyConnectionService() : super(delay: Duration.zero);

  int chatLoads = 0;

  @override
  Stream<List<Connection>> watchChats() => ++chatLoads == 1
      ? Stream.error(StateError('offline'))
      : super.watchChats();
}

/// The Chats list loads, then its listener fails, as a Firestore listener
/// does when access is lost.
class _BreakingChatsService extends MockConnectionService {
  _BreakingChatsService() : super(delay: Duration.zero);

  @override
  Stream<List<Connection>> watchChats() async* {
    yield* super.watchChats().take(1);
    throw StateError('permission-denied');
  }
}

void main() {
  late MockConnectionService service;

  setUp(() => service = MockConnectionService(delay: Duration.zero));
  tearDown(() => service.dispose());

  /// Lets the services' streams deliver.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  List<String> ids(List<Connection>? list) => [for (final c in list!) c.id];

  ConnectionsProvider create({
    MockConnectionService? using,
    AuthProvider? auth,
  }) {
    final provider = ConnectionsProvider(service: using ?? service, auth: auth);
    addTearDown(provider.dispose);
    return provider;
  }

  test('nothing loads until a screen starts it', () async {
    final provider = create();
    await settle();
    expect(provider.incoming, isNull);
    expect(provider.chats, isNull);

    provider.start();
    provider.start(); // a second screen; still one set of listeners
    await settle();

    expect(ids(provider.incoming), ['conn_elif', 'conn_zeynep', 'conn_lukas']);
    expect(ids(provider.outgoing), ['conn_mehmet', 'conn_can']);
    expect(ids(provider.chats), ['conn_deniz', 'conn_aylin', 'conn_selin']);
    expect(provider.incomingCount, 3);
    // Deniz and Selin have unread messages.
    expect(provider.unreadChatCount, 2);
  });

  test('accept hides the card at once, then it shows in Chats', () async {
    final provider = create()..start();
    await settle();
    final elif = provider.incoming!.first;
    var notified = 0;
    provider.addListener(() => notified++);

    final accepting = provider.accept(elif);
    expect(ids(provider.incoming), isNot(contains('conn_elif')));
    expect(provider.incomingCount, 2);
    expect(notified, greaterThan(0));

    await accepting;
    await settle();
    expect(ids(provider.chats).first, 'conn_elif');
    expect(provider.connectionWith('mock_elif')!.isAccepted, isTrue);
  });

  test('a failed accept brings the card back and rethrows', () async {
    final offline = _OfflineConnectionService();
    addTearDown(offline.dispose);
    final provider = create(using: offline)..start();
    await settle();

    await expectLater(
      provider.accept(provider.incoming!.first),
      throwsStateError,
    );
    expect(ids(provider.incoming), contains('conn_elif'));
    expect(provider.incomingCount, 3);
  });

  test('decline and cancel remove the cards', () async {
    final provider = create()..start();
    await settle();

    await provider.decline(provider.incoming!.first);
    await provider.cancel(provider.outgoing!.first);
    await settle();

    expect(ids(provider.incoming), isNot(contains('conn_elif')));
    expect(ids(provider.outgoing), isNot(contains('conn_mehmet')));
  });

  test('a request sent from Matches shows in Outgoing', () async {
    final provider = create()..start();
    await settle();
    expect(provider.connectionWith('mock_burak'), isNull);

    await provider.sendRequest(
      otherUid: 'mock_burak',
      other: const OtherSummary(name: 'Burak Aydın'),
      score: 75,
    );
    await settle();

    expect(
      provider.outgoing!.first.otherSummary(provider.currentUid).name,
      'Burak Aydın',
    );
    expect(provider.connectionWith('mock_burak')!.isPending, isTrue);
  });

  test('the unread badge follows reading and new messages', () async {
    final provider = create()..start();
    await settle();
    expect(provider.unreadChatCount, 2);

    await service.markRead('conn_deniz');
    await settle();
    expect(provider.unreadChatCount, 1);

    service.recordMessage(
      Message(
        id: 'm1',
        connectionId: 'conn_aylin',
        senderUid: 'mock_aylin',
        text: 'Are you there?',
        sentAt: DateTime.now(),
      ),
    );
    await settle();
    expect(provider.unreadChatCount, 2);
    expect(ids(provider.chats).first, 'conn_aylin');
  });

  test('Try again listens again after an error', () async {
    final flaky = _FlakyConnectionService();
    addTearDown(flaky.dispose);
    final provider = create(using: flaky)..start();
    await settle();
    expect(provider.chatsError, isStateError);
    expect(provider.chats, isNull);

    provider.refresh();
    await settle();
    expect(provider.chatsError, isNull);
    expect(provider.chats, hasLength(3));
  });

  test(
    'a list that fails after loading shows the error, not old data',
    () async {
      final breaking = _BreakingChatsService();
      addTearDown(breaking.dispose);
      final provider = create(using: breaking)..start();
      await settle();

      expect(provider.chats, isNull);
      expect(provider.chatsError, isStateError);
      expect(provider.unreadChatCount, 0);
      // The other lists are unaffected.
      expect(provider.incoming, hasLength(3));
    },
  );

  group('follows the signed-in student', () {
    late MockAuthService auth;
    late AuthProvider authProvider;

    setUp(() {
      auth = MockAuthService(delay: Duration.zero);
      authProvider = AuthProvider(auth);
    });
    tearDown(() => authProvider.dispose());

    Future<void> logIn() async {
      await auth.logIn(email: 'arda@sabanciuniv.edu', password: 'secret123');
      await settle();
    }

    test('waits while signed out, starts once someone signs in', () async {
      final provider = create(auth: authProvider)..start();
      await settle();
      expect(provider.incoming, isNull);

      await logIn();
      expect(provider.incoming, hasLength(3));
    });

    test(
      'signing out drops the lists; the next student starts again',
      () async {
        final provider = create(auth: authProvider)..start();
        await logIn();
        expect(provider.chats, hasLength(3));

        await auth.logOut();
        await settle();
        expect(provider.chats, isNull);
        expect(provider.unreadChatCount, 0);

        // Nobody asked for the lists since, so logging in again waits for a
        // screen to start them.
        await logIn();
        expect(provider.chats, isNull);
        provider.start();
        await settle();
        expect(provider.chats, hasLength(3));
      },
    );
  });

  test('a new request after cancelling the old one is visible again', () async {
    final db = FakeFirebaseFirestore();
    final firebase = FirebaseConnectionService(
      firestore: db,
      auth: MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'aaa', email: 'arda@sabanciuniv.edu'),
      ),
    );
    final provider = ConnectionsProvider(service: firebase)..start();
    addTearDown(provider.dispose);
    const zeynep = OtherSummary(name: 'Zeynep');

    await provider.sendRequest(otherUid: 'zzz', other: zeynep);
    await settle();
    expect(ids(provider.outgoing), ['aaa_zzz']);

    await provider.cancel(provider.outgoing!.single);
    await settle();
    expect(provider.outgoing, isEmpty);

    // Same pair, same document id, but a new request.
    await provider.sendRequest(otherUid: 'zzz', other: zeynep);
    await settle();
    expect(ids(provider.outgoing), ['aaa_zzz']);
  });
}
