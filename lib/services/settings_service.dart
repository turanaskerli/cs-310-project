import 'package:shared_preferences/shared_preferences.dart';

/// Small settings saved on the phone with Shared Preferences, so they
/// survive closing and reopening the app. Owner: Murad (Package B).
///
/// Only device-level choices belong here. Anything tied to the student's
/// account (profile, answers, matches) lives in Firestore instead.
class SettingsService {
  static const onboardingSeenKey = 'onboarding_seen';

  final SharedPreferences _prefs;

  SettingsService(this._prefs);

  /// Loads the saved settings. `main` awaits this before the first frame.
  static Future<SettingsService> load() async =>
      SettingsService(await SharedPreferences.getInstance());

  /// Whether the Welcome screen has been shown on this phone. Once it has,
  /// a signed-out student opens the app straight on Log in.
  bool get onboardingSeen => _prefs.getBool(onboardingSeenKey) ?? false;

  Future<void> markOnboardingSeen() => _prefs.setBool(onboardingSeenKey, true);
}
