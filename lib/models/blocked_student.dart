/// A student the signed-in user blocked, as the Blocked users list shows it.
///
/// `blocks/{uid}` stores only uids; the name and photo come from the
/// blocked student's public profile (`users/{uid}`).
class BlockedStudent {
  final String uid;
  final String name;
  final String? photoUrl;

  const BlockedStudent({required this.uid, required this.name, this.photoUrl});

  /// Shown when the blocked student's profile no longer exists, e.g. after
  /// they deleted their account.
  static const unknownName = 'Former student';

  @override
  bool operator ==(Object other) =>
      other is BlockedStudent &&
      other.uid == uid &&
      other.name == name &&
      other.photoUrl == photoUrl;

  @override
  int get hashCode => Object.hash(uid, name, photoUrl);
}
