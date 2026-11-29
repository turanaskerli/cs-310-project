import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/providers/auth_provider.dart';
import 'package:roommate_finder/services/auth_service.dart';
import 'package:roommate_finder/services/mock/mock_auth_service.dart';
import 'package:roommate_finder/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AuthProvider', () {
    test('starts with the restored account', () {
      const user = AuthUser(
        uid: 'u1',
        email: 'murad@sabanciuniv.edu',
        emailVerified: true,
      );
      final provider = AuthProvider(
        MockAuthService(delay: Duration.zero, signedInAs: user),
      );
      expect(provider.isSignedIn, isTrue);
      expect(provider.isVerified, isTrue);
      provider.dispose();
    });

    test('notifies listeners on log in and log out', () async {
      final provider = AuthProvider(MockAuthService(delay: Duration.zero));
      var notifications = 0;
      provider.addListener(() => notifications++);
      expect(provider.user, isNull);

      await provider.logIn(
        email: 'murad@sabanciuniv.edu',
        password: 'password123',
      );
      await pumpEventQueue();
      expect(provider.user?.email, 'murad@sabanciuniv.edu');

      await provider.logOut();
      await pumpEventQueue();
      expect(provider.user, isNull);
      expect(notifications, 2);
      provider.dispose();
    });
  });

  group('SettingsService', () {
    test('onboarding is not seen on a fresh install', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = await SettingsService.load();
      expect(settings.onboardingSeen, isFalse);
    });

    test('remembers onboarding after the app is reopened', () async {
      SharedPreferences.setMockInitialValues({});
      await (await SettingsService.load()).markOnboardingSeen();

      // A new SettingsService reads the same saved value, like a restart.
      final reopened = await SettingsService.load();
      expect(reopened.onboardingSeen, isTrue);
    });
  });
}
