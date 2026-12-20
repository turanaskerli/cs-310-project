import 'package:flutter/material.dart';

import '../../utils/app_colors.dart';
import '../../utils/app_spacing.dart';
import '../../utils/app_text_styles.dart';
import '../app_card.dart';

/// "About this project" on the Welcome screen, below the Sign up and Log in
/// buttons. Owner: Murad.
///
/// Introduces the project, the team and what each member built, how the app
/// works, how it is built, and its most challenging feature.
class ProjectAboutSection extends StatelessWidget {
  const ProjectAboutSection({super.key});

  static const List<_Member> _team = [
    _Member(
      name: 'Turan Asgarli',
      role: 'Questionnaire and matching · Step 3 coordinator',
      work:
          'Project setup and question bank; Questionnaire, Dealbreakers, '
          'Matches and Match detail; the matching engine; demo student data.',
    ),
    _Member(
      name: 'Murad Mammadov',
      role: 'Frontend lead · Auth, security and settings',
      work:
          'Theme, widget kit and navigation; Welcome, Log in and Forgot '
          'password; Firebase sign-in; Provider and the sign-in check; '
          'security rules and their tests; reports, blocks and account '
          'deletion.',
    ),
    _Member(
      name: 'Bassam Khoja',
      role: 'Sign-up and profiles',
      work:
          'Sign up, Verify email, Consent, Basic profile and the Profile tab; '
          'validators; profiles and photos saved in Firestore.',
    ),
    _Member(
      name: 'Mustafa Arda Terzi',
      role: 'Requests, chat and settings',
      work:
          'Requests, Chats, Chat, Roommate confirmed and Settings; requests '
          'and messages in Firestore; live tab badges.',
    ),
  ];

  static const List<String> _steps = [
    'Sign up with your @sabanciuniv.edu email and verify it.',
    'Create a profile and answer a questionnaire about real habits: sleep, '
        'cleanliness, noise, guests and dealbreakers.',
    'See ranked matches with a score and the reasons behind it.',
    'Send a request; when it is accepted, a chat opens.',
    'Both confirm as roommates, and each sees the other’s student ID for '
        'the dorm application.',
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('About this project', style: AppTextStyles.title),
        const SizedBox(height: AppSpacing.xs),
        const Text(
          'CS 310 Mobile Application Development · Sabancı University · '
          'Group 42',
          style: AppTextStyles.bodySmall,
        ),
        const SizedBox(height: AppSpacing.lg),
        const _InfoCard(
          icon: Icons.lightbulb_outline,
          title: 'Why we built it',
          body:
              'Students who apply for the dorms without a roommate are paired '
              'at random, and differences in sleep, cleanliness, noise and '
              'guests are a common source of stress in the first year. This '
              'app helps Sabancı students, especially first-year and exchange '
              'students who don’t know anyone yet, find a compatible roommate '
              'and apply for the dorm together.',
        ),
        const SizedBox(height: AppSpacing.md),
        _SectionCard(
          icon: Icons.groups_outlined,
          title: 'The team',
          children: [for (final m in _team) _MemberTile(member: m)],
        ),
        const SizedBox(height: AppSpacing.md),
        _SectionCard(
          icon: Icons.route_outlined,
          title: 'How it works',
          children: [
            for (var i = 0; i < _steps.length; i++)
              _NumberedStep(number: i + 1, text: _steps[i]),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const _SectionCard(
          icon: Icons.build_outlined,
          title: 'How it is built',
          children: [
            _Point(
              title: 'State management',
              text:
                  'Provider: one MultiProvider holds the signed-in user, the '
                  'profile, the questionnaire, matches and connections, so a '
                  'change on one screen shows on every other screen at once.',
            ),
            _Point(
              title: 'Forms',
              text:
                  'Flutter forms with shared validators: errors appear under '
                  'each field, submitting shows a loading state, and every '
                  'Firebase error becomes a clear message.',
            ),
            _Point(
              title: 'Backend',
              text:
                  'Firebase Authentication and Cloud Firestore. Security rules '
                  'on the server let only verified university students in, '
                  'and keep private details such as the student ID visible '
                  'only to a confirmed roommate.',
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const _InfoCard(
          icon: Icons.emoji_events_outlined,
          title: 'Most challenging feature: matching on the phone',
          body:
              'Without a server for matching, the phone does it live. Answers '
              'become trait scores; students of the same sex are compared, '
              'pairs with a dealbreaker are dropped, and each criterion is '
              'scored on a 1–5 scale, also checking whether each student '
              'accepts the other’s habits. The weighted average is the match '
              'percentage, and the list updates by itself when someone new '
              'finishes the questionnaire.',
        ),
      ],
    );
  }
}

class _Member {
  final String name;
  final String role;
  final String work;

  const _Member({required this.name, required this.role, required this.work});

  String get initials => name
      .split(' ')
      .where((p) => p.isNotEmpty)
      .take(2)
      .map((p) => p[0])
      .join();
}

/// A card with an icon, a heading and a paragraph.
class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;

  const _InfoCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      icon: icon,
      title: title,
      children: [
        Text(
          body,
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// A card with an icon, a heading and any content below it.
class _SectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<Widget> children;

  const _SectionCard({
    required this.icon,
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: AppColors.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(title, style: AppTextStyles.heading)),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.md),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  final _Member member;

  const _MemberTile({required this.member});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 20,
          backgroundColor: AppColors.primaryLight,
          child: Text(
            member.initials,
            style: AppTextStyles.button.copyWith(color: AppColors.primary),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(member.name, style: AppTextStyles.heading),
              Text(
                member.role,
                style: AppTextStyles.caption.copyWith(color: AppColors.primary),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(member.work, style: AppTextStyles.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

class _NumberedStep extends StatelessWidget {
  final int number;
  final String text;

  const _NumberedStep({required this.number, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: AppColors.primary,
          child: Text(
            '$number',
            style: AppTextStyles.caption.copyWith(color: AppColors.surface),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(child: Text(text, style: AppTextStyles.body)),
      ],
    );
  }
}

class _Point extends StatelessWidget {
  final String title;
  final String text;

  const _Point({required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(text, style: AppTextStyles.bodySmall),
      ],
    );
  }
}
