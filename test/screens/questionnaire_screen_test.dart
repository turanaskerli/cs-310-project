import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/models/answer_set.dart';
import 'package:roommate_finder/screens/questionnaire/questionnaire_screen.dart';
import 'package:roommate_finder/services/mock/mock_questionnaire_service.dart';
import 'package:roommate_finder/utils/app_routes.dart';
import 'package:roommate_finder/utils/app_theme.dart';

import '../helpers/test_data.dart';

/// Fails to load the saved answers until [failing] is turned off.
class _FailingService extends MockQuestionnaireService {
  bool failing = true;

  _FailingService() : super(bundle: FileAssetBundle(), delay: Duration.zero);

  @override
  Future<AnswerSet?> getMyAnswers() async {
    if (failing) throw Exception('offline');
    return super.getMyAnswers();
  }
}

void main() {
  late MockQuestionnaireService service;

  Future<void> pumpScreen(
    WidgetTester tester, {
    AnswerSet? saved,
    Size size = const Size(360, 640),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    service = MockQuestionnaireService(
      bundle: FileAssetBundle(),
      delay: Duration.zero,
      initialAnswers: saved,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: QuestionnaireScreen(service: service),
        routes: {
          AppRoutes.dealbreakers: (_) =>
              const Scaffold(body: Text('Dealbreakers page')),
        },
      ),
    );
    await tester.pumpAndSettle();
  }

  /// What the service has stored. The mock waits on a timer, so this runs
  /// outside the test's fake clock.
  Future<AnswerSet?> savedAnswers(WidgetTester tester) =>
      tester.runAsync<AnswerSet?>(service.getMyAnswers);

  FilledButton nextButton(WidgetTester tester) =>
      tester.widget(find.widgetWithText(FilledButton, 'Next'));

  testWidgets('first page shows the sleep section and progress', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(find.text('Sleep schedule'), findsOneWidget);
    expect(find.text('Section 1 of 9'), findsOneWidget);
    expect(find.text('Back'), findsNothing);
    expect(nextButton(tester).onPressed, isNull);
  });

  testWidgets('Next unlocks once every question is answered', (tester) async {
    await pumpScreen(tester);

    for (final label in [
      'Before 23:00',
      'Before 08:00',
      'Asleep for a while already',
    ]) {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pump();
    }
    expect(nextButton(tester).onPressed, isNotNull);

    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pumpAndSettle();
    expect(find.text('Cleanliness'), findsOneWidget);
    expect(find.text('Section 2 of 9'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Back'));
    await tester.pumpAndSettle();
    expect(find.text('Sleep schedule'), findsOneWidget);
    expect(nextButton(tester).onPressed, isNotNull);
  });

  testWidgets('Save draft confirms with a message', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();

    expect(find.text('Draft saved'), findsOneWidget);
  });

  testWidgets('saved answers are filled in and the last page opens '
      'Dealbreakers', (tester) async {
    await pumpScreen(tester, saved: AnswerSet(answers: firstOptionAnswers()));

    for (var page = 1; page <= 8; page++) {
      expect(find.text('Section $page of 9'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Next'));
      await tester.pumpAndSettle();
    }

    expect(find.text('Dealbreakers page'), findsOneWidget);
  });

  Future<void> answerSleepPage(WidgetTester tester) async {
    for (final label in [
      'Before 23:00',
      'Before 08:00',
      'Asleep for a while already',
    ]) {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pump();
    }
  }

  testWidgets('Next saves the page as a draft', (tester) async {
    await pumpScreen(tester);
    await answerSleepPage(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pumpAndSettle();

    final saved = await savedAnswers(tester);
    expect(saved!.isDraft, isTrue);
    expect(saved.answers.keys, containsAll(['sleep_1', 'sleep_2', 'sleep_3']));
    expect(find.text('Draft saved'), findsNothing);
  });

  testWidgets('answers are saved when the app goes to the background', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Before 23:00'));
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    expect((await savedAnswers(tester))!.answers, {'sleep_1': 1});
  });

  testWidgets('answers are saved when the screen closes', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Before 23:00'));
    await tester.pump();

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    expect((await savedAnswers(tester))!.answers, {'sleep_1': 1});
  });

  testWidgets('a draft reopens on the first unfinished page', (tester) async {
    final answers = firstOptionAnswers()
      ..removeWhere((id, _) => id.startsWith('noise_'));
    await pumpScreen(tester, saved: AnswerSet(answers: answers));

    expect(find.text('Section 3 of 9'), findsOneWidget);
    expect(find.text('Noise'), findsOneWidget);
  });

  testWidgets('submitted answers reopen on the first page', (tester) async {
    final answers = firstOptionAnswers()
      ..removeWhere((id, _) => id.startsWith('noise_'));
    await pumpScreen(
      tester,
      saved: AnswerSet(answers: answers, isDraft: false),
    );

    expect(find.text('Section 1 of 9'), findsOneWidget);
  });

  testWidgets('a failed load shows Try again, then the questions', (
    tester,
  ) async {
    final failing = _FailingService();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: QuestionnaireScreen(service: failing),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not load the questions'), findsOneWidget);

    failing.failing = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not load the questions'), findsNothing);
    expect(find.text('Next'), findsOneWidget);
  });

  testWidgets('no overflow on a large phone', (tester) async {
    await pumpScreen(tester, size: const Size(430, 932));

    expect(find.text('Sleep schedule'), findsOneWidget);
  });
}
