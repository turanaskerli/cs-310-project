import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mock_exceptions/mock_exceptions.dart';
import 'package:roommate_finder/services/auth_service.dart';
import 'package:roommate_finder/services/firebase/firebase_auth_service.dart';

void main() {
  const email = 'murad@sabanciuniv.edu';
  const password = 'password123';

  MockUser student({bool verified = true}) =>
      MockUser(uid: 'u1', email: email, isEmailVerified: verified);

  Matcher throwsAuth(String code) =>
      throwsA(isA<AuthException>().having((e) => e.code, 'code', code));

  group('signUp', () {
    test('rejects a non-university email before calling Firebase', () {
      final auth = MockFirebaseAuth();
      final service = FirebaseAuthService(auth: auth);

      expect(
        () => service.signUp(email: 'murad@gmail.com', password: password),
        throwsAuth('invalid-domain'),
      );
      expect(auth.currentUser, isNull);
    });

    test('rejects a short password before calling Firebase', () {
      final service = FirebaseAuthService(auth: MockFirebaseAuth());
      expect(
        () => service.signUp(email: email, password: 'short'),
        throwsAuth('weak-password'),
      );
    });

    test('creates an unverified account with a normalized email', () async {
      final auth = MockFirebaseAuth(verifyEmailAutomatically: false);
      final service = FirebaseAuthService(auth: auth);

      final user = await service.signUp(
        email: '  Murad@SabanciUniv.edu ',
        password: password,
      );

      expect(user.email, email);
      expect(user.emailVerified, isFalse);
      expect(service.currentUser?.uid, user.uid);
    });

    test('explains an email that is already registered', () {
      final auth = MockFirebaseAuth();
      whenCalling(
        Invocation.method(#createUserWithEmailAndPassword, null),
      ).on(auth).thenThrow(FirebaseAuthException(code: 'email-already-in-use'));

      expect(
        () => FirebaseAuthService(
          auth: auth,
        ).signUp(email: email, password: password),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('already exists'),
          ),
        ),
      );
    });
  });

  group('logIn and logOut', () {
    test('logs in and reports the verified state', () async {
      final service = FirebaseAuthService(
        auth: MockFirebaseAuth(mockUser: student()),
      );

      final user = await service.logIn(email: email, password: password);

      expect(user.uid, 'u1');
      expect(user.emailVerified, isTrue);
    });

    test('turns a wrong password into a friendly message', () {
      final auth = MockFirebaseAuth(mockUser: student());
      whenCalling(
        Invocation.method(#signInWithEmailAndPassword, null),
      ).on(auth).thenThrow(FirebaseAuthException(code: 'invalid-credential'));

      expect(
        () => FirebaseAuthService(
          auth: auth,
        ).logIn(email: email, password: 'wrong-pass'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            'Wrong email or password.',
          ),
        ),
      );
    });

    test('logOut signs the user out', () async {
      final service = FirebaseAuthService(
        auth: MockFirebaseAuth(signedIn: true, mockUser: student()),
      );
      expect(service.currentUser, isNotNull);

      await service.logOut();

      expect(service.currentUser, isNull);
    });
  });

  test('authStateChanges reports log in and log out', () async {
    final auth = MockFirebaseAuth(mockUser: student());
    final service = FirebaseAuthService(auth: auth);
    final seen = <String?>[];
    final subscription = service.authStateChanges().listen(
      (user) => seen.add(user?.uid),
    );

    await service.logIn(email: email, password: password);
    await service.logOut();
    await pumpEventQueue();

    expect(seen, containsAllInOrder(['u1', null]));
    await subscription.cancel();
  });

  group('verification', () {
    test('reloadAndCheckVerified is true for a verified account', () async {
      final service = FirebaseAuthService(
        auth: MockFirebaseAuth(signedIn: true, mockUser: student()),
      );
      expect(await service.reloadAndCheckVerified(), isTrue);
    });

    test('reloadAndCheckVerified is false before the link is opened', () async {
      final service = FirebaseAuthService(
        auth: MockFirebaseAuth(
          signedIn: true,
          mockUser: student(verified: false),
        ),
      );
      expect(await service.reloadAndCheckVerified(), isFalse);
    });

    test('resending needs a signed-in user', () {
      final service = FirebaseAuthService(auth: MockFirebaseAuth());
      expect(
        () => service.resendVerificationEmail(),
        throwsAuth('no-current-user'),
      );
    });
  });

  group('password reset', () {
    test('sends the reset email', () async {
      final service = FirebaseAuthService(auth: MockFirebaseAuth());
      await expectLater(service.sendPasswordReset(email), completes);
    });

    test('explains a network failure', () {
      final auth = MockFirebaseAuth();
      whenCalling(Invocation.method(#sendPasswordResetEmail, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'network-request-failed'));

      expect(
        () => FirebaseAuthService(auth: auth).sendPasswordReset(email),
        throwsAuth('network-request-failed'),
      );
    });
  });

  group('deleteAccount', () {
    MockUser recentStudent({Duration since = Duration.zero}) => MockUser(
      uid: 'u1',
      email: email,
      metadata: UserMetadata(
        0,
        DateTime.now().subtract(since).millisecondsSinceEpoch,
      ),
    );

    test('deletes own data, ends connections and signs out', () async {
      final db = FakeFirebaseFirestore();
      for (final c in FirebaseAuthService.ownCollections) {
        await db.collection(c).doc('u1').set({'x': 1});
      }
      await db.collection('users').doc('other').set({'fullName': 'Ayşe'});
      await db
          .collection('recommendations')
          .doc('u1')
          .collection('candidates')
          .doc('other')
          .set({'score': 90});
      await db.collection('connections').doc('other_u1').set({
        'users': ['u1', 'other'],
        'status': 'accepted',
      });
      final service = FirebaseAuthService(
        auth: MockFirebaseAuth(signedIn: true, mockUser: recentStudent()),
        firestore: db,
      );

      await service.deleteAccount();

      for (final c in FirebaseAuthService.ownCollections) {
        expect((await db.collection(c).doc('u1').get()).exists, isFalse);
      }
      expect((await db.collection('users').doc('other').get()).exists, isTrue);
      final candidates = await db
          .collection('recommendations')
          .doc('u1')
          .collection('candidates')
          .get();
      expect(candidates.docs, isEmpty);
      final connection = await db
          .collection('connections')
          .doc('other_u1')
          .get();
      expect(connection.data()!['status'], 'ended');
      expect(service.currentUser, isNull);
    });

    test('asks to log in again before deleting anything', () async {
      final db = FakeFirebaseFirestore();
      await db.collection('users').doc('u1').set({'x': 1});
      final service = FirebaseAuthService(
        auth: MockFirebaseAuth(
          signedIn: true,
          mockUser: recentStudent(since: const Duration(minutes: 30)),
        ),
        firestore: db,
      );

      await expectLater(
        service.deleteAccount(),
        throwsAuth('requires-recent-login'),
      );
      expect((await db.collection('users').doc('u1').get()).exists, isTrue);
    });
  });

  test('every code gets a message, with a safe default', () {
    for (final code in [
      'invalid-email',
      'user-disabled',
      'too-many-requests',
      'operation-not-allowed',
      'requires-recent-login',
    ]) {
      expect(friendlyAuthMessage(code), isNot(friendlyAuthMessage('???')));
    }
    expect(
      friendlyAuthMessage('something-new'),
      'Something went wrong. Please try again.',
    );
  });
}
