import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/models/app_user.dart';
import 'package:roommate_finder/services/firebase/firebase_user_service.dart';

void main() {
  const me = 'uid_me';
  const email = 'ayse.yilmaz@sabanciuniv.edu';

  late FakeFirebaseFirestore db;
  late FirebaseUserService service;

  const profile = AppUser(
    uid: 'ignored',
    email: 'ignored@sabanciuniv.edu',
    name: '  Ayse Yilmaz ',
    sex: 'Female',
    program: 'Economics',
    year: 1,
    bio: ' Quiet and tidy. ',
    studentId: ' 34567 ',
  );

  setUp(() {
    db = FakeFirebaseFirestore();
    service = FirebaseUserService(
      firestore: db,
      auth: MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: me, email: email),
      ),
    );
  });

  Future<Map<String, dynamic>?> docOf(String collection) async =>
      (await db.collection(collection).doc(me).get()).data();

  test('a new student has no profile', () async {
    expect(await service.getCurrentUser(), isNull);
  });

  test('saveProfile splits the profile into users and private', () async {
    await service.saveProfile(profile);

    final public = await docOf('users');
    expect(public, containsPair('fullName', 'Ayse Yilmaz'));
    expect(public, containsPair('sex', 'Female'));
    expect(public, containsPair('program', 'Economics'));
    expect(public, containsPair('year', 1));
    expect(public, containsPair('bio', 'Quiet and tidy.'));
    expect(public!.keys, containsAll(['createdAt', 'updatedAt']));
    // Only fields the security rules allow, and never the student ID.
    expect(
      public.keys.toSet().difference({
        'fullName',
        'sex',
        'program',
        'year',
        'bio',
        'photoUrl',
        'consentVersion',
        'consentAt',
        'createdAt',
        'updatedAt',
      }),
      isEmpty,
    );

    final private = await docOf('private');
    expect(private, containsPair('studentId', '34567'));
    expect(private!.keys.toSet(), {'studentId', 'updatedAt'});
  });

  test('getCurrentUser reads both documents back as my profile', () async {
    await service.saveProfile(profile);

    final user = await service.getCurrentUser();
    expect(user!.uid, me);
    expect(user.email, email);
    expect(user.name, 'Ayse Yilmaz');
    expect(user.sex, 'Female');
    expect(user.year, 1);
    expect(user.studentId, '34567');
  });

  test('editing keeps createdAt and the uploaded photo', () async {
    await db.collection('users').doc(me).set({
      'fullName': 'Old Name',
      'sex': 'Female',
      'program': 'Economics',
      'year': 1,
      'photoUrl': 'https://example.com/me.jpg',
      'createdAt': 'first',
    });

    final current = await service.getCurrentUser();
    await service.saveProfile(current!.copyWith(name: 'New Name'));

    final public = await docOf('users');
    expect(public, containsPair('fullName', 'New Name'));
    expect(public, containsPair('createdAt', 'first'));
    expect(public, containsPair('photoUrl', 'https://example.com/me.jpg'));
  });

  test('watchCurrentUser emits null, then the saved profile', () async {
    final emitted = service.watchCurrentUser().take(2).toList();
    await Future<void>.delayed(Duration.zero);
    await service.saveProfile(profile);

    final values = await emitted;
    expect(values.first, isNull);
    expect(values.last!.name, 'Ayse Yilmaz');
  });

  test('signed out: no profile, and saving is refused', () async {
    final signedOut = FirebaseUserService(
      firestore: db,
      auth: MockFirebaseAuth(),
    );

    expect(await signedOut.getCurrentUser(), isNull);
    expect(await signedOut.watchCurrentUser().first, isNull);
    expect(() => signedOut.saveProfile(profile), throwsStateError);
  });

  test('the first save records the consent the student agreed to', () async {
    await service.saveProfile(profile);

    final public = await docOf('users');
    expect(
      public,
      containsPair('consentVersion', FirebaseUserService.consentVersion),
    );
    expect(public!.keys, contains('consentAt'));
  });

  test('editing keeps the original consent record', () async {
    await db.collection('users').doc(me).set({
      'fullName': 'Ayse',
      'consentVersion': '1',
      'consentAt': 'first',
    });

    await service.saveProfile(profile);

    expect(await docOf('users'), containsPair('consentAt', 'first'));
  });

  test('a profile saved before consent was recorded gets it', () async {
    await db.collection('users').doc(me).set({'fullName': 'Ayse'});

    await service.saveProfile(profile);

    expect(
      await docOf('users'),
      containsPair('consentVersion', FirebaseUserService.consentVersion),
    );
  });

  group('photo', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('photo_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    File photoOf(int bytes) =>
        File('${dir.path}/photo.jpg')..writeAsBytesSync(List.filled(bytes, 7));

    test('a picked photo is saved in the profile as a data URL', () async {
      final photo = photoOf(1000);

      await service.saveProfile(profile.copyWith(localPhotoPath: photo.path));

      final url = (await docOf('users'))!['photoUrl'] as String;
      expect(url, startsWith('data:image/jpeg;base64,'));
      expect(UriData.parse(url).contentAsBytes(), photo.readAsBytesSync());
      final user = await service.getCurrentUser();
      expect(user!.photoUrl, url);
    });

    test('a picked file that is gone keeps the saved photo', () async {
      await service.saveProfile(
        profile.copyWith(
          photoUrl: 'https://example.com/me.jpg',
          localPhotoPath: '${dir.path}/missing.jpg',
        ),
      );

      expect(
        await docOf('users'),
        containsPair('photoUrl', 'https://example.com/me.jpg'),
      );
    });

    test('saving without a photo removes the saved one', () async {
      await db.collection('users').doc(me).set({
        'fullName': 'Ayse',
        'photoUrl': 'https://example.com/me.jpg',
      });

      await service.saveProfile(profile);

      expect((await docOf('users'))!.containsKey('photoUrl'), isFalse);
    });

    test('a photo that is too large is refused', () {
      final photo = photoOf(FirebaseUserService.maxPhotoChars);

      expect(
        service.saveProfile(profile.copyWith(localPhotoPath: photo.path)),
        throwsA(isA<PhotoTooLargeException>()),
      );
    });
  });

  test('older profiles with name and gender still load', () {
    final user = FirebaseUserService.profileFromDocs(
      uid: me,
      email: email,
      public: {'name': 'Old Style', 'gender': 'Male'},
    );

    expect(user.name, 'Old Style');
    expect(user.sex, 'Male');
  });
}
