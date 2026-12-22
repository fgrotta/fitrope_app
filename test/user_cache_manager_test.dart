import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:fitrope_app/api/authentication/get_users.dart';
import 'package:fitrope_app/api/authentication/get_users_with_expiring_certificates.dart';
import 'package:fitrope_app/api/authentication/get_users_with_expiring_subscriptions.dart';
import 'package:fitrope_app/utils/refresh_manager.dart';
import 'package:fitrope_app/utils/user_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    RefreshManager().clearListeners();
    invalidateAllUserCaches();
  });
  tearDown(() => RefreshManager().clearListeners());

  test('complete invalidation sends exactly one notification', () {
    var calls = 0;
    RefreshManager().addListener(() => calls++);
    invalidateAllUserCaches();
    expect(calls, 1);
    invalidateAllUserCaches(notify: false);
    expect(calls, 1);
  });

  test('standalone invalidators notify by default and can remain silent', () {
    var calls = 0;
    RefreshManager().addListener(() => calls++);
    invalidateUsersWithExpiringCertificatesCache();
    invalidateUsersWithExpiringSubscriptionsCache();
    expect(calls, 2);
    invalidateUsersWithExpiringCertificatesCache(notify: false);
    invalidateUsersWithExpiringSubscriptionsCache(notify: false);
    expect(calls, 2);
  });

  test('listeners see fresh base and derived data after complete invalidation',
      () async {
    final db = FakeFirebaseFirestore();
    final now = DateTime(2026, 12, 21);
    await db.collection('users').doc('u1').set({
      'name': 'old',
      'role': 'Trainer',
      'createdAt': Timestamp.fromDate(now),
      'tipologiaIscrizione': 'ABBONAMENTO_MENSILE',
      'fineIscrizione': Timestamp.fromDate(now.add(const Duration(days: 10))),
    });
    expect(
        await getUsersWithExpiringCertificates(firestore: db, clock: () => now),
        hasLength(1));
    expect(
        await getCountUsersWithExpiringSubscriptions(
            firestore: db, clock: () => now),
        1);
    await db.collection('users').doc('u1').update({
      'name': 'new',
      'fineIscrizione':
          Timestamp.fromDate(now.subtract(const Duration(days: 1))),
    });
    final reads = <Future<void>>[];
    var calls = 0;
    RefreshManager().addListener(() {
      calls++;
      reads.add(() async {
        expect((await getUsers(firestore: db)).single.name, 'new');
        expect((await getTrainers(firestore: db)).single.name, 'new');
        expect(
            await getUsersWithExpiringCertificates(
                firestore: db, clock: () => now),
            isEmpty);
        expect(
            await getUsersWithExpiringSubscriptions(
                firestore: db, clock: () => now),
            isEmpty);
      }());
    });
    invalidateAllUserCaches();
    await Future.wait(reads);
    expect(calls, 1);
  });
}
