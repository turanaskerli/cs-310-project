import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/models/answer_set.dart';
import 'package:roommate_finder/models/match_profile.dart';
import 'package:roommate_finder/models/recommendation.dart';
import 'package:roommate_finder/services/matching/matching_engine.dart';

import '../helpers/test_data.dart';

/// A student with the same [self] score on every criterion, and [tolerance]
/// on cleanliness, noise and guests when given.
MatchProfile student(
  String uid, {
  String sex = 'male',
  double self = 3,
  double? tolerance,
  Map<String, TraitScore> overrides = const {},
  List<String> flags = const [],
  List<String> dealbreakers = const [],
  String? name,
}) => MatchProfile(
  uid: uid,
  sex: sex,
  traits: {
    for (final c in MatchingEngine.criteria)
      c.key: TraitScore(
        self: self,
        tolerance: const {'cleanliness', 'noise', 'guests'}.contains(c.key)
            ? tolerance
            : null,
      ),
    ...overrides,
  },
  flags: flags,
  dealbreakers: dealbreakers,
  summary: OtherSummary(name: name ?? uid),
);

void main() {
  const engine = MatchingEngine();

  group('MatchProfile.fromAnswers', () {
    test('averages self and tolerance answers per criterion', () {
      final profile = MatchProfile.fromAnswers(
        uid: 'me',
        sex: 'Male',
        answers: AnswerSet(answers: firstOptionAnswers(), isDraft: false),
        questions: loadQuestionBank(),
        summary: const OtherSummary(name: 'Me'),
      );

      expect(profile.sex, 'male');
      // sleep_1 = 1, sleep_2 = 1, sleep_3 = 4 (its first option).
      expect(profile.traits['sleep'], const TraitScore(self: 2));
      // clean_1 = 1, clean_2 = 5; both tolerance questions = 1.
      expect(
        profile.traits['cleanliness'],
        const TraitScore(self: 3, tolerance: 1),
      );
      // study_3 (weight 0.75) = 5 with study_1 = study_2 = 1.
      expect(profile.traits['study']!.self, closeTo(2.09, 0.01));
      expect(profile.traits.keys, hasLength(8));
      expect(profile.flags, isEmpty);
    });

    test('attribute answers set flags; prefer-not-to-say is skipped', () {
      final profile = MatchProfile.fromAnswers(
        uid: 'me',
        sex: 'female',
        answers: AnswerSet(
          answers: {
            'sleep_1': 2,
            'sleep_2': null,
            'db_smoke': 1,
            'db_vape': 0,
            'db_alcohol': null,
          },
          dealbreakers: const ['overnight_guests'],
          isDraft: false,
        ),
        questions: loadQuestionBank(),
        summary: const OtherSummary(name: 'Me'),
      );

      expect(profile.traits['sleep'], const TraitScore(self: 2));
      expect(profile.traits.containsKey('noise'), isFalse);
      expect(profile.flags, ['smoking']);
      expect(profile.dealbreakers, ['overnight_guests']);
    });

    test('round-trips through a Firestore map', () {
      final profile = student('a', tolerance: 4, flags: ['vaping']);
      expect(MatchProfile.fromMap('a', profile.toMap()), profile);
    });

    test('only female and male are kept as sex', () {
      expect(MatchProfile.normalizeSex(' Female '), 'female');
      expect(MatchProfile.normalizeSex('MALE'), 'male');
      expect(MatchProfile.normalizeSex('Prefer not to say'), isNull);
      expect(MatchProfile.normalizeSex(null), isNull);
    });
  });

  group('hard filters', () {
    test('only students of the same sex are matched', () {
      expect(engine.score(student('a'), student('b')), isNotNull);
      expect(engine.score(student('a'), student('b', sex: 'female')), isNull);
      expect(
        engine.score(student('a', sex: 'female'), student('b', sex: 'male')),
        isNull,
      );
    });

    test('a student without a sex is never matched', () {
      expect(
        engine.score(student('a', sex: ''), student('b', sex: '')),
        isNull,
      );
    });

    test('nobody is matched with themselves', () {
      expect(engine.score(student('a'), student('a')), isNull);
    });

    test('a dealbreaker on either side drops the pair', () {
      final smoker = student('smoker', flags: ['smoking']);
      final refusesSmokers = student('b', dealbreakers: ['smoking']);

      expect(engine.score(refusesSmokers, smoker), isNull);
      expect(engine.score(smoker, refusesSmokers), isNull);
      expect(
        engine.score(student('c', dealbreakers: ['vaping']), smoker),
        isNotNull,
      );
    });
  });

  group('scoring each criterion', () {
    test('identical answers score 100', () {
      final r = engine.score(student('a', self: 2), student('b', self: 2))!;
      expect(r.score, 100);
      expect(r.comparison, hasLength(8));
      expect(r.comparison.every((c) => c.fit == 1), isTrue);
    });

    test('each step apart costs 25 points', () {
      expect(
        MatchingEngine.criterionFit(
          const TraitScore(self: 2),
          const TraitScore(self: 3),
        ),
        0.75,
      );
      expect(
        MatchingEngine.criterionFit(
          const TraitScore(self: 1),
          const TraitScore(self: 5),
        ),
        0,
      );
    });

    test('accepting the roommate\'s habits raises the fit', () {
      // Messy (4) and tidy (2): similarity 0.5.
      const messy = TraitScore(self: 4, tolerance: 4);
      const tidyButRelaxed = TraitScore(self: 2, tolerance: 4);
      const tidyAndStrict = TraitScore(self: 2, tolerance: 1);

      // Both accept the other: (0.5 + 1) / 2.
      expect(MatchingEngine.criterionFit(messy, tidyButRelaxed), 0.75);
      // The strict one accepts up to 1, the habit is 4: 0.25. Average of
      // 0.25 and 1 is 0.625; with similarity 0.5 → 0.5625.
      expect(MatchingEngine.criterionFit(messy, tidyAndStrict), 0.5625);
    });

    test('a criterion one of them skipped is left out', () {
      final me = student('a', overrides: {'temperature': const TraitScore()});
      final r = engine.score(me, student('b'))!;

      expect(r.comparison.map((c) => c.trait), isNot(contains('temperature')));
      expect(r.score, 100);
    });

    test('heavier criteria count more', () {
      // Off by 4 steps on sleep (weight 3) vs. on temperature (weight 1).
      final sleepOff = engine.score(
        student('a'),
        student('b', overrides: {'sleep': const TraitScore(self: 5)}),
      )!;
      final tempOff = engine.score(
        student('a'),
        student('b', overrides: {'temperature': const TraitScore(self: 5)}),
      )!;

      expect(sleepOff.score, lessThan(tempOff.score));
    });

    test('reasons name good fits and warn about the worst one', () {
      final r = engine.score(
        student('a', overrides: {'sleep': const TraitScore(self: 1)}),
        student('b', overrides: {'sleep': const TraitScore(self: 5)}),
      )!;

      expect(r.reasons.length, 4);
      expect(
        r.reasons.last,
        'You differ on sleep schedule; talk about it in chat',
      );
    });
  });

  group('recommend', () {
    test('shows everyone within 25 points of a perfect match', () {
      expect(engine.minScore, 75);

      final me = student('me', self: 3);
      final list = engine.recommend(me, [
        student('same', self: 3), // 100
        student('one_step', self: 4), // 75, on the edge
        student('two_steps', self: 5), // 50
        student('other_sex', self: 3, sex: 'female'),
      ]);

      expect(list.map((r) => r.otherUid), ['same', 'one_step']);
      expect(list.map((r) => r.score), [100, 75]);
    });

    test('best match first, ties by name', () {
      final me = student('me', self: 3);
      final list = engine.recommend(me, [
        student('c', self: 4, name: 'Zeki'),
        student('b', self: 3, name: 'Ali'),
        student('a', self: 2, name: 'Can'),
      ]);

      expect(list.map((r) => r.otherSummary.name), ['Ali', 'Can', 'Zeki']);
    });

    test('hidden and blocked students are left out', () {
      final list = engine.recommend(
        student('me'),
        [student('a'), student('b'), student('c')],
        dismissed: {'a'},
        blocked: {'b'},
      );

      expect(list.map((r) => r.otherUid), ['c']);
    });

    test('the margin and the limit can be changed', () {
      final strict = const MatchingEngine(margin: 10, limit: 2);
      expect(strict.minScore, 90);

      final list = strict.recommend(student('me', self: 3), [
        for (var i = 0; i < 5; i++) student('s$i', self: 3),
        student('far', self: 4),
      ]);

      expect(list, hasLength(2));
      expect(list.every((r) => r.score >= 90), isTrue);
    });
  });
}
