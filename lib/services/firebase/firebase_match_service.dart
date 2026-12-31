import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:collection/collection.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';

import '../../models/answer_set.dart';
import '../../models/match_profile.dart';
import '../../models/question.dart';
import '../../models/recommendation.dart';
import '../match_service.dart';
import '../matching/matching_engine.dart';
import '../question_bank.dart';

/// The signed-in student's suggested roommates, worked out on the phone from
/// Firestore. Owner: Turan.
///
/// The free Spark plan has no Cloud Functions, so matching runs here:
///
/// 1. Reads the student's own submitted answers (`answers/{uid}`) and
///    profile (`users/{uid}`), turns them into per-criterion scores and
///    publishes them at `traits/{uid}`. Raw answers stay private. Nothing is
///    published until the profile in Firestore has a sex.
/// 2. Listens to the `traits` of every student of the same sex.
/// 3. Scores each pair with [MatchingEngine] and emits those within the
///    margin, best first. Hidden students
///    (`recommendations/{uid}/candidates/{otherUid}.dismissed`) and blocked
///    ones (`blocks/{uid}`) are left out.
///
/// Every step is a live listener, so a new student finishing the
/// questionnaire, a resubmitted questionnaire or a hidden card updates the
/// list without a refresh.
class FirebaseMatchService implements MatchService {
  static const answersCollection = 'answers';
  static const usersCollection = 'users';
  static const traitsCollection = 'traits';
  static const recommendationsCollection = 'recommendations';
  static const candidatesCollection = 'candidates';
  static const blocksCollection = 'blocks';

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;
  final AssetBundle _bundle;
  final MatchingEngine engine;

  List<Question>? _questions;

  /// The student the two caches below belong to. One service instance is
  /// shared by every account that signs in on this phone, so the caches are
  /// only used for this uid and are cleared when the signed-in user changes.
  String? _cacheUid;

  /// What was last written to `traits/{_cacheUid}`, to skip identical writes.
  Map<String, dynamic>? _published;

  /// The list emitted last for [_cacheUid], so Match detail can show a
  /// comparison without scoring again.
  List<Recommendation> _latest = const [];

  late final StreamSubscription<User?> _authChanges;

