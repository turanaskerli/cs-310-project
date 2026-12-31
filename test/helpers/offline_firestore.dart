import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Data = Map<String, dynamic>;

/// Apply sets locally, but hold the server acknowledgement until reconnect.
class OfflineFirestore extends Fake implements FirebaseFirestore {
  OfflineFirestore(this.local, this.path);
  final FirebaseFirestore local;
  final String path;
  final reconnect = Completer<void>();
  bool pending = false;

  @override
  CollectionReference<Map<String, dynamic>> collection(String name) {
    final ref = local.collection(name);
    return name == path ? _Collection(ref, this) : ref;
  }
}

// Test-only proxy that delegates queries to fake_cloud_firestore.
// ignore: subtype_of_sealed_class
class _Collection extends Fake implements CollectionReference<_Data> {
  _Collection(this.ref, this.db);
  final CollectionReference<_Data> ref;
  final OfflineFirestore db;

  @override
  DocumentReference<_Data> doc([String? id]) => _Document(ref.doc(id), db);

  @override
  Query<_Data> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) => ref.where(field, isEqualTo: isEqualTo);
}

// Test-only proxy that holds the acknowledgement after a local set.
// ignore: subtype_of_sealed_class
class _Document extends Fake implements DocumentReference<_Data> {
  _Document(this.ref, this.db);
  final DocumentReference<_Data> ref;
  final OfflineFirestore db;

  @override
  Future<void> set(_Data data, [SetOptions? options]) async {
    db.pending = true;
    await ref.set(data, options);
    await db.reconnect.future;
  }

  @override
  Future<DocumentSnapshot<_Data>> get([GetOptions? options]) =>
      ref.get(options);
}
