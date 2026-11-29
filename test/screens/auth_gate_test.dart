import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/screens/auth/login_screen.dart';
import 'package:roommate_finder/screens/auth/verify_email_screen.dart';
import 'package:roommate_finder/screens/auth/welcome_screen.dart';
import 'package:roommate_finder/screens/home/main_shell.dart';
import 'package:roommate_finder/services/app_services.dart';
import 'package:roommate_finder/services/auth_service.dart';
import 'package:roommate_finder/services/mock/mock_auth_service.dart';
import 'package:roommate_finder/services/mock/mock_connection_service.dart';
import 'package:roommate_finder/services/mock/mock_match_service.dart';
import 'package:roommate_finder/services/mock/mock_user_service.dart';
import 'package:roommate_finder/services/settings_service.dart';
import 'package:roommate_finder/utils/app_routes.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_app.dart';

void main() {
  const verified = AuthUser(
    uid: 'u1',
    email: 'murad@sabanciuniv.edu',
    emailVerified: true,
  );

  setUp(() {
    AppServices.auth = MockAuthService(delay: Duration.zero);
    AppServices.matches = MockMatchService(delay: Duration.zero);
    AppServices.connections = MockConnectionService(delay: Duration.zero);
    AppServices.users = MockUserService(delay: Duration.zero);
  });

  group('the sign-in check when the app opens', () {
    testWidgets('first launch, signed out: Welcome', (tester) async {
      await tester.pumpWidget(await buildTestApp());
      await tester.pumpAndSettle();
      expect(find.byType(WelcomeScreen), findsOneWidget);
    });

    testWidgets('Welcome already seen, signed out: Log in', (tester) async {
      await tester.pumpWidget(
        await buildTestApp(
          savedSettings: {SettingsService.onboardingSeenKey: true},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
      // It is the first screen, so there is no Back arrow.
      expect(find.byType(BackButton), findsNothing);
    });

    testWidgets('signed in and verified: straight to the main tabs', (
      tester,
    ) async {
      AppServices.auth = MockAuthService(
        delay: Duration.zero,
        signedInAs: verified,
      );
      await tester.pumpWidget(await buildTestApp());
      await tester.pumpAndSettle();
      expect(find.byType(MainShell), findsOneWidget);
    });

    testWidgets('signed in but not verified: Verify email', (tester) async {
      AppServices.auth = MockAuthService(
        delay: Duration.zero,
        signedInAs: const AuthUser(
          uid: 'u1',
          email: 'murad@sabanciuniv.edu',
          emailVerified: false,
        ),
      );
      await tester.pumpWidget(await buildTestApp());
      await tester.pumpAndSettle();
      expect(find.byType(VerifyEmailScreen), findsOneWidget);
    });
  });

  testWidgets('tapping Log in on Welcome is remembered on the phone', (
    tester,
  ) async {
    await tester.pumpWidget(await buildTestApp());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Log in'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(SettingsService.onboardingSeenKey), isTrue);
  });

  testWidgets('after logging out, Back cannot reach the main tabs', (
    tester,
  ) async {
    AppServices.auth = MockAuthService(
      delay: Duration.zero,
      signedInAs: verified,
    );
    await tester.pumpWidget(await buildTestApp());
    await tester.pumpAndSettle();
    expect(find.byType(MainShell), findsOneWidget);

    // Settings (pushed on top of the tabs) -> Log out -> confirm.
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushNamed(AppRoutes.settings);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Log out'));
    await tester.pumpAndSettle();

    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(AppServices.auth.currentUser, isNull);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(navigator.canPop(), isFalse);
  });
}
