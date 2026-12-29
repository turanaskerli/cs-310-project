/// Whether the app can reach the server, for the offline banner.
/// Owner: Arda.
///
/// `FirebaseNetworkService` is the real one; `MockNetworkService` keeps
/// widget tests working without Firebase.
abstract class NetworkService {
  /// True while the data on screen comes from the server, false while it can
  /// only come from the phone's cache. Emits again on every change. Needs a
  /// signed-in student with a verified email.
  Stream<bool> watchOnline();
}
