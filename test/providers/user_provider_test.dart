import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/providers/auth_provider.dart';
import 'package:roommate_finder/providers/user_provider.dart';
import 'package:roommate_finder/services/auth_service.dart';
import 'package:roommate_finder/services/mock/mock_auth_service.dart';
import 'package:roommate_finder/services/mock/mock_user_service.dart';

void main() {
  late MockUserService users;

  setUp(() => users = MockUserService(delay: Duration.zero));

  // The mock service waits a (zero) delay before its first profile.
  Future<void> settle() => pumpEventQueue();

  test('loads the profile, then follows every save', () async {
    final provider = UserProvider(service: users);
    addTearDown(provider.dispose);
    expect(provider.isLoading, isTrue);

    await settle();
    expect(provider.isLoading, isFalse);
    expect(provider.user, MockUserService.fakeUser);

    await provider.save(MockUserService.fakeUser.copyWith(name: 'Renamed'));
    await settle();
    expect(provider.user!.name, 'Renamed');
  });

  test('a student without a profile has none', () async {
    final provider = UserProvider(
      service: MockUserService(delay: Duration.zero, startEmpty: true),
    );
    addTearDown(provider.dispose);

    await settle();
    expect(provider.isLoading, isFalse);
    expect(provider.user, isNull);
  });

  test('loads nothing until a verified student is signed in', () async {
    final auth = MockAuthService(delay: Duration.zero);
    final authProvider = AuthProvider(auth);
    addTearDown(authProvider.dispose);
    final provider = UserProvider(service: users, auth: authProvider);
    addTearDown(provider.dispose);

    await settle();
    expect(provider.isLoading, isFalse);
    expect(provider.user, isNull);

    await auth.logIn(email: 'ayse@sabanciuniv.edu', password: 'secret123');
    await settle();
    await settle();
    expect(provider.user, MockUserService.fakeUser);

    await auth.logOut();
    await settle();
    expect(provider.user, isNull);
  });

  test('a load error is reported', () async {
    final provider = UserProvider(service: _FailingUserService());
    addTearDown(provider.dispose);

    await settle();
    expect(provider.isLoading, isFalse);
    expect(provider.error, isA<AuthException>());
  });
}

class _FailingUserService extends MockUserService {
  _FailingUserService() : super(delay: Duration.zero);

  @override
  Stream<Never> watchCurrentUser() =>
      Stream.error(AuthException.fromCode('permission-denied'));
}
