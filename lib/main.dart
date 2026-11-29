import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'firebase_options.dart';
import 'providers/app_providers.dart';
import 'services/app_services.dart';
import 'services/settings_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  AppServices.useFirebase();

  // Saved settings are loaded before the first frame, so the sign-in check
  // can use them immediately.
  final settings = await SettingsService.load();

  // AppProviders is the app's MultiProvider (lib/providers/app_providers.dart).
  runApp(AppProviders(settings: settings, child: const RoommateFinderApp()));
}
