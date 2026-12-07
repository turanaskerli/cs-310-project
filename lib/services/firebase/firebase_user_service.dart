import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../models/app_user.dart';
import '../user_service.dart';

/// The signed-in student's profile in Firestore. Owner: Bassam (Package A).
///
/// One profile is split over two documents, following the frozen collection
/// list and the security rules:
/// - `users/{uid}`: the public part that matches and cards show: `fullName`,
///   `sex`, `program`, `year`, `bio`, `photoUrl`. Every verified student can
///   read it, so matching can find the student.
/// - `private/{uid}`: the `studentId`. Only the owner and their confirmed
///   roommate can read it.
///
/// The email is not stored; it comes from the signed-in account.
class FirebaseUserService implements UserService {
  static const usersCollection = 'users';
  static const privateCollection = 'private';

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  FirebaseUserService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _db = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  DocumentReference<Map<String, dynamic>> _publicDoc(String uid) =>
      _db.collection(usersCollection).doc(uid);

  DocumentReference<Map<String, dynamic>> _privateDoc(String uid) =>
      _db.collection(privateCollection).doc(uid);

  /// Follows the signed-in account: null while signed out or before the
  /// student saved a profile, then the profile every time it changes.
  @override
  Stream<AppUser?> watchCurrentUser() =>
      _auth.authStateChanges().asyncExpand((account) {
        if (account == null) return Stream<AppUser?>.value(null);
        // Saving always rewrites `updatedAt` on the public document, so
        // listening to it is enough to notice a new student ID too.
        return _publicDoc(
          account.uid,
        ).snapshots().asyncMap((snapshot) => _toUser(account, snapshot.data()));
      });

  @override
  Future<AppUser?> getCurrentUser() async {
    final account = _auth.currentUser;
    if (account == null) return null;
    final snapshot = await _publicDoc(account.uid).get();
    return _toUser(account, snapshot.data());
  }

  /// Writes the public profile and the private student ID. The uid of
  /// [user] is ignored: a student can only ever save their own profile.
  @override
  Future<void> saveProfile(AppUser user) async {
    final account = _auth.currentUser;
    if (account == null) {
      throw StateError('Sign in before saving a profile.');
    }
    final uid = account.uid;
    final publicRef = _publicDoc(uid);
    final isNew = !(await publicRef.get()).exists;

    await publicRef.set({
      'fullName': user.name.trim(),
      'sex': user.sex,
      'program': user.program,
      'year': user.year,
      'bio': user.bio.trim(),
      // Keep an uploaded photo; a photo picked on the phone stays a local
      // preview until photo upload (Firebase Storage) is added.
      if (user.photoUrl != null) 'photoUrl': user.photoUrl,
      if (isNew) 'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await _privateDoc(uid).set({
      'studentId': user.studentId.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Joins the public document with the private student ID. Returns null if
  /// the student has no profile yet.
  Future<AppUser?> _toUser(User account, Map<String, dynamic>? public) async {
    if (public == null) return null;
    final private = (await _privateDoc(account.uid).get()).data() ?? const {};
    return profileFromDocs(
      uid: account.uid,
      email: account.email ?? '',
      public: public,
      private: private,
    );
  }

  /// Builds an [AppUser] from the two documents. Older profiles used `name`
  /// and `gender`, so those are read as a fallback.
  static AppUser profileFromDocs({
    required String uid,
    required String email,
    required Map<String, dynamic> public,
    Map<String, dynamic> private = const {},
  }) => AppUser(
    uid: uid,
    email: email,
    name: (public['fullName'] ?? public['name']) as String? ?? '',
    sex: (public['sex'] ?? public['gender']) as String? ?? '',
    program: public['program'] as String? ?? '',
    year: (public['year'] as num?)?.toInt() ?? 0,
    bio: public['bio'] as String? ?? '',
    studentId: private['studentId'] as String? ?? '',
    photoUrl: public['photoUrl'] as String?,
  );
}
