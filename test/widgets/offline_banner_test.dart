import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/services/app_services.dart';
import 'package:roommate_finder/services/auth_service.dart';
import 'package:roommate_finder/services/mock/mock_auth_service.dart';
import 'package:roommate_finder/services/mock/mock_connection_service.dart';
import 'package:roommate_finder/services/mock/mock_match_service.dart';
import 'package:roommate_finder/services/mock/mock_network_service.dart';
import 'package:roommate_finder/services/mock/mock_user_service.dart';

import '../helpers/test_app.dart';

void main() {
  late MockNetworkService network;
  final banner = find.textContaining("You're offline");

  setUp(() {
    network = MockNetworkService();
    AppServices.network = network;
    AppServices.matches = MockMatchService(delay: Duration.zero);
    AppServices.connections = MockConnectionService(delay: Duration.zero);
    AppServices.users = MockUserService(delay: Duration.zero);
    AppServices.auth = MockAuthService(
      delay: Duration.zero,
      signedInAs: const AuthUser(
        uid: 'me',
        email: 'me@sabanciuniv.edu',
        emailVerified: true,
      ),
    );
  });
  tearDown(() => AppServices.network = MockNetworkService());

  Future<void> setOnline(WidgetTester tester, bool online) async {
    network.setOnline(online);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  testWidgets('shows above the saved list offline and hides again online', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await buildTestApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Requests'));
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
    expect(find.text('Elif Kaya'), findsOneWidget);

    await setOnline(tester, false);
    expect(banner, findsOneWidget);
    // The open tab and its saved list are still there.
    expect(find.text('Elif Kaya'), findsOneWidget);

    await setOnline(tester, true);
    expect(banner, findsNothing);
    expect(find.text('Elif Kaya'), findsOneWidget);
  });
}
