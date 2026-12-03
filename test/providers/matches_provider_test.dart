import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/models/recommendation.dart';
import 'package:roommate_finder/providers/auth_provider.dart';
import 'package:roommate_finder/providers/matches_provider.dart';
import 'package:roommate_finder/services/mock/mock_auth_service.dart';
import 'package:roommate_finder/services/match_service.dart';
import 'package:roommate_finder/services/mock/mock_match_service.dart';

/// A match service whose stream and dismiss the test controls.
class _ControlledService implements MatchService {
  StreamController<List<Recommendation>> controller = StreamController();
  bool failDismiss = false;
  int listens = 0;

  @override
  Stream<List<Recommendation>> watchRecommendations() {
    listens++;
    controller = StreamController();
    return controller.stream;
  }

  @override
  Future<void> dismiss(String otherUid) async {
    if (failDismiss) throw Exception('offline');
  }

  @override
  Future<List<TraitComparison>> getComparison(String otherUid) async =>
      const [];
}

Recommendation _match(String uid, int score) => Recommendation(
  otherUid: uid,
  score: score,
  reasons: const [],
  otherSummary: OtherSummary(name: uid),
);

void main() {
  test('loads the mock matches, best first', () async {
    final service = MockMatchService(delay: Duration.zero);
    final provider = MatchesProvider(service: service);
    addTearDown(provider.dispose);
    addTearDown(service.dispose);

    expect(provider.isLoading, isTrue);
    await pumpEventQueue();

    expect(provider.isLoading, isFalse);
    expect(provider.matches, hasLength(10));
    expect(provider.matches.first.otherUid, 'mock_deniz');
  });

  test(
    'dismiss hides the match at once and after the service updates',
    () async {
      final service = MockMatchService(delay: Duration.zero);
      final provider = MatchesProvider(service: service);
      addTearDown(provider.dispose);
      addTearDown(service.dispose);
      await pumpEventQueue();

      var notified = 0;
      provider.addListener(() => notified++);
      final done = provider.dismiss('mock_deniz');

      expect(
        provider.matches.map((m) => m.otherUid),
        isNot(contains('mock_deniz')),
      );
      await done;
      await pumpEventQueue();
      expect(provider.matches, hasLength(9));
      expect(notified, greaterThanOrEqualTo(2));
    },
  );

  test('a failed dismiss brings the card back and rethrows', () async {
    final service = _ControlledService();
    final provider = MatchesProvider(service: service);
    addTearDown(provider.dispose);
    service.controller.add([_match('a', 90), _match('b', 80)]);
    await pumpEventQueue();

    service.failDismiss = true;
    await expectLater(provider.dismiss('a'), throwsException);
    expect(provider.matches.map((m) => m.otherUid), ['a', 'b']);
  });

  test('updates from the service reach listeners', () async {
    final service = _ControlledService();
    final provider = MatchesProvider(service: service);
    addTearDown(provider.dispose);

    service.controller.add([_match('a', 90)]);
    await pumpEventQueue();
    service.controller.add([_match('a', 90), _match('b', 80)]);
    await pumpEventQueue();

    expect(provider.matches.map((m) => m.otherUid), ['a', 'b']);
  });

  test('a first error retries once by itself', () async {
    final service = _ControlledService();
    final provider = MatchesProvider(
      service: service,
      retryDelay: Duration.zero,
    );
    addTearDown(provider.dispose);

    service.controller.addError(Exception('permission-denied'));
    await pumpEventQueue();
    expect(provider.error, isNull);
    expect(provider.isLoading, isTrue);
    expect(service.listens, 2);

    service.controller.add([_match('a', 90)]);
    await pumpEventQueue();
    expect(provider.isLoading, isFalse);
    expect(provider.matches, hasLength(1));
  });

  test('an error after the retry is shown and refresh listens again', () async {
    final service = _ControlledService();
    final provider = MatchesProvider(
      service: service,
      retryDelay: Duration.zero,
    );
    addTearDown(provider.dispose);

    service.controller.addError(Exception('offline'));
    await pumpEventQueue();
    service.controller.addError(Exception('offline'));
    await pumpEventQueue();
    expect(provider.error, isNotNull);
    expect(provider.isLoading, isFalse);
    expect(service.listens, 2);

    provider.refresh();
    expect(provider.isLoading, isTrue);
    expect(provider.error, isNull);
    expect(service.listens, 3);

    service.controller.add([_match('a', 90)]);
    await pumpEventQueue();
    expect(provider.matches, hasLength(1));
  });

  test('waits until the email is verified before loading', () async {
    final authService = MockAuthService(delay: Duration.zero);
    final auth = AuthProvider(authService);
    addTearDown(auth.dispose);
    final service = _ControlledService();
    final provider = MatchesProvider(service: service, auth: auth);
    addTearDown(provider.dispose);

    await auth.signUp(email: 'a@sabanciuniv.edu', password: 'password123');
    await pumpEventQueue();
    // Signed in, but the rules refuse an unverified email: nothing loads.
    expect(service.listens, 0);

    await auth.reloadAndCheckVerified();
    await pumpEventQueue();
    expect(service.listens, 1);
    expect(provider.isLoading, isTrue);
    service.controller.add([_match('b', 90)]);
    await pumpEventQueue();
    expect(provider.matches.single.otherUid, 'b');
  });

  test('waits for a sign-in and starts again for the next student', () async {
    final authService = MockAuthService(delay: Duration.zero);
    final auth = AuthProvider(authService);
    addTearDown(auth.dispose);
    final service = _ControlledService();
    final provider = MatchesProvider(service: service, auth: auth);
    addTearDown(provider.dispose);

    // Nobody is signed in: nothing is loaded.
    expect(service.listens, 0);
    expect(provider.isLoading, isFalse);
    expect(provider.matches, isEmpty);

    await auth.logIn(email: 'a@sabanciuniv.edu', password: 'password123');
    await pumpEventQueue();
    expect(service.listens, 1);
    service.controller.add([_match('b', 90)]);
    await pumpEventQueue();
    expect(provider.matches.single.otherUid, 'b');

    await auth.logOut();
    await pumpEventQueue();
    expect(provider.matches, isEmpty);

    await auth.logIn(email: 'c@sabanciuniv.edu', password: 'password123');
    await pumpEventQueue();
    expect(service.listens, 2);
    expect(provider.isLoading, isTrue);
  });
}
