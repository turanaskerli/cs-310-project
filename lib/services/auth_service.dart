import '../utils/validators.dart';

/// The signed-in account, as the screens need it. Separate from [AppUser],
/// which is the student's profile.
class AuthUser {
  final String uid;
  final String email;

  /// True once the student opened the link in the verification email.
  final bool emailVerified;

  const AuthUser({
    required this.uid,
    required this.email,
    required this.emailVerified,
  });
}

/// Thrown by every [AuthService] method. [message] is ready to show to the
/// student; [code] is Firebase's error code, for tests and logs.
class AuthException implements Exception {
  final String code;
  final String message;

  const AuthException(this.code, this.message);

  /// Builds the exception for a Firebase error code.
  factory AuthException.fromCode(String code) =>
      AuthException(code, friendlyAuthMessage(code));

  @override
  String toString() => 'AuthException($code): $message';
}

/// Sign up, verification, log in, log out and password reset.
///
/// Screens depend on this interface only. [FirebaseAuthService] is the real
/// one; [MockAuthService] keeps widget tests working without Firebase.
abstract class AuthService {
  /// The signed-in account, or null. Emits on sign-in, sign-out and when the
  /// account changes. After the email is verified it emits only once the
  /// new sign-in token is in use, so data loaded in response is not refused
  /// by the security rules.
  Stream<AuthUser?> authStateChanges();

  AuthUser? get currentUser;

  /// Creates an account for a `@sabanciuniv.edu` address and sends the
  /// verification email.
  Future<AuthUser> signUp({required String email, required String password});

  /// Sends the verification email again.
  Future<void> resendVerificationEmail();

  /// Reloads the account from the server and returns whether the email is
  /// verified now (after the student tapped the link).
  Future<bool> reloadAndCheckVerified();

  Future<AuthUser> logIn({required String email, required String password});

  Future<void> logOut();

  Future<void> sendPasswordReset(String email);

  /// Deletes the student's data and then the account itself. Firebase only
  /// allows this shortly after logging in; otherwise it throws
  /// `requires-recent-login` before anything is deleted.
  Future<void> deleteAccount();
}

/// Checks sign-up input before it reaches Firebase, so only university
/// addresses and long enough passwords are ever sent.
void checkSignUpInput(String email, String password) {
  final emailError = Validators.email(email);
  if (emailError != null) {
    throw AuthException('invalid-domain', emailError);
  }
  final passwordError = Validators.password(password);
  if (passwordError != null) {
    throw AuthException('weak-password', passwordError);
  }
}

/// A clear message for each Firebase Auth error code.
String friendlyAuthMessage(String code) {
  switch (code) {
    case 'invalid-email':
      return 'That email address doesn’t look right.';
    case 'invalid-domain':
      return 'Use your university email (${Validators.universityDomain}).';
    // Newer Firebase versions return invalid-credential for both a wrong
    // password and an unknown email, so neither is revealed to an attacker.
    case 'invalid-credential':
    case 'INVALID_LOGIN_CREDENTIALS':
    case 'wrong-password':
    case 'user-not-found':
      return 'Wrong email or password.';
    case 'user-disabled':
      return 'This account has been disabled. Contact the team for help.';
    case 'email-already-in-use':
      return 'An account with this email already exists. Try logging in.';
    case 'weak-password':
      return 'Choose a stronger password with at least '
          '${Validators.minPasswordLength} characters.';
    case 'missing-email':
      return 'Enter your email address.';
    case 'missing-password':
      return 'Enter your password.';
    case 'too-many-requests':
      return 'Too many attempts. Please wait a few minutes and try again.';
    case 'network-request-failed':
      return 'No internet connection. Check your connection and try again.';
    case 'operation-not-allowed':
      return 'Email sign-in is not turned on for this app yet.';
    case 'requires-recent-login':
      return 'For your security, please log in again and retry.';
    case 'user-token-expired':
    case 'invalid-user-token':
      return 'Your session has expired. Please log in again.';
    case 'no-current-user':
      return 'You are not logged in. Please log in again.';
    case 'unavailable':
      return 'Can’t reach the server. Check your connection and try again.';
    case 'permission-denied':
      return 'You don’t have permission to do that.';
    case 'expired-action-code':
      return 'This link has expired. Ask for a new one.';
    case 'invalid-action-code':
      return 'This link is not valid any more. Ask for a new one.';
    default:
      return 'Something went wrong. Please try again.';
  }
}
