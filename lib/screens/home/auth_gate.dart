import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/settings_service.dart';
import '../auth/login_screen.dart';
import '../auth/verify_email_screen.dart';
import '../auth/welcome_screen.dart';
import 'main_shell.dart';

/// The sign-in check when the app opens. Owner: Murad (Package B).
///
/// Firebase keeps the student signed in between launches, so instead of
/// always starting on Welcome the app picks the first screen:
///
/// - signed in and verified -> the main tabs;
/// - signed in, email not verified yet -> Verify email;
/// - signed out, Welcome already seen on this phone -> Log in;
/// - signed out, first launch -> Welcome.
///
/// The choice is made once, when the app opens. After that, screens navigate
/// themselves: logging in clears the history and opens the main tabs, and
/// logging out clears it and opens Welcome, so Back never returns to a
/// signed-in screen.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.read<AuthProvider>().user;
    if (user == null) {
      final onboardingSeen = context.read<SettingsService>().onboardingSeen;
      return onboardingSeen ? const LoginScreen() : const WelcomeScreen();
    }
    if (!user.emailVerified) return const VerifyEmailScreen();
    return const MainShell();
  }
}
