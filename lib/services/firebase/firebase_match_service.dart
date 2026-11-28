import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:collection/collection.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';

import '../../models/answer_set.dart';
import '../../models/match_profile.dart';
import '../../models/question.dart';
import '../../models/recommendation.dart';
import '../app_services.dart';
import '../match_service.dart';
import '../matching/matching_engine.dart';
import '../question_bank.dart';
import '../user_service.dart';

/// The signed-in student's suggested roommates, worked out on the phone from
/// Firestore. Owner: Turan.
///
/// The free Spark plan has no Cloud Functions, so matching runs here:
///
/// 1. Reads the student's own submitted answers (`answers/{uid}`) and
///    profile (`users/{uid}`), turns them into per-criterion scores and publishes them at
///    `traits/{uid}`. Raw answers stay private.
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
  final UserService? _userService;
  final MatchingEngine engine;

  List<Question>? _questions;
  Map<String, dynamic>? _published;

  /// The list emitted last, so Match detail can show a comparison without
  /// scoring again.
  List<Recommendation> _latest = const [];

  /// [users] gives the student's sex, name and photo; defaults to
  /// [AppServices.users] at the time of use, so it follows when the profile
  /// service switches to Firebase.
  FirebaseMatchService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    AssetBundle? bundle,
    UserService? users,
    this.engine = const MatchingEngine(),
  }) : _db = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance,
       _bundle = bundle ?? rootBundle,
       _userService = users;

  UserService get _users => _userService ?? AppServices.users;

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
      if (profile == null) {
        _latest = const [];
      } else {
        if (!othersReady) return;
        _latest = engine.recommend(
          profile,
          others.values,
          dismissed: dismissed,
          blocked: blocked,
        );
      }
      controller.add(_latest);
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
          await _publish(profile);
          if (version != answersVersion || controller.isClosed) return;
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
    final cached = _latest.firstWhereOrNull((r) => r.otherUid == otherUid);
    if (cached != null) return cached.comparison;

    final uid = _uid;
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
  /// no submitted questionnaire yet, or no sex on the profile.
  ///
  /// The profile comes from `users/{uid}` ([userData]). Until profiles are
  /// saved to Firestore, it falls back to the profile service.
  Future<MatchProfile?> _myProfile(
    String uid,
    Map<String, dynamic>? answersData,
    Map<String, dynamic>? userData,
  ) async {
    if (answersData == null) return null;
    final answers = AnswerSet.fromMap(answersData);
    if (answers.isDraft) return null;

    final profile = userData != null && _sexOf(userData) != null
        ? (sex: _sexOf(userData)!, summary: _summaryOf(userData))
        : await _profileFromService();
    if (profile == null) return null;

    return MatchProfile.fromAnswers(
      uid: uid,
      sex: profile.sex,
      answers: answers,
      questions: await _loadQuestions(),
      summary: profile.summary,
    );
  }

  /// The profile uses `sex` in the app model and `gender` in the rules;
  /// either works.
  static String? _sexOf(Map<String, dynamic> user) =>
      MatchProfile.normalizeSex(user['sex'] as String?) ??
      MatchProfile.normalizeSex(user['gender'] as String?);

  static OtherSummary _summaryOf(Map<String, dynamic> user) => OtherSummary(
    name: (user['name'] ?? user['fullName']) as String? ?? '',
    photoUrl: user['photoUrl'] as String?,
    program: user['program'] as String? ?? '',
    year: (user['year'] as num?)?.toInt() ?? 0,
  );

  Future<({String sex, OtherSummary summary})?> _profileFromService() async {
    final user = await _users.getCurrentUser();
    final sex = MatchProfile.normalizeSex(user?.sex);
    if (user == null || sex == null) return null;
    return (
      sex: sex,
      summary: OtherSummary(
        name: user.name,
        photoUrl: user.photoUrl,
        program: user.program,
        year: user.year,
      ),
    );
  }

  /// Writes `traits/{uid}` when it changed since the last write.
  Future<void> _publish(MatchProfile me) async {
    final data = me.toMap();
    if (const DeepCollectionEquality().equals(data, _published)) return;
    await _db.collection(traitsCollection).doc(me.uid).set({
      ...data,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _published = data;
  }

  Future<List<Question>> _loadQuestions() async => _questions ??= [
    for (final section in await QuestionBank.load(_bundle))
      ...section.questions,
  ];
}
