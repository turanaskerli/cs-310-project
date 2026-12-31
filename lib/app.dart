import 'package:flutter/material.dart';

import 'screens/home/not_found_screen.dart';
import 'utils/app_routes.dart';
import 'utils/app_theme.dart';
import 'widgets/offline_banner.dart';

/// The root widget: applies the shared theme and the named routes.
class RoommateFinderApp extends StatelessWidget {
  const RoommateFinderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SuMate',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      // Every screen shows the offline bar while there is no connection.
      builder: (context, child) => OfflineBanner(child: child!),
      // The sign-in check decides the first screen, so a signed-in student
      // stays signed in after closing and reopening the app.
      initialRoute: AppRoutes.start,
      routes: AppRoutes.routes,
      // A mistyped route name shows a friendly page instead of crashing.
      onUnknownRoute: (settings) => MaterialPageRoute(
        settings: settings,
        builder: (_) => const NotFoundScreen(),
      ),
    );
  }
}
