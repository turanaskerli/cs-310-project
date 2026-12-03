import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/models/blocked_student.dart';
import 'package:roommate_finder/models/report.dart';
import 'package:roommate_finder/services/firebase/firebase_report_service.dart';

void main() {
  const me = 'aaa';
  const other = 'zzz';

  late FakeFirebaseFirestore db;
  late FirebaseReportService service;

  setUp(() {
    db = FakeFirebaseFirestore();
    service = FirebaseReportService(
      firestore: db,
      auth: MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: me, email: 'me@sabanciuniv.edu'),
      ),
    );
  });

  Future<Map<String, dynamic>?> blocksOf(String uid) async =>
      (await db.collection('blocks').doc(uid).get()).data();

  group('submitReport', () {
    test('writes the agreed fields with status open', () async {
      final report = await service.submitReport(
        reportedUid: other,
        reason: ReportReason.harassment,
        details: '  rude messages  ',
      );

      final doc = await db.collection('reports').doc(report.id).get();
      expect(doc.data(), containsPair('reporterId', me));
      expect(doc.data(), containsPair('reportedId', other));
      expect(doc.data(), containsPair('reason', 'harassment'));
      expect(doc.data(), containsPair('details', 'rude messages'));
      expect(doc.data(), containsPair('blocked', false));
      expect(doc.data(), containsPair('status', 'open'));
      expect(doc.data()!.keys, contains('createdAt'));
      expect(await blocksOf(me), isNull);
    });

    test('with block: true also blocks the student', () async {
      await service.submitReport(
        reportedUid: other,
        reason: ReportReason.spam,
        block: true,
      );
      expect((await blocksOf(me))!['uids'], [other]);
    });

    test('needs details for "Something else"', () {
      expect(
        () => service.submitReport(
          reportedUid: other,
          reason: ReportReason.other,
        ),
        throwsArgumentError,
      );
    });

    test('cannot report yourself', () {
      expect(
        () => service.submitReport(reportedUid: me, reason: ReportReason.spam),
        throwsArgumentError,
      );
    });
  });

  group('block and unblock', () {
    test('block adds the uid once, unblock removes it', () async {
      await service.block(other);
      await service.block(other);
      expect((await blocksOf(me))!['uids'], [other]);

      await service.unblock(other);
      expect((await blocksOf(me))!['uids'], isEmpty);
    });

    test('watchBlocked emits the current set', () async {
      final stream = service.watchBlocked();
      expect(await stream.first, isEmpty);

      await service.block(other);
      expect(await service.watchBlocked().first, {other});
    });

    test('blocking ends an open connection', () async {
      final id = FirebaseReportService.connectionId(other, me);
      expect(id, 'aaa_zzz');
      await db.collection('connections').doc(id).set({
        'users': [me, other],
        'status': 'accepted',
      });

      await service.block(other);

      final connection = await db.collection('connections').doc(id).get();
      expect(connection.data()!['status'], 'ended');
    });

    test('blocking leaves a declined connection alone', () async {
      final id = FirebaseReportService.connectionId(me, other);
      await db.collection('connections').doc(id).set({
        'users': [me, other],
        'status': 'declined',
      });

      await service.block(other);

      final connection = await db.collection('connections').doc(id).get();
      expect(connection.data()!['status'], 'declined');
    });

    test('watchBlockedStudents adds names and photos, sorted', () async {
      await db.collection('users').doc('zzz').set({
        'fullName': 'Zeynep T.',
        'photoUrl': 'https://example.com/z.jpg',
      });
      await db.collection('users').doc('bbb').set({'fullName': 'Ayşe K.'});
      await service.block('zzz');
      await service.block('bbb');
      await service.block('gone'); // deleted account: no profile

      final students = await service.watchBlockedStudents().first;

      expect(students.map((s) => s.name), [
        'Ayşe K.',
        BlockedStudent.unknownName,
        'Zeynep T.',
      ]);
      expect(students.last.photoUrl, 'https://example.com/z.jpg');
    });

    test('cannot block yourself', () {
      expect(() => service.block(me), throwsArgumentError);
    });
  });

  test('needs a signed-in user', () {
    final signedOut = FirebaseReportService(
      firestore: db,
      auth: MockFirebaseAuth(),
    );
    expect(() => signedOut.block(other), throwsStateError);
  });
}
