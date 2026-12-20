import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/utils/app_theme.dart';
import 'package:roommate_finder/widgets/welcome/project_about_section.dart';

void main() {
  Future<void> pumpSection(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: const Scaffold(
        body: SingleChildScrollView(child: ProjectAboutSection()),
      ),
    ),
  );

  testWidgets('introduces the project, team, flow, build and challenge', (
    tester,
  ) async {
    await pumpSection(tester);

    for (final title in [
      'About this project',
      'Why we built it',
      'The team',
      'How it works',
      'How it is built',
      'Most challenging feature: matching on the phone',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
  });

  testWidgets('lists every team member with their initials', (tester) async {
    await pumpSection(tester);

    for (final name in [
      'Turan Asgarli',
      'Murad Mammadov',
      'Bassam Khoja',
      'Mustafa Arda Terzi',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text('TA'), findsOneWidget);
    expect(find.text('MA'), findsOneWidget); // Mustafa Arda
  });

  testWidgets('fits a small phone without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pumpSection(tester);
    expect(tester.takeException(), isNull);
  });
}
