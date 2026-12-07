import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../models/recommendation.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_spacing.dart';
import '../../utils/app_text_styles.dart';

/// One suggested roommate: photo, name, program, score and the main reasons,
/// with Hide, View profile and Request actions.
class MatchCard extends StatelessWidget {
  final Recommendation match;
  final VoidCallback onOpen;
  final VoidCallback onHide;
  final VoidCallback onRequest;

  /// What the student already has with this match, so the button says so
  /// instead of offering another request.
  final MatchRequestState requestState;

  const MatchCard({
    super.key,
    required this.match,
    required this.onOpen,
    required this.onHide,
    required this.onRequest,
    this.requestState = MatchRequestState.none,
  });

  @override
  Widget build(BuildContext context) {
    final s = match.otherSummary;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  MatchAvatar(photoUrl: s.photoUrl, name: s.name),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.name,
                          style: AppTextStyles.heading,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          s.program,
                          style: AppTextStyles.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (s.year > 0)
                          Text('Year ${s.year}', style: AppTextStyles.caption),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  ScoreBadge(score: match.score),
                  IconButton(
                    tooltip: 'Hide',
                    onPressed: onHide,
                    icon: const Icon(
                      Icons.close,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              for (final reason in match.reasons.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: MatchReason(text: reason),
                ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onOpen,
                      child: const Text('View profile'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: requestState == MatchRequestState.none
                        ? FilledButton(
                            onPressed: onRequest,
                            child: const Text('Request'),
                          )
                        : FilledButton.tonal(
                            // Tapping still says what is there and where.
                            onPressed: requestState == MatchRequestState.sent
                                ? null
                                : onRequest,
                            child: Text(requestState.label),
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The request or chat a student already has with a match.
enum MatchRequestState {
  none('Request'),

  /// I sent a request that is still pending.
  sent('Request sent'),

  /// They sent me a request I have not answered.
  received('Answer request'),

  /// We are already chatting.
  chatting('In Chats');

  final String label;
  const MatchRequestState(this.label);
}

/// Round profile photo, with initials as a fallback while it loads or if it
/// fails. [photoUrl] is a normal link or a `data:` URL holding the photo
/// itself (how profiles store photos without Firebase Storage).
class MatchAvatar extends StatelessWidget {
  final String? photoUrl;
  final String name;
  final double size;

  const MatchAvatar({
    super.key,
    required this.photoUrl,
    required this.name,
    this.size = 56,
  });

  @override
  Widget build(BuildContext context) {
    final initials = Container(
      color: AppColors.primaryLight,
      alignment: Alignment.center,
      child: Text(
        name
            .split(' ')
            .where((p) => p.isNotEmpty)
            .take(2)
            .map((p) => p[0])
            .join(),
        style: AppTextStyles.heading.copyWith(color: AppColors.primary),
      ),
    );
    final url = photoUrl;
    final bytes = url == null ? null : _dataUrlBytes(url);
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: url == null
            ? initials
            : bytes != null
            // A photo stored in the profile itself (no Firebase Storage).
            ? Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => initials,
              )
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => initials,
                frameBuilder: (_, child, frame, loadedSync) =>
                    frame == null && !loadedSync ? initials : child,
              ),
      ),
    );
  }

  /// Decoded `data:` photos, so rebuilding a list does not decode them again.
  static final Map<String, Uint8List> _decoded = {};

  /// The bytes of a `data:` URL, or null for a normal link (or a broken one).
  static Uint8List? _dataUrlBytes(String url) {
    if (!url.startsWith('data:')) return null;
    final cached = _decoded[url];
    if (cached != null) return cached;
    try {
      final bytes = UriData.parse(url).contentAsBytes();
      if (_decoded.length > 50) _decoded.clear();
      return _decoded[url] = bytes;
    } on FormatException {
      return null;
    }
  }
}

/// The compatibility score, in the accent color the theme reserves for it.
class ScoreBadge extends StatelessWidget {
  final int score;

  const ScoreBadge({super.key, required this.score});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Text(
        '$score%',
        style: AppTextStyles.heading.copyWith(color: AppColors.accent),
      ),
    );
  }
}

/// One reason line: a teal check for a similarity, an amber info icon for a
/// heads-up about a difference.
class MatchReason extends StatelessWidget {
  final String text;

  const MatchReason({super.key, required this.text});

  /// Heads-up reasons point out a difference instead of a similarity.
  bool get _isHeadsUp => text.startsWith('You differ');

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            _isHeadsUp ? Icons.info_outline : Icons.check_circle_outline,
            size: 16,
            color: _isHeadsUp ? AppColors.warning : AppColors.accent,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(text, style: AppTextStyles.bodySmall)),
      ],
    );
  }
}
