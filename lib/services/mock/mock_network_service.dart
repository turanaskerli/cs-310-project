import 'dart:async';

import '../network_service.dart';

/// A [NetworkService] whose connection a test turns on and off with
/// [setOnline]. Starts online.
class MockNetworkService implements NetworkService {
  bool _online;
  final _changes = StreamController<bool>.broadcast();

  MockNetworkService({bool online = true}) : _online = online;

  void setOnline(bool online) {
    _online = online;
    _changes.add(online);
  }

  @override
  Stream<bool> watchOnline() async* {
    yield _online;
    yield* _changes.stream;
  }
}
