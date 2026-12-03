import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:roommate_finder/models/connection.dart';
import 'package:roommate_finder/models/recommendation.dart';
import 'package:roommate_finder/providers/connections_provider.dart';
import 'package:roommate_finder/screens/matches/matches_screen.dart';
import 'package:roommate_finder/services/mock/mock_connection_service.dart';
import 'package:roommate_finder/services/mock/mock_match_service.dart';
import 'package:roommate_finder/utils/app_routes.dart';
import 'package:roommate_finder/utils/app_theme.dart';

void main() {
  late MockMatchService service;
  late _Connections connections;

  setUp(() {
    service = MockMatchService(delay: Duration.zero);
    connections = _Connections();
  });
  tearDown(() => service.dispose());

  Future<void> pumpScreen(
    WidgetTester tester, {
    Size size = const Size(360, 640),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ConnectionsProvider(service: connections)..start(),
        child: MaterialApp(
          theme: AppTheme.light,
          home: MatchesScreen(service: service),
          routes: {
            AppRoutes.matchDetail: (context) => Scaffold(
              body: Text(
                'Detail for ${ModalRoute.of(context)!.settings.arguments.runtimeType}',
              ),
            ),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the best match first with score and reasons', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(
      find.text('10 suggested roommates, best match first'),
      findsOneWidget,
    );
    expect(find.text('Deniz Yılmaz'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('You keep similar sleep hours'), findsWidgets);
  });

  testWidgets('tapping ✕ removes the card', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.byTooltip('Hide').first);
    await tester.pumpAndSettle();

    expect(find.text('Deniz Yılmaz'), findsNothing);
    expect(
      find.text('9 suggested roommates, best match first'),
      findsOneWidget,
    );
    expect(
      find.text('Deniz Yılmaz is hidden from your matches'),
      findsOneWidget,
    );
  });

  testWidgets('swiping a card removes it', (tester) async {
    await pumpScreen(tester);

    await tester.drag(find.text('Deniz Yılmaz'), const Offset(-600, 0));
    await tester.pumpAndSettle();

    expect(find.text('Deniz Yılmaz'), findsNothing);
    expect(find.text('Elif Kaya'), findsOneWidget);
  });

  testWidgets('View profile opens Match detail with the match', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.widgetWithText(OutlinedButton, 'View profile').first);
    await tester.pumpAndSettle();

    expect(find.text('Detail for Recommendation'), findsOneWidget);
  });

  testWidgets('Request sends the match and confirms', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Request').first);
    await tester.pumpAndSettle();

    expect(connections.sent, ['mock_deniz']);
    expect(find.text('Request sent to Deniz Yılmaz'), findsOneWidget);
  });

  testWidgets('cards show requests and chats the student already has', (
    tester,
  ) async {
    // Tall enough that every card is built.
    tester.view.physicalSize = const Size(430, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final real = MockConnectionService(delay: Duration.zero);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ConnectionsProvider(service: real)..start(),
        child: MaterialApp(
          theme: AppTheme.light,
          home: MatchesScreen(service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The mock data: I chat with Deniz, asked Mehmet, and Elif asked me.
    Finder buttonIn(String name, String label) => find.descendant(
      of: find.ancestor(of: find.text(name), matching: find.byType(Card)),
      matching: find.widgetWithText(FilledButton, label),
    );
    expect(buttonIn('Deniz Yılmaz', 'In Chats'), findsOneWidget);
    expect(buttonIn('Mehmet Demir', 'Request sent'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(buttonIn('Mehmet Demir', 'Request sent'))
          .onPressed,
      isNull,
    );
    expect(buttonIn('Elif Kaya', 'Answer request'), findsOneWidget);

    final emre = buttonIn('Emre Çelik', 'Request');
    expect(emre, findsOneWidget);
    await tester.tap(emre);
    await tester.pumpAndSettle();

    expect(buttonIn('Emre Çelik', 'Request sent'), findsOneWidget);
  });

  testWidgets('a double tap on Request sends one request', (tester) async {
    await pumpScreen(tester);

    final button = find.widgetWithText(FilledButton, 'Request').first;
    await tester.tap(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(connections.sent, ['mock_deniz']);
  });

  testWidgets('says so when they already asked you', (tester) async {
    connections.fromOther = true;
    await pumpScreen(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Request').first);
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Deniz Yılmaz already sent you a request. Answer it in Requests',
      ),
      findsOneWidget,
    );
  });

  testWidgets('says so when the request cannot be sent', (tester) async {
    connections.fails = true;
    await pumpScreen(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Request').first);
    await tester.pumpAndSettle();

    expect(
      find.text('Could not send your request to Deniz Yılmaz'),
      findsOneWidget,
    );
  });

  testWidgets('empty state when every match is hidden', (tester) async {
    for (final id in [
      'mock_deniz',
      'mock_elif',
      'mock_mehmet',
      'mock_zeynep',
      'mock_can',
      'mock_aylin',
      'mock_emre',
      'mock_selin',
      'mock_lukas',
      'mock_burak',
    ]) {
      await service.dismiss(id);
    }
    await pumpScreen(tester);

    expect(find.text('No matches yet'), findsOneWidget);
  });

  testWidgets('no overflow on a large phone', (tester) async {
    await pumpScreen(tester, size: const Size(430, 932));

    expect(find.text('Deniz Yılmaz'), findsOneWidget);
  });
}

/// Remembers who was sent a request; nobody has an open one yet.
class _Connections extends MockConnectionService {
  _Connections() : super(delay: Duration.zero);

  final List<String> sent = [];
  bool fails = false;

  /// The pair already has a request, sent by the other student.
  bool fromOther = false;

  @override
  Stream<List<Connection>> watchIncomingRequests() => Stream.value(const []);

  @override
  Stream<List<Connection>> watchOutgoingRequests() => Stream.value(const []);

  @override
  Stream<List<Connection>> watchChats() => Stream.value(const []);

  @override
  Future<Connection> sendRequest({
    required String otherUid,
    required OtherSummary other,
    int? score,
  }) async {
    if (fails) throw Exception('offline');
    sent.add(otherUid);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return Connection(
      id: 'request',
      fromUid: fromOther ? otherUid : currentUid,
      toUid: fromOther ? currentUid : otherUid,
      fromSummary: MockConnectionService.mySummary,
      toSummary: other,
      createdAt: DateTime(2026),
    );
  }
}
