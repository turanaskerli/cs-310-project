import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/services/online_action.dart';

void main() {
  const limit = Duration(milliseconds: 20);
  final throwsOffline = throwsA(isA<OfflineException>());

  Future<T> failWith<T>(String code) async =>
      throw FirebaseException(plugin: 'cloud_firestore', code: code);

  group('runOnline', () {
    test('returns the result of an action that finishes in time', () async {
      expect(await runOnline(() async => 42, limit: limit), 42);
    });

    test('an action that never finishes stops as offline', () async {
      await expectLater(
        runOnline(() => Completer<void>().future, limit: limit),
        throwsOffline,
      );
    });

    test('an unreachable server counts as offline', () async {
      await expectLater(
        runOnline(() => failWith('unavailable')),
        throwsOffline,
      );
    });

    test('other errors are passed on unchanged', () async {
      await expectLater(
        runOnline(() => failWith('permission-denied')),
        throwsA(
          isA<FirebaseException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
      await expectLater(
        runOnline(() async => throw StateError('not pending')),
        throwsStateError,
      );
    });
  });

  group('saveOrQueue', () {
    test('is true once the server has the write', () async {
      expect(await saveOrQueue(Future.value(), limit: limit), isTrue);
    });

    test('is false while the write waits for a connection', () async {
      final write = Completer<void>();
      expect(await saveOrQueue(write.future, limit: limit), isFalse);
    });

    test('a refused write is an error', () async {
      await expectLater(
        saveOrQueue(failWith('permission-denied'), limit: limit),
        throwsA(isA<FirebaseException>()),
      );
    });
  });

  test('failureMessage says when the phone is offline', () {
    expect(
      failureMessage('Could not confirm.', const OfflineException()),
      'Could not confirm. You seem to be offline. '
      'Check your connection and try again.',
    );
    expect(
      failureMessage('Could not confirm.', StateError('x')),
      'Could not confirm. Try again.',
    );
  });
}
