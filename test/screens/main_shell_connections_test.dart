import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:roommate_finder/models/recommendation.dart';
import 'package:roommate_finder/providers/connections_provider.dart';
import 'package:roommate_finder/screens/home/main_shell.dart';
import 'package:roommate_finder/services/app_services.dart';
import 'package:roommate_finder/services/auth_service.dart';
import 'package:roommate_finder/services/mock/mock_auth_service.dart';
import 'package:roommate_finder/services/mock/mock_connection_service.dart';
import 'package:roommate_finder/services/mock/mock_match_service.dart';
import 'package:roommate_finder/services/mock/mock_user_service.dart';
import 'package:roommate_finder/utils/app_theme.dart';

import '../helpers/test_app.dart';

/// The main tabs with the app's real providers: Requests, Chats and the tab
/// badges all share one ConnectionsProvider.
void main() {
  late MockConnectionService connections;

  setUp(() {
    connections = MockConnectionService(delay: Duration.zero);
    AppServices.connections = connections;
    AppServices.matches = MockMatchService(delay: Duration.zero);
    AppServices.users = MockUserService(delay: Duration.zero);
    AppServices.auth = MockAuthService(
      delay: Duration.zero,
      signedInAs: const AuthUser(
        uid: 'u1',
        email: 'arda@sabanciuniv.edu',
        emailVerified: true,
      ),
    );
  });

  Future<void> pumpShell(WidgetTester tester) async {
    await tester.pumpWidget(
      await buildTestApp(
        child: MaterialApp(theme: AppTheme.light, home: const MainShell()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder badge(String count) =>
      find.descendant(of: find.byType(Badge), matching: find.text(count));

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the tabs show the incoming requests and unread chats', (
    tester,
  ) async {
    await pumpShell(tester);

    // 3 incoming requests; Deniz and Selin wrote messages I have not read.
    expect(badge('3'), findsOneWidget);
    expect(badge('2'), findsOneWidget);

    await tester.runAsync(() => connections.markRead('conn_deniz'));
    await tester.pumpAndSettle();
    expect(badge('1'), findsOneWidget);
  });

  testWidgets('accepting in Requests moves the chat to Chats at once', (
    tester,
  ) async {
    await pumpShell(tester);
    await openTab(tester, 'Requests');

    await tester.tap(find.widgetWithText(FilledButton, 'Accept').first);
    await tester.pumpAndSettle();
    expect(badge('2'), findsNWidgets(2)); // 2 requests left, 2 unread chats

    await openTab(tester, 'Chats');
    expect(find.text('Elif Kaya'), findsOneWidget);
    expect(find.text('Say hi to start the conversation 👋'), findsOneWidget);
  });

  testWidgets('a request sent from another tab shows in Outgoing', (
    tester,
  ) async {
    await pumpShell(tester);
    final provider = tester
        .element(find.byType(MainShell))
        .read<ConnectionsProvider>();

    await tester.runAsync(
      () => provider.sendRequest(
        otherUid: 'mock_burak',
        other: const OtherSummary(name: 'Burak Aydın', program: 'Economics'),
        score: 81,
      ),
    );
    await tester.pumpAndSettle();
    await openTab(tester, 'Requests');
    await tester.tap(find.text('Outgoing (3)'));
    await tester.pumpAndSettle();

    expect(find.text('Burak Aydın'), findsOneWidget);
    expect(find.text('81%'), findsOneWidget);
  });
}
