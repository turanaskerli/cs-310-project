import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../network_service.dart';

/// Reads the connection from Firestore itself. Owner: Arda.
///
/// Every Firestore update says whether it came from the server or from the
/// phone's cache. Listening to the student's own profile with metadata
/// changes therefore tells when the lists on screen may be out of date, even
/// when the phone has Wi-Fi but no internet.
class FirebaseNetworkService implements NetworkService {
  static const usersCollection = 'users';

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  FirebaseNetworkService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _db = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  @override
  Stream<bool> watchOnline() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return const Stream.empty();
    return _db
        .collection(usersCollection)
        .doc(uid)
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) => !snapshot.metadata.isFromCache)
        .distinct();
  }
}
