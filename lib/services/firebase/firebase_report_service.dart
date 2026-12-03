import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../models/blocked_student.dart';
import '../../models/report.dart';
import '../report_service.dart';

/// Reports and blocks in Firestore. Owner: Murad (Package B).
///
/// - `reports/{id}`: create only. Nobody can read or change a report from the
///   app; moderators use the console.
/// - `blocks/{uid}`: the uids this student blocked, in a `uids` array. Only
///   the owner can read it; matching reads it with admin rights.
///
/// Blocking also ends any open connection with that student, so a blocked
/// student disappears from Requests and Chats.
///
/// Field names follow the frozen collection list (Work Split, Section 4).
class FirebaseReportService implements ReportService {
  static const reportsCollection = 'reports';
  static const blocksCollection = 'blocks';
  static const connectionsCollection = 'connections';
  static const usersCollection = 'users';

  /// Same limit as the security rules.
  static const maxDetailsLength = 500;

  /// Connection states that blocking ends.
  static const openStatuses = {'pending', 'accepted', 'confirmed'};

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  FirebaseReportService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _db = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  String get _uid {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Sign in before reporting or blocking.');
    }
    return user.uid;
  }

  DocumentReference<Map<String, dynamic>> _blocksDoc(String uid) =>
      _db.collection(blocksCollection).doc(uid);

  /// The connection id used by Package D: both uids sorted, joined by '_'.
  static String connectionId(String a, String b) =>
      a.compareTo(b) < 0 ? '${a}_$b' : '${b}_$a';

  @override
  Future<Report> submitReport({
    required String reportedUid,
    required ReportReason reason,
    String details = '',
    bool block = false,
  }) async {
    final me = _uid;
    final text = details.trim();
    if (reportedUid == me) {
      throw ArgumentError.value(reportedUid, 'reportedUid', 'cannot be you');
    }
    if (reason == ReportReason.other && text.isEmpty) {
      throw ArgumentError.value(details, 'details', 'required for "other"');
    }
    if (text.length > maxDetailsLength) {
      throw ArgumentError.value(
        details,
        'details',
        'must be at most $maxDetailsLength characters',
      );
    }

    final ref = _db.collection(reportsCollection).doc();
    await ref.set({
      'reporterId': me,
      'reportedId': reportedUid,
      'reason': reason.name,
      'details': text,
      'blocked': block,
      'status': 'open',
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (block) await this.block(reportedUid);

    // The report cannot be read back (create only), so build it from what
    // was written; the server time is close enough for the screen.
    return Report(
      id: ref.id,
      reporterUid: me,
      reportedUid: reportedUid,
      reason: reason,
      details: text,
      blocked: block,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<void> block(String uid) async {
    final me = _uid;
    if (uid == me) throw ArgumentError.value(uid, 'uid', 'cannot be you');

    // Merge with arrayUnion: creates the document the first time, and never
    // adds the same uid twice.
    await _blocksDoc(me).set({
      'uids': FieldValue.arrayUnion([uid]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await _endConnectionWith(me, uid);
  }

  @override
  Future<void> unblock(String uid) async {
    final me = _uid;
    // Unblocking does not reopen an ended connection; they can match again.
    await _blocksDoc(me).set({
      'uids': FieldValue.arrayRemove([uid]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Stream<Set<String>> watchBlocked() => _blocksDoc(_uid).snapshots().map((s) {
    final uids = s.data()?['uids'];
    return uids is List ? uids.whereType<String>().toSet() : <String>{};
  });

  /// Each blocked uid with the name and photo from its public profile. A
  /// profile that no longer exists still appears, so it can be unblocked.
  @override
  Stream<List<BlockedStudent>> watchBlockedStudents() =>
      watchBlocked().asyncMap((uids) async {
        final students = await Future.wait(uids.map(_blockedStudent));
        students.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        return students;
      });

  Future<BlockedStudent> _blockedStudent(String uid) async {
    final data = (await _db.collection(usersCollection).doc(uid).get()).data();
    // Older profiles used 'name' instead of 'fullName'.
    final name = (data?['fullName'] ?? data?['name']) as String?;
    return BlockedStudent(
      uid: uid,
      name: (name == null || name.trim().isEmpty)
          ? BlockedStudent.unknownName
          : name.trim(),
      photoUrl: data?['photoUrl'] as String?,
    );
  }

  /// Sets an open connection between the two students to 'ended'.
  Future<void> _endConnectionWith(String me, String other) async {
    final ref = _db
        .collection(connectionsCollection)
        .doc(connectionId(me, other));
    final snapshot = await ref.get();
    final status = snapshot.data()?['status'];
    if (snapshot.exists && openStatuses.contains(status)) {
      await ref.update({'status': 'ended'});
    }
  }
}
