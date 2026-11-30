import 'package:collection/collection.dart';

import '../utils/date_parsing.dart';
import 'answer_set.dart';
import 'question.dart';
import 'recommendation.dart';

/// One student's score on one questionnaire criterion (trait).
///
/// Both values are on the 1–5 trait scale. [self] is how the student lives;
/// [tolerance] is how much the student accepts from a roommate, and only
/// exists for the behavior-vs-tolerance traits (cleanliness, noise, guests).
/// A value is null when every question behind it was "Prefer not to say".
class TraitScore {
  final double? self;
  final double? tolerance;

  const TraitScore({this.self, this.tolerance});

  bool get isEmpty => self == null && tolerance == null;

  factory TraitScore.fromMap(Map<String, dynamic> map) => TraitScore(
    self: (map['self'] as num?)?.toDouble(),
    tolerance: (map['tolerance'] as num?)?.toDouble(),
  );

  Map<String, dynamic> toMap() => {'self': self, 'tolerance': tolerance};

  @override
  bool operator ==(Object other) =>
      other is TraitScore && other.self == self && other.tolerance == tolerance;

  @override
  int get hashCode => Object.hash(self, tolerance);
}

/// What the matching needs to know about one student, stored at
/// `traits/{uid}`.
///
/// Each student writes their own document from their submitted answers
/// (answers stay private in `answers/{uid}`), and students of the same sex
/// can read each other's, so every phone can score its own matches without
/// a Cloud Function.
class MatchProfile {
  final String uid;

  /// 'female' or 'male'. Dorms are separated by sex, so only students with
  /// the same value are ever matched.
  final String sex;

  /// trait key → the student's score on it.
  final Map<String, TraitScore> traits;

  /// Dealbreaker keys that apply to this student, from the attribute
  /// questions (e.g. 'smoking' for someone who smokes).
  final List<String> flags;

  /// Dealbreaker keys the student refuses in a roommate.
  final List<String> dealbreakers;

  /// Name, photo, program and year shown on the other student's match card.
  final OtherSummary summary;

  final DateTime? updatedAt;

  const MatchProfile({
    required this.uid,
    required this.sex,
    required this.traits,
    this.flags = const [],
    this.dealbreakers = const [],
    required this.summary,
    this.updatedAt,
  });

  /// Turns submitted answers into per-trait scores.
  ///
  /// The score of a trait is the weighted average of its answered questions,
  /// separately for `self` and `tolerance` questions. Skipped and "Prefer
  /// not to say" answers are left out of the average.
  factory MatchProfile.fromAnswers({
    required String uid,
    required String sex,
    required AnswerSet answers,
    required Iterable<Question> questions,
    required OtherSummary summary,
  }) {
    final sums =
        <String, ({double self, double selfW, double tol, double tolW})>{};
    final flags = <String>{};

    for (final q in questions.where((q) => q.active)) {
      final value = answers.answers[q.id];
      if (value == null) continue;

      if (q.direction == QuestionDirection.attribute) {
        if (q.flag != null &&
            q.flagMinValue != null &&
            value >= q.flagMinValue!) {
          flags.add(q.flag!);
        }
        continue;
      }
      if (!q.isScored) continue;

      final s = sums[q.trait] ?? (self: 0.0, selfW: 0.0, tol: 0.0, tolW: 0.0);
      sums[q.trait] = q.direction == QuestionDirection.self
          ? (
              self: s.self + value * q.weight,
              selfW: s.selfW + q.weight,
              tol: s.tol,
              tolW: s.tolW,
            )
          : (
              self: s.self,
              selfW: s.selfW,
              tol: s.tol + value * q.weight,
              tolW: s.tolW + q.weight,
            );
    }

    double? avg(double sum, double weight) =>
        weight == 0 ? null : _round2(sum / weight);

    return MatchProfile(
      uid: uid,
      sex: normalizeSex(sex) ?? '',
      traits: {
        for (final e in sums.entries)
          e.key: TraitScore(
            self: avg(e.value.self, e.value.selfW),
            tolerance: avg(e.value.tol, e.value.tolW),
          ),
      },
      flags: flags.toList()..sort(),
      dealbreakers: answers.dealbreakers.where((d) => d != 'none').toList()
        ..sort(),
      summary: summary,
    );
  }

  /// 'Male', 'male', 'MALE' → 'male'. Anything else → null, because such a
  /// student cannot be placed in a dorm and is never matched.
  static String? normalizeSex(String? value) {
    final v = value?.trim().toLowerCase();
    return v == 'female' || v == 'male' ? v : null;
  }

  factory MatchProfile.fromMap(String uid, Map<String, dynamic> map) =>
      MatchProfile(
        uid: uid,
        sex: normalizeSex(map['sex'] as String?) ?? '',
        traits: (map['traits'] as Map? ?? const {}).map(
          (k, v) => MapEntry(
            k as String,
            TraitScore.fromMap(Map<String, dynamic>.from(v as Map)),
          ),
        ),
        flags: (map['flags'] as List? ?? const []).cast<String>(),
        dealbreakers: (map['dealbreakers'] as List? ?? const []).cast<String>(),
        summary: OtherSummary.fromMap(
          Map<String, dynamic>.from(map['summary'] as Map? ?? const {}),
        ),
        updatedAt: parseDate(map['updatedAt']),
      );

  /// [updatedAt] is left out so the service can write a server timestamp.
  Map<String, dynamic> toMap() => {
    'sex': sex,
    'traits': {for (final e in traits.entries) e.key: e.value.toMap()},
    'flags': flags,
    'dealbreakers': dealbreakers,
    'summary': summary.toMap(),
  };

  @override
  bool operator ==(Object other) =>
      other is MatchProfile &&
      other.uid == uid &&
      other.sex == sex &&
      const MapEquality<String, TraitScore>().equals(other.traits, traits) &&
      const ListEquality<String>().equals(other.flags, flags) &&
      const ListEquality<String>().equals(other.dealbreakers, dealbreakers) &&
      other.summary == summary &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
    uid,
    sex,
    const MapEquality<String, TraitScore>().hash(traits),
    Object.hashAll(flags),
    Object.hashAll(dealbreakers),
    summary,
    updatedAt,
  );
}

double _round2(double v) => (v * 100).round() / 100;
