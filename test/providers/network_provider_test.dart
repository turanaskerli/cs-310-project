import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/providers/auth_provider.dart';
import 'package:roommate_finder/providers/network_provider.dart';
import 'package:roommate_finder/services/auth_service.dart';
import 'package:roommate_finder/services/mock/mock_auth_service.dart';
import 'package:roommate_finder/services/mock/mock_network_service.dart';

void main() {
  const delay = Duration(milliseconds: 40);
  Future<void> wait([int ms = 80]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  test('turns offline after the delay and online at once', () async {
    final network = MockNetworkService();
    final provider = NetworkProvider(service: network, delay: delay);
    addTearDown(provider.dispose);
    await wait(5);

    network.setOnline(false);
    await wait(5);
    expect(provider.isOffline, isFalse);
    await wait();
    expect(provider.isOffline, isTrue);

    network.setOnline(true);
    await wait(5);
    expect(provider.isOffline, isFalse);
  });

  test('a short cache answer at start does not count as offline', () async {
    final network = MockNetworkService(online: false);
    final provider = NetworkProvider(service: network, delay: delay);
    addTearDown(provider.dispose);
    var changes = 0;
    provider.addListener(() => changes++);

    await wait(5);
    network.setOnline(true);
    await wait();

    expect(provider.isOffline, isFalse);
    expect(changes, 0);
  });

  test('logging out clears the offline state', () async {
    final auth = AuthProvider(
      MockAuthService(
        delay: Duration.zero,
        signedInAs: const AuthUser(
          uid: 'me',
          email: 'me@sabanciuniv.edu',
          emailVerified: true,
        ),
      ),
    );
    final provider = NetworkProvider(
      service: MockNetworkService(online: false),
      auth: auth,
      delay: delay,
    );
    addTearDown(() {
      provider.dispose();
      auth.dispose();
    });
    await wait();
    expect(provider.isOffline, isTrue);

    await auth.logOut();
    await wait();
    expect(provider.isOffline, isFalse);
  });
}
