import 'package:fitrope_app/api/authentication/get_users_with_expiring_certificates.dart';
import 'package:fitrope_app/api/authentication/get_users_with_expiring_subscriptions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:fitrope_app/api/authentication/get_users.dart';
import 'package:fitrope_app/api/courses/get_courses.dart';
import 'package:flutter_test/flutter_test.dart';

// These APIs build exactly one collection query per uncached load. Count query
// construction separately from fixture writes to verify the startup call graph.
class _CountingFirestore extends FakeFirebaseFirestore {
  final queries = <String, int>{};
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    queries.update(path, (previous) => previous + 1, ifAbsent: () => 1);
    return super.collection(path);
  }
}

void main() {
  late FakeFirebaseFirestore db;
  late DateTime now;
  setUp(() {
    db = FakeFirebaseFirestore();
    now = DateTime(2026, 12, 21);
    invalidateUsersCache();
    invalidateCoursesCache();
  });

  Future<void> user(FakeFirebaseFirestore source, String name) =>
      source.collection('users').doc('u1').set({
        'name': name,
        'role': 'Trainer',
        'createdAt': Timestamp.fromDate(now),
      });
  Future<void> course(String name) => db.collection('courses').doc('c1').set({
        'name': name,
        'uid': 'stale-id',
        'startDate': Timestamp.fromDate(now.add(const Duration(days: 1))),
        'endDate':
            Timestamp.fromDate(now.add(const Duration(days: 1, hours: 1))),
        'capacity': 10,
        'subscribed': 0,
      });

  test('users and trainers share pending reads, then expire after five minutes',
      () async {
    await user(db, 'old');
    final pending = await Future.wait([
      getUsers(firestore: db, clock: () => now),
      getUsers(firestore: db, clock: () => now)
    ]);
    expect(identical(pending[0], pending[1]), isTrue);
    expect((await getTrainers(firestore: db, clock: () => now)).single.name,
        'old');
    await user(db, 'new');
    now = now.add(const Duration(minutes: 4));
    expect(
        (await getUsers(firestore: db, clock: () => now)).single.name, 'old');
    now = now.add(const Duration(minutes: 1));
    expect((await getTrainers(firestore: db, clock: () => now)).single.name,
        'new');
  });

  test('injected Firestore instances have isolated caches', () async {
    final other = FakeFirebaseFirestore();
    await user(db, 'first');
    await user(other, 'second');
    expect((await getUsers(firestore: db)).single.name, 'first');
    expect((await getUsers(firestore: other)).single.name, 'second');
  });

  test('course cache shares pending reads, expires, and force bypasses it',
      () async {
    await course('old');
    final results = await Future.wait([
      getAllCourses(firestore: db, clock: () => now),
      getAllCourses(firestore: db, clock: () => now)
    ]);
    expect(identical(results[0], results[1]), isTrue);
    expect(results.first.single.uid, 'c1');
    await course('new');
    expect((await getAllCourses(firestore: db, clock: () => now)).single.name,
        'old');
    expect(
        (await getAllCourses(firestore: db, clock: () => now, force: true))
            .single
            .name,
        'new');
    await course('latest');
    now = now.add(const Duration(minutes: 1));
    expect((await getAllCourses(firestore: db, clock: () => now)).single.name,
        'latest');
    await course('invalidated');
    invalidateCoursesCache();
    expect((await getAllCourses(firestore: db, clock: () => now)).single.name,
        'invalidated');
  });

  test('course query preserves 150-day cutoff and skips malformed records',
      () async {
    await course('valid');
    await db.collection('courses').doc('old').set({
      'startDate': Timestamp.fromDate(now.subtract(const Duration(days: 151)))
    });
    await db
        .collection('courses')
        .doc('broken')
        .set({'startDate': Timestamp.fromDate(now), 'capacity': 'wrong'});
    expect(
        (await getAllCourses(firestore: db, clock: () => now))
            .map((c) => c.uid),
        ['c1']);
  });
  test('dashboard reads the additional history once per calendar snapshot',
      () async {
    final source = _CountingFirestore();
    final initial = now;
    Future<void> add(String name, Duration age) {
      final start = initial.subtract(age);
      return source.collection('courses').doc(name).set({
        'name': name,
        'startDate': Timestamp.fromDate(start),
        'endDate': Timestamp.fromDate(start.add(const Duration(hours: 1))),
        'capacity': 10,
        'subscribed': 2,
      });
    }

    await add('too old', const Duration(days: 180, seconds: 1));
    await add('oldest', const Duration(days: 180));
    await add('boundary', const Duration(days: 150));
    await add('recent', const Duration(days: 150, seconds: -1));
    source.queries.clear();
    final calendar = await getAllCourses(firestore: source, clock: () => now);
    expect(calendar.single.uid, 'recent');
    expect(source.queries['courses'], 1);
    Future<List<String>> dashboard() async =>
        (await getCoursesWithHistory(firestore: source, clock: () => now))
            .map((c) => c.uid)
            .toList();
    for (final ids in await Future.wait([dashboard(), dashboard()])) {
      expect(ids, unorderedEquals(['oldest', 'boundary', 'recent']));
    }
    now = now.add(const Duration(seconds: 30));
    final pending = dashboard();
    expect(source.queries['courses'], 2);
    now = now.add(const Duration(seconds: 30));
    final refreshed = dashboard();
    expect(await pending, unorderedEquals(['oldest', 'boundary', 'recent']));
    expect(await refreshed, unorderedEquals(['boundary', 'recent']));
    expect(source.queries['courses'], 4);
    await getAllCourses(firestore: source, clock: () => now, force: true);
    await dashboard();
    expect(source.queries['courses'], 6);
    invalidateCoursesCache();
    await dashboard();
    expect(source.queries['courses'], 8);
  });

  test('cold Home admin loaders share one users query; calendar shares courses',
      () async {
    final source = _CountingFirestore();
    await user(source, 'Trainer');
    source.queries.clear();
    await Future.wait([
      getTrainers(firestore: source),
      getUsersWithExpiringCertificates(firestore: source),
      getUsersWithExpiringSubscriptions(firestore: source),
      getUsers(firestore: source), // trial lessons
      getUsers(firestore: source), // missing regulations
    ]);
    expect(source.queries['users'], 1);
    await Future.wait(
        List.generate(3, (_) => getAllCourses(firestore: source)));
    expect(source.queries['courses'], 1);
  });
}
