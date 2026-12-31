import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/services/firebase/firebase_network_service.dart';

void main() {
  test('is online when the profile comes from the server', () async {
    final service = FirebaseNetworkService(
      firestore: FakeFirebaseFirestore(),
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'me')),
    );
    expect(await service.watchOnline().first, isTrue);
  });

  test('says nothing while nobody is signed in', () async {
    final service = FirebaseNetworkService(
      firestore: FakeFirebaseFirestore(),
      auth: MockFirebaseAuth(),
    );
    expect(await service.watchOnline().isEmpty, isTrue);
  });
}
