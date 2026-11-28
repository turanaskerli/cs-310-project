import 'package:collection/collection.dart';

import '../../models/match_profile.dart';
import '../../models/recommendation.dart';

/// One questionnaire criterion the matching compares.
typedef MatchCriterion = ({
  String key,
  String label,
  double weight,
  String reason,
});

/// Scores how well two students would live together, from their
/// questionnaire answers. Pure Dart, so it runs on the phone (the free Spark
/// plan has no Cloud Functions) and is easy to unit test.
///
/// How a pair is scored:
///
/// 1. **Hard filters.** Only students of the same sex are compared, because
///    the dorms are separated by sex. A pair is also dropped when either
///    student has a dealbreaker that applies to the other (e.g. one refuses
///    smokers and the other smokes).
/// 2. **Each criterion gets a fit from 0 to 1.** Trait scores are on a 1–5
///    scale, so a gap of 1 step costs 25 points:
///    `similarity = 1 - |mine - theirs| / 4`.
///    For cleanliness, noise and guests the questionnaire also asks how much
///    the student accepts from a roommate. There the fit is half similarity
///    and half "do we each accept the other's habits": no penalty while the
///    roommate's habit is within what you accept, and 25 points per step
///    beyond it.
/// 3. **The overall score** is the weighted average of the criteria both
///    students answered, as a percentage. Sleep and cleanliness count the
///    most.
/// 4. **The margin.** A student sees everyone whose overall score is within
///    [margin] points of a perfect 100, so 75 and up by default. The scores
///    do not have to match exactly: two students who are about one step apart
///    on every criterion still see each other and can talk it through in
///    chat. The list is ranked best match first.
class MatchingEngine {
  /// How far below a perfect match a candidate may score and still be shown.
  final int margin;

  /// The most recommendations shown at once.
  final int limit;

  const MatchingEngine({this.margin = defaultMargin, this.limit = 25});

  static const defaultMargin = 25;

  /// The lowest overall score that is still shown.
  int get minScore => 100 - margin;

  /// The criteria, in the order of the questionnaire, with their weights.
  static const List<MatchCriterion> criteria = [
    (
      key: 'sleep',
      label: 'Sleep schedule',
      weight: 3,
      reason: 'You keep similar sleep hours',
    ),
    (
      key: 'cleanliness',
      label: 'Cleanliness',
      weight: 3,
      reason: 'You have similar cleaning standards',
    ),
    (
      key: 'noise',
      label: 'Noise',
      weight: 2,
      reason: 'You both like a similar noise level in the room',
    ),
    (
      key: 'guests',
      label: 'Guests',
      weight: 2,
      reason: 'You feel the same about having friends over',
    ),
    (
      key: 'study',
      label: 'Studying in the room',
      weight: 1.5,
      reason: 'You study in the room about as often',
    ),
    (
      key: 'sharing',
      label: 'Sharing',
      weight: 1,
      reason: 'You agree on sharing things',
    ),
    (
      key: 'social',
      label: 'Social life',
      weight: 1,
      reason: 'You want a similar kind of roommate friendship',
    ),
    (
      key: 'temperature',
      label: 'Temperature & air',
      weight: 1,
      reason: 'You like the room at a similar temperature',
    ),
  ];

  /// Whether the two students may be matched at all: same sex, both with a
  /// known sex, and no dealbreaker on either side.
  static bool canMatch(MatchProfile me, MatchProfile other) {
    if (me.uid == other.uid) return false;
    if (me.sex.isEmpty || me.sex != other.sex) return false;
    if (me.dealbreakers.any(other.flags.contains)) return false;
    if (other.dealbreakers.any(me.flags.contains)) return false;
    return true;
  }

  /// How well one criterion fits for the pair, 0–1, or null when either
  /// student skipped it.
  static double? criterionFit(TraitScore mine, TraitScore theirs) {
    final a = mine.self;
    final b = theirs.self;
    if (a == null || b == null) return null;

    final similarity = 1 - (a - b).abs() / 4;
    final accepts = [
      if (mine.tolerance != null) _accepts(mine.tolerance!, b),
      if (theirs.tolerance != null) _accepts(theirs.tolerance!, a),
    ];
    final fit = accepts.isEmpty
        ? similarity
        : (similarity + accepts.average) / 2;
    return fit.clamp(0.0, 1.0);
  }

  /// 1 while the roommate's [habit] is within what one [tolerance]s, then 25
  /// points off for each step beyond it.
  static double _accepts(double tolerance, double habit) =>
      habit <= tolerance ? 1 : 1 - (habit - tolerance) / 4;

  /// The full comparison of two students, or null when they cannot be
  /// matched or share no answered criterion.
  Recommendation? score(MatchProfile me, MatchProfile other, {DateTime? now}) {
    if (!canMatch(me, other)) return null;

    final comparison = <TraitComparison>[];
    var weighted = 0.0;
    var totalWeight = 0.0;
    for (final c in criteria) {
      final mine = me.traits[c.key];
      final theirs = other.traits[c.key];
      if (mine == null || theirs == null) continue;
      final fit = criterionFit(mine, theirs);
      if (fit == null) continue;

      comparison.add(
        TraitComparison(
          trait: c.key,
          label: c.label,
          mine: mine.self!,
          theirs: theirs.self!,
          fit: (fit * 100).round() / 100,
        ),
      );
      weighted += c.weight * fit;
      totalWeight += c.weight;
    }
    if (totalWeight == 0) return null;

    return Recommendation(
      otherUid: other.uid,
      score: (weighted / totalWeight * 100).round(),
      reasons: reasonsFor(comparison),
      otherSummary: other.summary,
      comparison: comparison,
      computedAt: now ?? DateTime.now(),
    );
  }

  /// [me]'s matches among [others]: same sex, no dealbreakers, not hidden,
  /// not blocked, and within the margin; best score first, then by name.
  List<Recommendation> recommend(
    MatchProfile me,
    Iterable<MatchProfile> others, {
    Set<String> dismissed = const {},
    Set<String> blocked = const {},
    DateTime? now,
  }) {
    final time = now ?? DateTime.now();
    final results =
        [
          for (final other in others)
            if (!dismissed.contains(other.uid) && !blocked.contains(other.uid))
              score(me, other, now: time),
        ].nonNulls.where((r) => r.score >= minScore).toList()..sort((a, b) {
          final byScore = b.score.compareTo(a.score);
          return byScore != 0
              ? byScore
              : a.otherSummary.name.compareTo(b.otherSummary.name);
        });
    return results.take(limit).toList();
  }

  /// Up to 3 criteria with fit >= 0.8 (heaviest first), plus one heads-up
  /// for the worst criterion if its fit is below 0.5.
  static List<String> reasonsFor(List<TraitComparison> comparison) {
    final byKey = {for (final c in criteria) c.key: c};
    final ranked = [
      for (final t in comparison)
        if (byKey[t.trait] case final c?) (criterion: c, fit: t.fit),
    ];
    if (ranked.isEmpty) return const [];

    final reasons =
        (ranked.where((r) => r.fit >= 0.8).toList()..sort(
              (a, b) => (b.criterion.weight * b.fit).compareTo(
                a.criterion.weight * a.fit,
              ),
            ))
            .take(3)
            .map((r) => r.criterion.reason)
            .toList();

    final worst = minBy(ranked, (r) => r.fit)!;
    if (worst.fit < 0.5) {
      reasons.add(
        'You differ on ${worst.criterion.label.toLowerCase()}; '
        'talk about it in chat',
      );
    }
    return reasons;
  }
}
