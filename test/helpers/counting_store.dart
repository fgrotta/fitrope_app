import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

typedef _Data = Map<String, dynamic>;

/// Counts completed documents and started reads, including filtered queries.
class CountingStore extends FakeFirebaseFirestore {
  final reads = <String>[];
  int documents = 0;
  Future<void> Function(String)? beforeRead;
  Future<void> Function(String)? afterRead;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection(this, path, super.collection(path));
}

// Test-only adapter, like MockCollectionReference in fake_cloud_firestore.
// ignore: subtype_of_sealed_class
class _Collection implements CollectionReference<_Data> {
  _Collection(this.store, this.label, this.query);
  final CountingStore store;
  final String label;
  final Query<_Data> query;

  @override
  Future<QuerySnapshot<_Data>> get([GetOptions? options]) async {
    store.reads.add(label);
    await store.beforeRead?.call(label);
    final snapshot = await query.get(options);
    store.documents += snapshot.size;
    await store.afterRead?.call(label);
    return snapshot;
  }

  @override
  DocumentReference<_Data> doc([String? path]) =>
      (query as CollectionReference<_Data>).doc(path);

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #where) {
      final result = Function.apply(query.where, invocation.positionalArguments,
          invocation.namedArguments) as Query<_Data>;
      return _Collection(
          store, '$label.${invocation.positionalArguments.first}', result);
    }
    return super.noSuchMethod(invocation);
  }
}
