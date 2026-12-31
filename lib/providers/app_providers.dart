import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../services/app_services.dart';
import '../services/settings_service.dart';
import 'auth_provider.dart';
import 'connections_provider.dart';
import 'matches_provider.dart';
import 'network_provider.dart';
import 'questionnaire_provider.dart';
import 'user_provider.dart';

/// The app's [MultiProvider]: every app-wide provider is created here, once,
/// above [MaterialApp], so every screen can read them. Owner: Murad.
///
/// `main.dart` wraps the app in this, and widget tests do the same with mock
/// services, so tests and the real app share one provider list.
///
/// To add your provider (Packages A, C and D), append one line to the list,
/// for example:
/// ```dart
/// ChangeNotifierProvider(create: (_) => MatchesProvider(AppServices.matches)),
/// ```
class AppProviders extends StatelessWidget {
  final SettingsService settings;
  final Widget child;

  const AppProviders({super.key, required this.settings, required this.child});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<SettingsService>.value(value: settings),
        ChangeNotifierProvider<AuthProvider>(
          create: (_) => AuthProvider(AppServices.auth),
        ),
        // The offline banner (Package D). Follows the signed-in student.
        ChangeNotifierProvider<NetworkProvider>(
          create: (context) =>
              NetworkProvider(auth: context.read<AuthProvider>()),
        ),
        // The student's own profile (Package A). Follows the signed-in
        // student, so it comes after AuthProvider.
        ChangeNotifierProvider<UserProvider>(
          create: (context) => UserProvider(auth: context.read<AuthProvider>()),
        ),
        // Requests, chats and the tab badges (Package D). Follows the
        // signed-in student, so it comes after AuthProvider.
        ChangeNotifierProvider<ConnectionsProvider>(
          create: (context) =>
              ConnectionsProvider(auth: context.read<AuthProvider>()),
        ),
        // Questionnaire answers and the Matches tab (Package C). Both follow
        // the signed-in student, so they come after AuthProvider.
        ChangeNotifierProvider<QuestionnaireProvider>(
          create: (context) =>
              QuestionnaireProvider(auth: context.read<AuthProvider>()),
        ),
        ChangeNotifierProvider<MatchesProvider>(
          create: (context) =>
              MatchesProvider(auth: context.read<AuthProvider>()),
        ),
      ],
      child: child,
    );
  }
}