  FirebaseMatchService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    AssetBundle? bundle,
    this.engine = const MatchingEngine(),
  }) : _db = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance,
       _bundle = bundle ?? rootBundle {
    // Sign-out, account deletion and switching accounts all pass through
    // here. Clearing on sign-out also makes a student who signs in again
    // (e.g. a recreated account) get their traits written again.
    _authChanges = _auth.authStateChanges().listen((user) {
      if (user?.uid != _cacheUid) _clearCache(user?.uid);
    });
  }

  /// Stops following sign-ins. Call when the service is no longer used.
  Future<void> dispose() => _authChanges.cancel();

  void _clearCache(String? uid) {
    _cacheUid = uid;
    _published = null;
    _latest = const [];
  }

  /// Makes the caches belong to [uid], clearing them if they were another
  /// student's.
  void _useCacheFor(String uid) {
    if (_cacheUid != uid) _clearCache(uid);
  }

  String get _uid {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Sign in before loading matches.');
    }
    return user.uid;
  }

  CollectionReference<Map<String, dynamic>> _candidates(String uid) => _db
      .collection(recommendationsCollection)
      .doc(uid)
      .collection(candidatesCollection);

  @override
  Stream<List<Recommendation>> watchRecommendations() {
    final subscriptions = <StreamSubscription<dynamic>>[];
    StreamSubscription<dynamic>? othersSub;
    late final StreamController<List<Recommendation>> controller;

    late String uid;
    MatchProfile? me;
    String? othersSex;
    var others = <String, MatchProfile>{};
    var dismissed = <String>{};
    var blocked = <String>{};
    var meReady = false;
    var othersReady = false;
    var dismissedReady = false;
    var blockedReady = false;
    var answersVersion = 0;

    void emit() {
      if (controller.isClosed) return;
      if (!meReady || !dismissedReady || !blockedReady) return;
      final profile = me;
      var list = const <Recommendation>[];
      if (profile != null) {
        if (!othersReady) return;
        list = engine.recommend(
          profile,
          others.values,
          dismissed: dismissed,
          blocked: blocked,
        );
      }
      // A stream still open for a student who signed out must not fill the
      // next student's cache.
      if (_auth.currentUser?.uid == uid) {
        _useCacheFor(uid);
        _latest = list;
      }
      controller.add(list);
    }

    void fail(Object error, [StackTrace? stack]) {
      if (!controller.isClosed) controller.addError(error, stack);
    }

    void watchOthers(String sex) {
      if (othersSex == sex) return;
      othersSex = sex;
      othersReady = false;
      others = {};
      othersSub?.cancel();
      othersSub = _db
          .collection(traitsCollection)
          .where('sex', isEqualTo: sex)
          .snapshots()
          .listen((snapshot) {
            others = {
              for (final doc in snapshot.docs)
                if (doc.id != uid)
                  doc.id: MatchProfile.fromMap(doc.id, doc.data()),
            };
            othersReady = true;
            emit();
          }, onError: fail);
    }

    Map<String, dynamic>? answersData;
    Map<String, dynamic>? userData;
    var answersLoaded = false;
    var userLoaded = false;

    Future<void> rebuildMe() async {
      if (!answersLoaded || !userLoaded) return;
      // Answers or the profile can change again while this runs; only the
      // newest version may update the list.
      final version = ++answersVersion;
      try {
        final profile = await _myProfile(uid, answersData, userData);
        if (version != answersVersion || controller.isClosed) return;
        me = profile;
        if (profile != null) {
          // Firestore queues writes offline. Keep listening to cached candidates
          // while the server acknowledgement is pending.
          unawaited(
            _publish(profile).catchError((Object error, StackTrace stack) {
              if (version == answersVersion && _auth.currentUser?.uid == uid) {
                fail(error, stack);
              }
            }),
          );
          watchOthers(profile.sex);
        }
        meReady = true;
        emit();
      } catch (e, s) {
        fail(e, s);
      }
    }

    controller = StreamController<List<Recommendation>>(
      onListen: () {
        try {
          uid = _uid;
        } catch (e, s) {
          fail(e, s);
          return;
        }
        subscriptions
          ..add(
            _db.collection(answersCollection).doc(uid).snapshots().listen((
              snapshot,
            ) {
              answersData = snapshot.data();
              answersLoaded = true;
              rebuildMe();
            }, onError: fail),
          )
          ..add(
            _db.collection(usersCollection).doc(uid).snapshots().listen((
              snapshot,
            ) {
              userData = snapshot.data();
              userLoaded = true;
              rebuildMe();
            }, onError: fail),
          )
          ..add(
            _candidates(uid).snapshots().listen((snapshot) {
              dismissed = {
                for (final doc in snapshot.docs)
                  if (doc.data()['dismissed'] == true) doc.id,
              };
              dismissedReady = true;
              emit();
            }, onError: fail),
          )
          ..add(
            _db.collection(blocksCollection).doc(uid).snapshots().listen((
              snapshot,
            ) {
              blocked = {
                ...(snapshot.data()?['uids'] as List? ?? const [])
                    .cast<String>(),
              };
              blockedReady = true;
              emit();
            }, onError: fail),
          );
      },
      onCancel: () async {
        await othersSub?.cancel();
        for (final s in subscriptions) {
          await s.cancel();
        }
        await controller.close();
      },
    );
    return controller.stream;
  }

  @override
  Future<List<TraitComparison>> getComparison(String otherUid) async {
    final uid = _uid;
    _useCacheFor(uid);
    final cached = _latest.firstWhereOrNull((r) => r.otherUid == otherUid);
    if (cached != null) return cached.comparison;

    final answers = await _db.collection(answersCollection).doc(uid).get();
    final user = await _db.collection(usersCollection).doc(uid).get();
    final me = await _myProfile(uid, answers.data(), user.data());
    if (me == null) return const [];
    final other = await _db.collection(traitsCollection).doc(otherUid).get();
    final data = other.data();
    if (data == null) return const [];
    return engine.score(me, MatchProfile.fromMap(otherUid, data))?.comparison ??
        const [];
  }

  @override
  Future<void> dismiss(String otherUid) => _candidates(
    _uid,
  ).doc(otherUid).set({'dismissed': true}, SetOptions(merge: true));

  /// The student's own match profile, or null while they cannot be matched:
  /// no submitted questionnaire yet, or no `users/{uid}` profile with a sex.
  /// Only the Firestore profile counts, so placeholder profile data is never
  /// published to other students.
  Future<MatchProfile?> _myProfile(
    String uid,
    Map<String, dynamic>? answersData,
    Map<String, dynamic>? userData,
  ) async {
    if (answersData == null) return null;
    final answers = AnswerSet.fromMap(answersData);
    if (answers.isDraft) return null;

    if (userData == null) return null;
    final sex = _sexOf(userData);
    if (sex == null) return null;

    return MatchProfile.fromAnswers(
      uid: uid,
      sex: sex,
      answers: answers,
      questions: await _loadQuestions(),
      summary: _summaryOf(userData),
    );
  }

  /// Profiles store `sex`; older documents may still have `gender`.
  static String? _sexOf(Map<String, dynamic> user) =>
      MatchProfile.normalizeSex(user['sex'] as String?) ??
      MatchProfile.normalizeSex(user['gender'] as String?);

  static OtherSummary _summaryOf(Map<String, dynamic> user) => OtherSummary(
    name: (user['fullName'] ?? user['name']) as String? ?? '',
    photoUrl: user['photoUrl'] as String?,
    program: user['program'] as String? ?? '',
    year: (user['year'] as num?)?.toInt() ?? 0,
  );

  /// Writes `traits/{uid}` when it changed since the last write.
  Future<void> _publish(MatchProfile me) async {
    _useCacheFor(me.uid);
    final data = me.toMap();
    if (const DeepCollectionEquality().equals(data, _published)) return;
    await _db.collection(traitsCollection).doc(me.uid).set({
      ...data,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    // Only remember the write if the same student is still signed in.
    if (_cacheUid == me.uid) _published = data;
  }

  Future<List<Question>> _loadQuestions() async => _questions ??= [
    for (final section in await QuestionBank.load(_bundle))
      ...section.questions,
  ];
}
