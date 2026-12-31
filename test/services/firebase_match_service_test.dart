import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/models/match_profile.dart';
import 'package:roommate_finder/models/recommendation.dart';
import 'package:roommate_finder/services/firebase/firebase_match_service.dart';

import '../helpers/offline_firestore.dart';
import '../helpers/test_data.dart';

void main() {
  const uid = 'me';

  late FakeFirebaseFirestore db;
  late FirebaseMatchService service;

  /// A student whose every criterion score is [self].
  Map<String, dynamic> traitsDoc(
    String name, {
    String sex = 'male',
    double self = 1.5,
    List<String> flags = const [],
  }) => MatchProfile(
    uid: name,
    sex: sex,
    traits: {
      for (final key in [
        'sleep',
        'cleanliness',
        'noise',
        'guests',
        'study',
        'sharing',
        'social',
        'temperature',
      ])
        key: TraitScore(self: self),
    },
    flags: flags,
    summary: OtherSummary(name: name, program: 'Economics', year: 1),
  ).toMap();

  Future<void> addStudent(String id, Map<String, dynamic> data) =>
      db.collection('traits').doc(id).set(data);

  Future<void> submitAnswers({bool isDraft = false}) =>
      db.collection('answers').doc(uid).set({
        'answers': firstOptionAnswers(),
        'dealbreakers': <String>[],
        'isDraft': isDraft,
      });

  Future<void> saveProfile({String sex = 'Male', String id = uid}) =>
      db.collection('users').doc(id).set({
        'fullName': 'Turan',
        'sex': sex,
        'program': 'Computer Science and Engineering',
        'year': 2,
      });

  FirebaseMatchService serviceFor(MockFirebaseAuth auth) =>
      FirebaseMatchService(
        firestore: db,
        auth: auth,
        bundle: FileAssetBundle(),
      );

  /// The first list the service emits.
  Future<List<Recommendation>> firstList() =>
      service.watchRecommendations().first;

  setUp(() {
    db = FakeFirebaseFirestore();
    service = serviceFor(
      MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid)),
    );
  });
  tearDown(() => service.dispose());

  test('no matches before the questionnaire is submitted', () async {
    await saveProfile();
    await addStudent('ali', traitsDoc('ali'));

    expect(await firstList(), isEmpty);

    await submitAnswers(isDraft: true);
    expect(await firstList(), isEmpty);
    expect((await db.collection('traits').doc(uid).get()).exists, isFalse);
  });

  test('publishes the student\'s own scores to traits/{uid}', () async {
    await saveProfile();
    await submitAnswers();

    await firstList();

    final doc = (await db.collection('traits').doc(uid).get()).data()!;
    expect(doc['sex'], 'male');
    expect(doc['summary']['name'], 'Turan');
    expect((doc['traits'] as Map).keys, hasLength(8));
    expect(doc['updatedAt'], isNotNull);
    expect(doc.containsKey('answers'), isFalse);
  });

  test('only same-sex students within the margin, best first', () async {
    await saveProfile();
    await submitAnswers();
    await addStudent('close', traitsDoc('close', self: 1.5));
    await addStudent('ok', traitsDoc('ok', self: 2.5));
    await addStudent('far', traitsDoc('far', self: 4.5));
    await addStudent('female', traitsDoc('female', sex: 'female'));
    await addStudent('smoker', traitsDoc('smoker', flags: ['smoking']));

    final list = await firstList();

    // 'far' is about two steps away everywhere; 'female' is the other sex.
    expect(
      list.map((r) => r.otherUid),
      unorderedEquals(['close', 'smoker', 'ok']),
    );
    final scores = list.map((r) => r.score).toList();
    expect(scores, [...scores]..sort((a, b) => b.compareTo(a)));
    expect(scores.every((s) => s >= 75), isTrue);
    expect(list.first.comparison, hasLength(8));
  });

  test('dealbreakers filter out students they apply to', () async {
    await saveProfile();
    await db.collection('answers').doc(uid).set({
      'answers': firstOptionAnswers(),
      'dealbreakers': ['smoking'],
      'isDraft': false,
    });
    await addStudent('smoker', traitsDoc('smoker', flags: ['smoking']));
    await addStudent('ali', traitsDoc('ali'));

    final list = await firstList();
    expect(list.map((r) => r.otherUid), ['ali']);
  });

  test('a female student only sees female students', () async {
    await saveProfile(sex: 'Female');
    await submitAnswers();
    await addStudent('ayse', traitsDoc('ayse', sex: 'female'));
    await addStudent('ali', traitsDoc('ali'));

    final list = await firstList();
    expect(list.map((r) => r.otherUid), ['ayse']);
  });

  test('no profile in Firestore: no matches and no traits written', () async {
    await submitAnswers();
    await addStudent('ali', traitsDoc('ali'));

    expect(await firstList(), isEmpty);
    expect((await db.collection('traits').doc(uid).get()).exists, isFalse);
  });

  test('a profile without a sex: no matches and no traits written', () async {
    await db.collection('users').doc(uid).set({'fullName': 'Turan'});
    await submitAnswers();
    await addStudent('ali', traitsDoc('ali'));

    expect(await firstList(), isEmpty);
    expect((await db.collection('traits').doc(uid).get()).exists, isFalse);
  });

  test('a new student appears without a refresh', () async {
    await saveProfile();
    await submitAnswers();
    await addStudent('ali', traitsDoc('ali'));

    final lists = <List<Recommendation>>[];
    final sub = service.watchRecommendations().listen(lists.add);
    await pumpEventQueue();
    await addStudent('veli', traitsDoc('veli'));
    await pumpEventQueue();
    await sub.cancel();

    expect(lists.first.map((r) => r.otherUid), ['ali']);
    expect(lists.last.map((r) => r.otherUid), ['ali', 'veli']);
  });

  test('dismiss stores the choice and removes the student', () async {
    await saveProfile();
    await submitAnswers();
    await addStudent('ali', traitsDoc('ali'));
    await addStudent('veli', traitsDoc('veli'));

    final lists = <List<Recommendation>>[];
    final sub = service.watchRecommendations().listen(lists.add);
    await pumpEventQueue();
    await service.dismiss('ali');
    await pumpEventQueue();
    await sub.cancel();

    expect(lists.last.map((r) => r.otherUid), ['veli']);
    final doc = await db
        .collection('recommendations')
        .doc(uid)
        .collection('candidates')
        .doc('ali')
        .get();
    expect(doc.data(), {'dismissed': true});
  });

  test('blocked students are left out', () async {
    await saveProfile();
    await submitAnswers();
    await addStudent('ali', traitsDoc('ali'));
    await addStudent('veli', traitsDoc('veli'));
    await db.collection('blocks').doc(uid).set({
      'uids': ['veli'],
    });

    expect((await firstList()).map((r) => r.otherUid), ['ali']);
  });

  test('getComparison works with and without a loaded list', () async {
    await saveProfile();
    await submitAnswers();
    await addStudent('ali', traitsDoc('ali'));

    final fresh = await service.getComparison('ali');
    expect(fresh, hasLength(8));

    await firstList();
    expect(await service.getComparison('ali'), fresh);
    expect(await service.getComparison('nobody'), isEmpty);
  });

  group('when the signed-in student changes', () {
    late MockFirebaseAuth auth;

    setUp(() {
      auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid));
      service = serviceFor(auth);
    });
    Future<void> signInAs(String id) async {
      await auth.signOut();
      auth.mockUser = MockUser(uid: id);
      await auth.signInWithCustomToken('token');
      await pumpEventQueue();
    }

    test('the next student does not get the previous matches', () async {
      await saveProfile();
      await submitAnswers();
      await addStudent('ali', traitsDoc('ali'));
      await firstList();
      expect(await service.getComparison('ali'), hasLength(8));

      // A new student with no questionnaire yet.
      await signInAs('newcomer');

      expect(await service.getComparison('ali'), isEmpty);
      expect(await service.watchRecommendations().first, isEmpty);
    });

    test('a recreated account gets its traits written again', () async {
      await saveProfile();
      await submitAnswers();
      await firstList();
      expect((await db.collection('traits').doc(uid).get()).exists, isTrue);

      // Account deletion removes traits/{uid}; the same uid signs in again
      // with the same answers and profile.
      await db.collection('traits').doc(uid).delete();
      await signInAs(uid);
      await firstList();

      expect((await db.collection('traits').doc(uid).get()).exists, isTrue);
    });

    test('a stream left open by the previous student does not fill the '
        'next one\'s cache', () async {
      await saveProfile();
      await submitAnswers();
      await addStudent('ali', traitsDoc('ali'));
      final lists = <List<Recommendation>>[];
      final sub = service.watchRecommendations().listen(lists.add);
      await pumpEventQueue();

      await signInAs('newcomer');
      await addStudent('veli', traitsDoc('veli'));
      await pumpEventQueue();
      await sub.cancel();

      expect(await service.getComparison('ali'), isEmpty);
    });
  });

  test('signed out: the stream reports an error', () async {
    service = serviceFor(MockFirebaseAuth());

    final error = Completer<Object>();
    service.watchRecommendations().listen((_) {}, onError: error.complete);

    expect(await error.future, isA<StateError>());
  });

  test('cached matches appear while publishing traits is pending', () async {
    await saveProfile();
    await submitAnswers();
    await addStudent('ali', traitsDoc('ali'));
    final offline = OfflineFirestore(db, 'traits');
    addTearDown(() {
      if (!offline.reconnect.isCompleted) offline.reconnect.complete();
    });
    final matches = FirebaseMatchService(
      firestore: offline,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid)),
      bundle: FileAssetBundle(),
    );
    addTearDown(matches.dispose);
    final lists = StreamIterator(matches.watchRecommendations());
    addTearDown(lists.cancel);
    expect(await lists.moveNext().timeout(const Duration(seconds: 2)), isTrue);
    expect(offline.pending, isTrue);
    expect(lists.current.single.otherUid, 'ali');

    offline.reconnect.complete();
    await addStudent('veli', traitsDoc('veli'));
    expect(await lists.moveNext().timeout(const Duration(seconds: 2)), isTrue);
    expect(lists.current.map((r) => r.otherUid), ['ali', 'veli']);
  });
}
