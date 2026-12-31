import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/models/connection.dart';
import 'package:roommate_finder/models/recommendation.dart';
import 'package:roommate_finder/services/firebase/firebase_connection_service.dart';
import 'package:roommate_finder/services/online_action.dart';

/// Transactions never finish, as on a phone without a connection.
class _OfflineFirestore extends FakeFirebaseFirestore {
  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) => Completer<T>().future;
}

void main() {
  // "aaa" < "zzz", so their connection id is "aaa_zzz".
  const me = 'aaa';
  const other = 'zzz';
  const third = 'mmm';
  const otherSummary = OtherSummary(
    name: 'Zeynep Arslan',
    program: 'Economics',
    year: 1,
  );

  late FakeFirebaseFirestore db;
  late FirebaseConnectionService service;

  /// The service as seen by [uid], on the same database.
  FirebaseConnectionService signedInAs(String uid, {String? email}) =>
      FirebaseConnectionService(
        firestore: db,
        auth: MockFirebaseAuth(
          signedIn: true,
          mockUser: MockUser(uid: uid, email: email ?? '$uid@sabanciuniv.edu'),
        ),
      );

  setUp(() {
    db = FakeFirebaseFirestore();
    service = signedInAs(me, email: 'arda.terzi@sabanciuniv.edu');
  });

  DocumentReference<Map<String, dynamic>> doc(String id) =>
      db.collection('connections').doc(id);

  Future<Map<String, dynamic>> data(String id) async =>
      (await doc(id).get()).data()!;

  /// Writes a connection as another phone would have.
  Future<void> seed(
    String from,
    String to, {
    String status = 'pending',
    DateTime? createdAt,
    DateTime? respondedAt,
    DateTime? lastMessageAt,
    List<String> confirmedBy = const [],
    Map<String, int>? unreadCount,
  }) => doc(Connection.idFor(from, to)).set({
    'users': [from, to],
    'fromUid': from,
    'toUid': to,
    'fromSummary': OtherSummary(name: 'From $from').toMap(),
    'toSummary': OtherSummary(name: 'To $to').toMap(),
    'status': status,
    'confirmedBy': confirmedBy,
    'unreadCount': unreadCount ?? {from: 0, to: 0},
    'createdAt': Timestamp.fromDate(createdAt ?? DateTime(2026, 12, 1)),
    if (respondedAt != null) 'respondedAt': Timestamp.fromDate(respondedAt),
    if (lastMessageAt != null) ...{
      'lastMessage': 'Hi',
      'lastMessageSenderUid': from,
      'lastMessageAt': Timestamp.fromDate(lastMessageAt),
    },
  });

  group('sendRequest', () {
    test('writes one pending request with both students in users', () async {
      await db.collection('users').doc(me).set({
        'fullName': 'Arda Terzi',
        'program': 'Computer Science and Engineering',
        'year': 1,
        'photoUrl': 'https://example.com/a.jpg',
      });

      final sent = await service.sendRequest(
        otherUid: other,
        other: otherSummary,
        score: 88,
      );

      expect(sent.id, 'aaa_zzz');
      expect(sent.isPending, isTrue);
      final stored = await data('aaa_zzz');
      expect(stored['users'], [me, other]);
      expect(stored['fromUid'], me);
      expect(stored['toUid'], other);
      expect(stored['status'], 'pending');
      expect(stored['score'], 88);
      expect(stored['confirmedBy'], isEmpty);
      expect(stored['unreadCount'], {me: 0, other: 0});
      expect(stored['createdAt'], isA<Timestamp>());
      expect(stored['toSummary'], otherSummary.toMap());
      expect(stored['fromSummary'], {
        'name': 'Arda Terzi',
        'photoUrl': 'https://example.com/a.jpg',
        'program': 'Computer Science and Engineering',
        'year': 1,
      });
    });

    test('without a saved profile, the name comes from the email', () async {
      await service.sendRequest(otherUid: other, other: otherSummary);
      expect(
        (await data('aaa_zzz'))['fromSummary'],
        containsPair('name', 'Arda Terzi'),
      );
    });

    test('sending twice keeps one request', () async {
      final first = await service.sendRequest(
        otherUid: other,
        other: otherSummary,
      );
      final again = await service.sendRequest(
        otherUid: other,
        other: otherSummary,
      );

      expect(again.id, first.id);
      expect((await db.collection('connections').get()).docs, hasLength(1));
    });

    test('a request they already sent me is returned, not replaced', () async {
      await seed(other, me);

      final c = await service.sendRequest(otherUid: other, other: otherSummary);

      expect(c.fromUid, other);
      expect((await data('aaa_zzz'))['fromUid'], other);
    });

    test('an open chat is returned as it is', () async {
      await seed(other, me, status: 'confirmed');

      final c = await service.sendRequest(otherUid: other, other: otherSummary);

      expect(c.status, ConnectionStatus.confirmed);
    });

    for (final status in ['declined', 'cancelled', 'ended']) {
      test('after a $status one, a fresh request replaces it', () async {
        await seed(other, me, status: status, lastMessageAt: DateTime(2026));

        final c = await service.sendRequest(
          otherUid: other,
          other: otherSummary,
        );

        expect(c.fromUid, me);
        final stored = await data('aaa_zzz');
        expect(stored['status'], 'pending');
        expect(stored['fromUid'], me);
        expect(stored.containsKey('lastMessageAt'), isFalse);
        expect(stored.containsKey('respondedAt'), isFalse);
      });
    }

    test('cannot send a request to yourself', () {
      expect(
        () => service.sendRequest(otherUid: me, other: otherSummary),
        throwsArgumentError,
      );
    });
  });

  group('lists', () {
    test(
      'Incoming and Outgoing hold my pending requests, newest first',
      () async {
        await seed(other, me, createdAt: DateTime(2026, 12, 1));
        await seed(third, me, createdAt: DateTime(2026, 12, 3));
        await seed(me, 'bbb', createdAt: DateTime(2026, 12, 2));
        // Not mine, and not pending.
        await seed(other, third);
        await seed('ccc', me, status: 'declined');

        final incoming = await service.watchIncomingRequests().first;
        final outgoing = await service.watchOutgoingRequests().first;

        expect(incoming.map((c) => c.fromUid), [third, other]);
        expect(outgoing.map((c) => c.toUid), ['bbb']);
      },
    );

    test(
      'Chats hold accepted and confirmed ones, latest activity first',
      () async {
        await seed(
          other,
          me,
          status: 'accepted',
          respondedAt: DateTime(2026, 12, 2),
        );
        await seed(
          me,
          third,
          status: 'confirmed',
          respondedAt: DateTime(2026, 12, 1),
          lastMessageAt: DateTime(2026, 12, 5),
        );
        await seed(me, 'bbb');
        await seed(me, 'ccc', status: 'ended');

        final chats = await service.watchChats().first;

        expect(chats.map((c) => c.id), ['aaa_mmm', 'aaa_zzz']);
      },
    );

    test('accepting moves a request from Incoming to Chats, live', () async {
      await seed(other, me);
      final incoming = <int>[];
      final chats = <List<String>>[];
      final subscriptions = [
        service.watchIncomingRequests().listen((l) => incoming.add(l.length)),
        service.watchChats().listen(
          (l) => chats.add([for (final c in l) c.id]),
        ),
      ];
      addTearDown(() async {
        for (final s in subscriptions) {
          await s.cancel();
        }
      });
      Future<void> settle() =>
          Future<void>.delayed(const Duration(milliseconds: 20));

      await settle();
      expect(incoming.last, 1);
      expect(chats.last, isEmpty);

      await service.accept('aaa_zzz');
      await settle();

      // The open listeners update without being started again.
      expect(incoming.last, 0);
      expect(chats.last, ['aaa_zzz']);
      final stored = await data('aaa_zzz');
      expect(stored['status'], 'accepted');
      expect(stored['respondedAt'], isA<Timestamp>());
    });

    test('a document that is not a connection is skipped', () async {
      await seed(other, me);
      await doc('aaa_bad').set({
        'users': [me, 'bad'],
        'toUid': me,
        'status': 'pending',
      });

      expect(await service.watchIncomingRequests().first, hasLength(1));
    });

    test('watchConnection follows one connection, or null', () async {
      expect(await service.watchConnection('aaa_zzz').first, isNull);
      await seed(other, me, status: 'accepted');
      final c = await service.watchConnection('aaa_zzz').first;
      expect(c!.isAccepted, isTrue);
      expect(c.otherSummary(me).name, 'From $other');
    });
  });

  group("the other student's current profile", () {
    const newPhoto = 'data:image/jpeg;base64,AAAA';

    /// [uid] saves a profile with a new photo after the request was sent.
    Future<void> saveProfile(String uid, {String? photoUrl = newPhoto}) =>
        db.collection('users').doc(uid).set({
          'fullName': 'New $uid',
          'program': 'Economics',
          'year': 2,
          'photoUrl': ?photoUrl,
        });

    test('Outgoing shows the photo they have now, not the copy', () async {
      await seed(me, other);
      await saveProfile(other);

      final c = (await service.watchOutgoingRequests().first).single;

      expect(c.otherSummary(me).photoUrl, newPhoto);
      expect(c.otherSummary(me).name, 'New $other');
      expect(c.otherSummary(me).year, 2);
      // The stored request is not rewritten.
      expect((await data('aaa_zzz'))['toSummary']['name'], 'To $other');
    });

    test('Incoming and Chats show it too', () async {
      await seed(other, me);
      await seed(third, me, status: 'accepted');
      await saveProfile(other);
      await saveProfile(third);

      final incoming = (await service.watchIncomingRequests().first).single;
      final chat = (await service.watchChats().first).single;

      expect(incoming.otherSummary(me).photoUrl, newPhoto);
      expect(chat.otherSummary(me).photoUrl, newPhoto);
      expect(chat.otherSummary(me).name, 'New $third');
    });

    test('a removed photo is gone from the list as well', () async {
      await doc('aaa_zzz').set({
        'users': [other, me],
        'fromUid': other,
        'toUid': me,
        'fromSummary': const OtherSummary(
          name: 'Zeynep',
          photoUrl: 'https://example.com/old.jpg',
        ).toMap(),
        'toSummary': const OtherSummary(name: 'Me').toMap(),
        'status': 'accepted',
        'confirmedBy': <String>[],
        'unreadCount': {other: 0, me: 0},
        'createdAt': Timestamp.fromDate(DateTime(2026, 12, 1)),
      });
      await saveProfile(other, photoUrl: null);

      final chat = (await service.watchChats().first).single;

      expect(chat.otherSummary(me).photoUrl, isNull);
    });

    test('my own copy in the request is left as it is', () async {
      await seed(other, me);
      await saveProfile(me);

      final c = (await service.watchIncomingRequests().first).single;

      expect(c.toSummary.name, 'To $me');
    });

    test('without a profile (deleted account) the copy is kept', () async {
      await seed(other, me, status: 'accepted');

      final chat = (await service.watchChats().first).single;

      expect(chat.otherSummary(me).name, 'From $other');
    });

    test('a profile with no name yet keeps the copy', () async {
      await seed(other, me);
      await db.collection('users').doc(other).set({'program': 'Economics'});

      final c = (await service.watchIncomingRequests().first).single;

      expect(c.otherSummary(me).name, 'From $other');
    });

    test('watchConnection (the chat and confirm screens) too', () async {
      await seed(other, me, status: 'accepted');
      await saveProfile(other);

      final c = await service.watchConnection('aaa_zzz').first;

      expect(c!.otherSummary(me).photoUrl, newPhoto);
    });

    test('a photo changed during a chat shows at the next update', () async {
      await seed(other, me, status: 'accepted');
      final photos = <String?>[];
      final subscription = service.watchChats().listen(
        (l) => photos.add(l.single.otherSummary(me).photoUrl),
      );
      addTearDown(subscription.cancel);
      Future<void> settle() =>
          Future<void>.delayed(const Duration(milliseconds: 20));

      await settle();
      expect(photos.last, isNull);

      await saveProfile(other);
      await doc('aaa_zzz').update({'lastMessage': 'New photo!'});
      await settle();

      expect(photos.last, newPhoto);
    });
  });

  group('answering', () {
    test('decline and cancel close the request', () async {
      await seed(other, me);
      await seed(me, third);

      await service.decline('aaa_zzz');
      await service.cancel('aaa_mmm');

      expect((await data('aaa_zzz'))['status'], 'declined');
      expect((await data('aaa_mmm'))['status'], 'cancelled');
      expect(await service.watchIncomingRequests().first, isEmpty);
      expect(await service.watchOutgoingRequests().first, isEmpty);
    });

    test('only the right student can answer', () async {
      await seed(me, other);
      await seed(third, me);

      // I sent aaa_zzz, so I cannot accept or decline it…
      await expectLater(service.accept('aaa_zzz'), throwsStateError);
      await expectLater(service.decline('aaa_zzz'), throwsStateError);
      // …and I received aaa_mmm, so I cannot cancel it.
      await expectLater(service.cancel('aaa_mmm'), throwsStateError);
      // Nobody can act on someone else's connection.
      await seed(other, third);
      await expectLater(service.end('mmm_zzz'), throwsStateError);
      await expectLater(service.accept('missing'), throwsStateError);
    });

    test('end closes an open connection once', () async {
      await seed(other, me, status: 'accepted');

      await service.end('aaa_zzz');

      final stored = await data('aaa_zzz');
      expect(stored['status'], 'ended');
      expect(await service.watchChats().first, isEmpty);
      await expectLater(service.end('aaa_zzz'), throwsStateError);
    });
  });

  group('roommate confirmation', () {
    test('the second confirmation sets the status to confirmed', () async {
      await seed(other, me, status: 'accepted');

      final mine = await service.confirmRoommate('aaa_zzz');
      expect(mine.isConfirmed, isFalse);
      expect(mine.hasConfirmed(me), isTrue);
      var stored = await data('aaa_zzz');
      expect(stored['confirmedBy'], [me]);
      expect(stored['status'], 'accepted');

      // Confirming again changes nothing.
      await service.confirmRoommate('aaa_zzz');
      expect((await data('aaa_zzz'))['confirmedBy'], [me]);

      final theirs = await signedInAs(other).confirmRoommate('aaa_zzz');
      expect(theirs.isConfirmed, isTrue);
      stored = await data('aaa_zzz');
      expect(stored['confirmedBy'], [me, other]);
      expect(stored['status'], 'confirmed');
      expect(stored['confirmedAt'], isA<Timestamp>());
    });

    test('a pending request cannot be confirmed', () async {
      await seed(other, me);
      await expectLater(service.confirmRoommate('aaa_zzz'), throwsStateError);
    });

    test("the partner's details are read only once both confirmed", () async {
      await db.collection('private').doc(other).set({
        'studentId': '35102',
        'phone': ' +90 532 555 01 02 ',
        'instagram': '',
      });
      await seed(other, me, status: 'accepted', confirmedBy: [other]);
      expect(await service.getPartnerContact('aaa_zzz'), isNull);

      await service.confirmRoommate('aaa_zzz');
      final contact = await service.getPartnerContact('aaa_zzz');

      expect(
        contact,
        const RoommateContact(studentId: '35102', phone: '+90 532 555 01 02'),
      );
    });

    test('a partner without saved details gets an empty student ID', () async {
      await seed(other, me, status: 'confirmed', confirmedBy: [other, me]);
      final contact = await service.getPartnerContact('aaa_zzz');
      expect(contact!.studentId, isEmpty);
      expect(contact.phone, isNull);
    });
  });

  test('reading an older chat does not move it to the top', () async {
    await seed(
      other,
      me,
      status: 'accepted',
      lastMessageAt: DateTime(2026, 12, 1),
      unreadCount: {me: 2, other: 0},
    );
    await seed(
      me,
      third,
      status: 'accepted',
      lastMessageAt: DateTime(2026, 12, 5),
    );

    await service.markRead('aaa_zzz');

    final chats = await service.watchChats().first;
    expect(chats.map((c) => c.id), ['aaa_mmm', 'aaa_zzz']);
  });

  test('markRead clears only my unread count', () async {
    await seed(other, me, status: 'accepted', unreadCount: {me: 3, other: 1});

    await service.markRead('aaa_zzz');

    expect((await data('aaa_zzz'))['unreadCount'], {me: 0, other: 1});
  });

  test('signed out: no uid, and the lists report an error', () async {
    final signedOut = FirebaseConnectionService(
      firestore: db,
      auth: MockFirebaseAuth(),
    );
    expect(signedOut.currentUid, isEmpty);
    await expectLater(signedOut.watchChats(), emitsError(isStateError));
    await expectLater(
      signedOut.sendRequest(otherUid: other, other: otherSummary),
      throwsStateError,
    );
  });

  test('offline, every action stops with an OfflineException', () async {
    db = _OfflineFirestore();
    await seed(other, me);
    final offline = FirebaseConnectionService(
      firestore: db,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: me)),
      timeLimit: const Duration(milliseconds: 20),
    );
    final throwsOffline = throwsA(isA<OfflineException>());

    await expectLater(
      offline.sendRequest(otherUid: third, other: otherSummary),
      throwsOffline,
    );
    await expectLater(offline.accept('aaa_zzz'), throwsOffline);
    await expectLater(offline.decline('aaa_zzz'), throwsOffline);
    await expectLater(offline.cancel('aaa_zzz'), throwsOffline);
    await expectLater(offline.end('aaa_zzz'), throwsOffline);
    await expectLater(offline.confirmRoommate('aaa_zzz'), throwsOffline);
    expect((await data('aaa_zzz'))['status'], 'pending');
  });

  test('nameFromEmail', () {
    expect(
      FirebaseConnectionService.nameFromEmail('ayse.yilmaz@sabanciuniv.edu'),
      'Ayse Yilmaz',
    );
    expect(FirebaseConnectionService.nameFromEmail(''), 'Sabancı student');
  });
}
