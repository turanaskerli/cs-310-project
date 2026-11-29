import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_routes.dart';
import '../../utils/app_spacing.dart';
import '../../utils/app_text_styles.dart';
import '../../widgets/app_button.dart';

/// Verify email. Owner: Bassam.
///
/// Screen 3: tells the user to open the link we emailed them. "I've verified"
/// continues to Consent; "Resend email" shows that a new link was sent.
///
/// Sign up passes the email address as the route argument; when the app
/// opens here (signed in but not verified), the signed-in account's email is
/// shown instead. "I've verified" asks Firebase whether the link was really
/// opened before continuing.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  bool _checking = false;
  bool _resending = false;

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _resend(String? email) async {
    setState(() => _resending = true);
    try {
      await context.read<AuthProvider>().resendVerificationEmail();
      _showMessage(
        email == null
            ? 'We sent you a new link'
            : 'We sent a new link to $email',
      );
    } on AuthException catch (e) {
      _showMessage(e.message);
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  Future<void> _checkVerified() async {
    setState(() => _checking = true);
    try {
      final verified = await context
          .read<AuthProvider>()
          .reloadAndCheckVerified();
      if (!mounted) return;
      if (verified) {
        Navigator.pushNamed(context, AppRoutes.consent);
      } else {
        _showMessage(
          'Your email isn’t verified yet. Open the link we sent you, '
          'then try again.',
        );
      }
    } on AuthException catch (e) {
      _showMessage(e.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final email =
        ModalRoute.of(context)?.settings.arguments as String? ??
        context.read<AuthProvider>().user?.email;

    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenPadding,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: AppSpacing.xxl),
                    const _MailIcon(),
                    const SizedBox(height: AppSpacing.xl),
                    const Text(
                      'Check your inbox',
                      style: AppTextStyles.title,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(
                            text: 'We sent a verification link to ',
                          ),
                          TextSpan(
                            text: email ?? 'your university email',
                            style: AppTextStyles.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const TextSpan(
                            text:
                                '. Open it to confirm that you are a '
                                'Sabanci University student.',
                          ),
                        ],
                      ),
                      style: AppTextStyles.body.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    const Text(
                      'Can\'t find it? Check your spam folder.',
                      style: AppTextStyles.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.screenPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PrimaryButton(
                    label: "I've verified",
                    isLoading: _checking,
                    onPressed: _checkVerified,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SecondaryButton(
                    label: 'Resend email',
                    onPressed: _resending ? null : () => _resend(email),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MailIcon extends StatelessWidget {
  const _MailIcon();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 96,
        height: 96,
        decoration: const BoxDecoration(
          color: AppColors.primaryLight,
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.mark_email_unread_outlined,
          size: 48,
          color: AppColors.primary,
        ),
      ),
    );
  }
}
