import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/network_provider.dart';
import '../utils/app_colors.dart';
import '../utils/app_spacing.dart';
import '../utils/app_text_styles.dart';

/// Shows a bar above [child] while the app is offline, so the student knows
/// that the saved data on screen may be out of date. Owner: Arda.
///
/// `RoommateFinderApp` puts it around every screen.
class OfflineBanner extends StatelessWidget {
  final Widget child;

  const OfflineBanner({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final offline = context.watch<NetworkProvider?>()?.isOffline ?? false;
    return Column(
      children: [
        if (offline) const _Bar(),
        Expanded(
          // The bar already keeps clear of the status bar.
          child: MediaQuery.removePadding(
            context: context,
            removeTop: offline,
            child: child,
          ),
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar();

  @override
  Widget build(BuildContext context) {
    // liveRegion makes screen readers announce the bar when it appears.
    return Semantics(
      liveRegion: true,
      child: Material(
        color: Color.alphaBlend(
          AppColors.warning.withValues(alpha: 0.2),
          AppColors.surface,
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.cloud_off_outlined,
                  color: AppColors.textPrimary,
                  size: 20,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    "You're offline. Saved data may be out of date.",
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
