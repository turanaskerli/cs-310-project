import 'dart:async';

import 'package:firebase_core/firebase_core.dart';

/// Time limits for work that needs the server, so a screen never loads
/// forever without a connection. Owner: Arda; used by every Firebase
/// service.
///
/// - [runOnline] is for actions that only work online, such as a Firestore
///   transaction. Without a connection it fails with [OfflineException].
/// - [saveOrQueue] is for plain Firestore writes (`set`, `update`, `delete`
///   or a batch). Firestore keeps those on the phone and sends them later,
///   so being offline is not a failure.

/// How long to wait for the server before treating the phone as offline.
const onlineTimeLimit = Duration(seconds: 10);

/// An action that needs a connection did not reach the server in time.
///
/// After a time-out the action can still finish later, so check the current
/// state before doing it again; the live lists show the real result.
class OfflineException implements Exception {
  const OfflineException();

  /// Ready to show to the student.
  String get message =>
      'You seem to be offline. Check your connection and try again.';

  @override
  String toString() => 'OfflineException: $message';
}

/// Runs [action], or throws an [OfflineException] when the server cannot be
/// reached within [limit]. Every other error is passed on unchanged.
Future<T> runOnline<T>(
  Future<T> Function() action, {
  Duration limit = onlineTimeLimit,
}) async {
  try {
    return await action().timeout(limit);
  } on TimeoutException {
    throw const OfflineException();
  } on FirebaseException catch (e) {
    if (_isConnectionError(e)) throw const OfflineException();
    rethrow;
  }
}

/// Waits at most [limit] for the server to confirm [write].
///
/// Returns true once it is saved on the server, or false when it is only
/// saved on the phone for now; Firestore sends it when the connection is
/// back. An error within [limit], such as a refused write, is passed on.
Future<bool> saveOrQueue(
  Future<void> write, {
  Duration limit = onlineTimeLimit,
}) async {
  try {
    await write.timeout(limit);
    return true;
  } on TimeoutException {
    return false;
  }
}

/// The message for a failed action: [failed] (a full sentence, e.g. "Could
/// not accept the request.") and what the student can do about [error].
String failureMessage(String failed, Object error) => error is OfflineException
    ? '$failed ${error.message}'
    : '$failed Try again.';

bool _isConnectionError(FirebaseException e) =>
    e.code == 'unavailable' || e.code == 'deadline-exceeded';
