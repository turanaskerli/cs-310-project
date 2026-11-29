import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'package:roommate_finder/app.dart';
import 'package:roommate_finder/providers/app_providers.dart';
import 'package:roommate_finder/providers/auth_provider.dart';
import 'package:roommate_finder/services/app_services.dart';
import 'package:roommate_finder/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The whole app wrapped in the same providers as `main.dart`, built from
/// whatever mock services the test put in [AppServices].
///
/// [savedSettings] are the Shared Preferences values on the fake phone,
/// e.g. `{SettingsService.onboardingSeenKey: true}`.
Future<Widget> buildTestApp({
  Map<String, Object> savedSettings = const {},
  Widget child = const RoommateFinderApp(),
}) async {
  SharedPreferences.setMockInitialValues(savedSettings);
  final settings = await SettingsService.load();
  return AppProviders(settings: settings, child: child);
}

/// Wraps a single screen (inside the test's own MaterialApp) with an
/// [AuthProvider] around [AppServices.auth].
Widget withAuthProvider(Widget child) => ChangeNotifierProvider(
  create: (_) => AuthProvider(AppServices.auth),
  child: child,
);
