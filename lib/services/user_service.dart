import '../models/app_user.dart';

/// The signed-in student's own profile.
///
/// Screens depend on this interface only. `FirebaseUserService` is the real
/// one; `MockUserService` keeps widget tests working without Firebase.
abstract class UserService {
  /// The current profile, or null before the student creates one. Emits
  /// again whenever the profile is saved.
  Stream<AppUser?> watchCurrentUser();

  /// The current profile once, e.g. to fill the Edit profile form.
  Future<AppUser?> getCurrentUser();

  /// Creates or updates the current profile.
  Future<void> saveProfile(AppUser user);
}
