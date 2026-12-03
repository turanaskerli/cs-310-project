import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../auth_service.dart';

/// [AuthService] backed by Firebase Authentication (email and password).
///
/// Every Firebase error is turned into an [AuthException] with a friendly
/// message, so screens only ever catch one exception type.
class FirebaseAuthService implements AuthService {
  final FirebaseAuth _auth;
  final FirebaseFirestore? _firestore;

  FirebaseAuthService({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _firestore = firestore;

  // Only deleteAccount needs Firestore, so it is looked up lazily.
  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  /// Firebase refuses to delete an account whose last sign-in is older
  /// than this.
  static const recentLoginWindow = Duration(minutes: 5);

  /// The student's own documents, each keyed by their uid.
  static const ownCollections = [
    'users',
    'private',
    'answers',
    'traits',
    'blocks',
    'pushTokens',
  ];

  static AuthUser? _toAuthUser(User? user) => user == null
      ? null
      : AuthUser(
          uid: user.uid,
          email: user.email ?? '',
          emailVerified: user.emailVerified,
        );

  /// Runs a Firebase call and converts its errors.
  Future<T> _run<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on FirebaseAuthException catch (e) {
      throw AuthException.fromCode(e.code);
    }
  }

  User get _signedInUser {
    final user = _auth.currentUser;
    if (user == null) throw AuthException.fromCode('no-current-user');
    return user;
  }

  // idTokenChanges() fires on sign-in, sign-out and whenever a new sign-in
  // token arrives, but not on reload(). So after the email is verified,
  // screens hear about it only once the token that says "verified" is in
  // use (reloadAndCheckVerified refreshes it). userChanges() fired on the
  // reload, while Firestore still sent the old token, and the security
  // rules refused the first reads (Matches showed an error).
  @override
  Stream<AuthUser?> authStateChanges() =>
      _auth.idTokenChanges().map(_toAuthUser);

  @override
  AuthUser? get currentUser => _toAuthUser(_auth.currentUser);

  @override
  Future<AuthUser> signUp({required String email, required String password}) {
    checkSignUpInput(email, password);
    return _run(() async {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: _normalize(email),
        password: password,
      );
      final user = credential.user!;
      await user.sendEmailVerification();
      return _toAuthUser(user)!;
    });
  }

  @override
  Future<void> resendVerificationEmail() =>
      _run(() => _signedInUser.sendEmailVerification());

  @override
  Future<bool> reloadAndCheckVerified() => _run(() async {
    await _signedInUser.reload();
    final user = _auth.currentUser;
    if (user == null || !user.emailVerified) return false;
    // The security rules read email_verified from the ID token, which only
    // changes when the token is refreshed, so refresh it now.
    await user.getIdToken(true);
    return true;
  });

  @override
  Future<AuthUser> logIn({required String email, required String password}) =>
      _run(() async {
        final credential = await _auth.signInWithEmailAndPassword(
          email: _normalize(email),
          password: password,
        );
        return _toAuthUser(credential.user)!;
      });

  @override
  Future<void> logOut() => _run(_auth.signOut);

  @override
  Future<void> sendPasswordReset(String email) =>
      _run(() => _auth.sendPasswordResetEmail(email: _normalize(email)));

  /// Deletes the account on the free Spark plan, without a Cloud Function:
  ///
  /// 1. checks the login is recent, so step 5 cannot fail after the data is
  ///    already gone;
  /// 2. ends the student's open connections (the partner keeps a read-only
  ///    chat);
  /// 3. deletes their own recommendation list;
  /// 4. deletes their profile, private details, answers, match profile
  ///    (traits), blocks and push tokens in one batch;
  /// 5. deletes the login account.
  ///
  /// Reports they sent are kept for moderation. Removing them from other
  /// students' recommendations needs admin rights, so the matching code
  /// skips accounts whose `users` document no longer exists.
  @override
  Future<void> deleteAccount() => _run(() async {
    final user = _signedInUser;
    final lastSignIn = user.metadata.lastSignInTime;
    if (lastSignIn == null ||
        DateTime.now().difference(lastSignIn) > recentLoginWindow) {
      throw AuthException.fromCode('requires-recent-login');
    }
    final uid = user.uid;

    try {
      final connections = await _db
          .collection('connections')
          .where('users', arrayContains: uid)
          .get();
      for (final doc in connections.docs) {
        final status = doc.data()['status'];
        if (const {'pending', 'accepted', 'confirmed'}.contains(status)) {
          await doc.reference.update({'status': 'ended'});
        }
      }

      final batch = _db.batch();
      final candidates = await _db
          .collection('recommendations')
          .doc(uid)
          .collection('candidates')
          .get();
      for (final doc in candidates.docs) {
        batch.delete(doc.reference);
      }
      for (final collection in ownCollections) {
        batch.delete(_db.collection(collection).doc(uid));
      }
      await batch.commit();
    } on FirebaseException catch (e) {
      throw AuthException.fromCode(e.code);
    }

    await user.delete();
    await _auth.signOut();
  });

  static String _normalize(String email) => email.trim().toLowerCase();
}
