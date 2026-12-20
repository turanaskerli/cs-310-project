import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/settings_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_routes.dart';
import '../../utils/app_spacing.dart';
import '../../utils/app_text_styles.dart';
import '../../widgets/app_button.dart';
import '../../widgets/welcome/project_about_section.dart';

/// Welcome (screen 1). Owner: Murad.
///
/// The first screen a new user sees: a local illustration, the app name,
/// a short tagline, and buttons to Sign up or Log in. Below the buttons,
/// "About this project" introduces the project and the team; the link under
/// the buttons scrolls down to it.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  /// Local image bundled with the app (declared under assets in pubspec).
  static const String illustrationAsset = 'assets/images/welcome.png';

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _aboutKey = GlobalKey();

  /// Remembers on this phone that Welcome was shown (Shared Preferences),
  /// so the next launch opens straight on Log in, then opens [route].
  void _continueTo(String route) {
    context.read<SettingsService>().markOnboardingSeen();
    Navigator.pushNamed(context, route);
  }

  void _showAbout() {
    final about = _aboutKey.currentContext;
    if (about == null) return;
    Scrollable.ensureVisible(
      about,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        // The first part fills the screen exactly (buttons at the bottom on
        // tall phones, scrolling on small ones); the About section follows
        // below it.
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.screenPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight:
                        constraints.maxHeight - 2 * AppSpacing.screenPadding,
                  ),
                  child: IntrinsicHeight(child: _buildIntro()),
                ),
                const SizedBox(height: AppSpacing.xxl),
                KeyedSubtree(
                  key: _aboutKey,
                  child: const ProjectAboutSection(),
                ),
                const SizedBox(height: AppSpacing.xl),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIntro() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.xl),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Image.asset(
              WelcomeScreen.illustrationAsset,
              fit: BoxFit.contain,
              semanticLabel: 'Two roommates standing in front of a house',
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xxl),
        const Text(
          'Roommate Finder',
          style: AppTextStyles.display,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Find a roommate you’ll actually get along with, '
          'before dorm applications open.',
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
          textAlign: TextAlign.center,
        ),
        const Spacer(),
        const SizedBox(height: AppSpacing.xl),
        PrimaryButton(
          label: 'Sign up',
          onPressed: () => _continueTo(AppRoutes.signUp),
        ),
        const SizedBox(height: AppSpacing.md),
        SecondaryButton(
          label: 'Log in',
          onPressed: () => _continueTo(AppRoutes.login),
        ),
        const SizedBox(height: AppSpacing.md),
        const Text(
          'Only @sabanciuniv.edu emails can join.',
          style: AppTextStyles.caption,
          textAlign: TextAlign.center,
        ),
        Center(
          child: TextButton.icon(
            onPressed: _showAbout,
            icon: const Icon(Icons.keyboard_arrow_down),
            label: const Text('About the project and team'),
          ),
        ),
      ],
    );
  }
}
