import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
///   read it, so matching can find the student. It also records which
///   privacy notice the student agreed to (`consentVersion`, `consentAt`).
///   The photo is a small JPEG stored as a data URL, since the project has
///   no Firebase Storage.
/// - `private/{uid}`: the `studentId`. Only the owner and their confirmed
///   roommate can read it.
///
/// The email is not stored; it comes from the signed-in account.
class FirebaseUserService implements UserService {
  static const usersCollection = 'users';
  static const privateCollection = 'private';

  /// The version of the privacy notice on the Consent screen. Change it
  /// whenever that text changes.
  static const consentVersion = '1';

  /// The largest photo saved, in characters of its data URL. A Firestore
  /// document holds at most 1 MiB, and the photo is also copied into
  /// connection summaries, so it must stay small. The picker already shrinks
  /// photos to about 30-60 KB. `firestore.rules` checks the same limit.
  static const maxPhotoChars = 300 * 1024;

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
  /// The photo follows [user] too: a new [AppUser.localPhotoPath] replaces
  /// it, and no `photoUrl` and no local photo removes it.
  @override
  Future<void> saveProfile(AppUser user) async {
    final account = _auth.currentUser;
    if (account == null) {
      throw StateError('Sign in before saving a profile.');
    }
    final uid = account.uid;
    final publicRef = _publicDoc(uid);
    final stored = (await publicRef.get()).data();
    final isNew = stored == null;
    // The Consent screen is the only way into the profile form during
    // sign-up, so a profile without a consent record agreed to this one.
    final needsConsent = stored?['consentVersion'] == null;

    // A photo just picked on the phone replaces the saved one.
    final localPhoto = user.localPhotoPath;
    var photoUrl = user.photoUrl;
    if (localPhoto != null) {
      try {
        photoUrl = await photoDataUrl(localPhoto);
      } on FileSystemException {
        // The picked file is gone (e.g. the cache was cleared): keep the
        // saved photo rather than failing the whole save.
      }
    }

    await publicRef.set({
      'fullName': user.name.trim(),
      'sex': user.sex,
      'program': user.program,
      'year': user.year,
      'bio': user.bio.trim(),
      // The saved photo is exactly the one in [user]: none removes it.
      'photoUrl': photoUrl ?? FieldValue.delete(),
      if (needsConsent) 'consentVersion': consentVersion,
      if (needsConsent) 'consentAt': FieldValue.serverTimestamp(),
      if (isNew) 'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await _privateDoc(uid).set({
      'studentId': user.studentId.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// The photo at [path] as a `data:image/jpeg;base64,...` URL. The project
  /// has no Firebase Storage, so the photo itself is stored in `photoUrl`.
  /// `MatchAvatar` shows both data URLs and normal links.
  static Future<String> photoDataUrl(String path) async {
    final bytes = await File(path).readAsBytes();
    final url = 'data:image/jpeg;base64,${base64Encode(bytes)}';
    if (url.length > maxPhotoChars) {
      throw const PhotoTooLargeException();
    }
    return url;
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

/// The picked photo is too big to store in the profile.
class PhotoTooLargeException implements Exception {
  const PhotoTooLargeException();

  @override
  String toString() => 'This photo is too large. Please pick a smaller one.';
}
