import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:fitrope_app/api/courses/get_courses.dart';
import 'package:fitrope_app/pages/protected/admin_dashboard_page.dart';
import 'package:fitrope_app/types/course.dart';
import 'package:fitrope_app/types/fitrope_user.dart';
import 'package:fitrope_app/utils/refresh_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => RefreshManager().clearListeners());
  tearDown(() => RefreshManager().clearListeners());

  FitropeUser client(String name, [List<String> courses = const []]) =>
      FitropeUser(
        uid: name,
        name: name,
        lastName: 'Cliente',
        email: '$name@test.it',
        role: 'User',
        courses: courses,
        createdAt: DateTime.now(),
        fineIscrizione:
            Timestamp.fromDate(DateTime.now().add(const Duration(days: 60))),
        tipologiaIscrizione: TipologiaIscrizione.ABBONAMENTO_MENSILE,
      );
  Future<void> open(
      WidgetTester tester,
      Future<List<FitropeUser>> Function() users,
      Future<List<Course>> Function() courses,
      {void Function(String, List<FitropeUser>)? onOpen,
      DateTime Function()? clock}) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AdminDashboardPage(
      clock: clock,
      loadUsers: users,
      loadCourses: courses,
      onOpenUserList: onOpen ?? (_, __) {},
    ))));
  }

  testWidgets(
      'starts both reads immediately and waits for both in reverse order',
      (tester) async {
    final users = Completer<List<FitropeUser>>();
    final courses = Completer<List<Course>>();
    var userCalls = 0;
    var courseCalls = 0;
    List<FitropeUser>? opened;
    await open(tester, () {
      userCalls++;
      return users.future;
    }, () {
      courseCalls++;
      return courses.future;
    }, onOpen: (_, list) => opened = list);
    expect([userCalls, courseCalls], [1, 1]);
    courses.complete([]);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    users.complete([client('fresh')]);
    await tester.pump();
    expect(find.text('Dashboard analisi'), findsOneWidget);
    await tester.tap(find.text('Clienti con abbonamento attivo'));
    expect(opened!.single.name, 'fresh');
  });

  testWidgets('failure shows retry and a later attempt can succeed',
      (tester) async {
    var calls = 0;
    await open(tester, () async {
      calls++;
      if (calls == 1) throw StateError('offline');
      return [client('retry')];
    }, () async => []);
    await tester.pump();
    expect(find.textContaining('offline'), findsOneWidget);
    await tester.tap(find.text('Riprova'));
    await tester.pump();
    expect(calls, 2);
    expect(find.text('Dashboard analisi'), findsOneWidget);
  });

  for (final staleFails in [false, true]) {
    testWidgets(
        'late ${staleFails ? 'error' : 'success'} cannot overwrite a newer refresh',
        (tester) async {
      final oldUsers = Completer<List<FitropeUser>>();
      final newUsers = Completer<List<FitropeUser>>();
      var calls = 0;
      List<FitropeUser>? opened;
      await open(tester, () => calls++ == 0 ? oldUsers.future : newUsers.future,
          () async => [],
          onOpen: (_, list) => opened = list);
      RefreshManager().notifyRefresh();
      newUsers.complete([client('latest')]);
      await tester.pump();
      if (staleFails) {
        oldUsers.completeError(StateError('stale error'));
      } else {
        oldUsers.complete([client('stale')]);
      }
      await tester.pump();
      expect(find.textContaining('stale error'), findsNothing);
      await tester.tap(find.text('Clienti con abbonamento attivo'));
      expect(opened!.single.name, 'latest');
    });
  }

  testWidgets('completion after disposal is ignored and listener is removed',
      (tester) async {
    final users = Completer<List<FitropeUser>>();
    var calls = 0;
    await open(tester, () {
      calls++;
      return users.future;
    }, () async => []);
    await tester.pumpWidget(const SizedBox());
    RefreshManager().notifyRefresh();
    users.complete([]);
    await tester.pump();
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'dashboard includes the missing history without changing the calendar',
      (tester) async {
    final db = FakeFirebaseFirestore();
    var now = DateTime.now();
    DateTime clock() => now;
    final offsets = {
      'old': const Duration(days: -180, seconds: -1),
      'oldest': const Duration(days: -180),
      'previous': const Duration(days: -179),
      'boundary': const Duration(days: -150),
      'ongoing': const Duration(minutes: -30),
      'current': Duration.zero,
      'next': const Duration(seconds: 1),
    };
    for (final entry in offsets.entries) {
      final start = now.add(entry.value);
      await db.collection('courses').doc(entry.key).set({
        'name': entry.key,
        'startDate': Timestamp.fromDate(start),
        'endDate': Timestamp.fromDate(start.add(const Duration(hours: 1))),
        'capacity': 10,
        'subscribed': 2,
      });
    }
    final calendar = await getAllCourses(firestore: db, clock: clock);
    expect(calendar.map((c) => c.name),
        unorderedEquals(['ongoing', 'current', 'next']));
    final clients = [
      for (final id in offsets.keys) client(id, [id])
    ];
    List<String>? opened;
    await open(tester, () async => clients,
        () => getCoursesWithHistory(firestore: db, clock: clock), clock: clock,
        onOpen: (title, list) {
      expect(title, 'Corsi (ultimi 180 giorni) – utenti iscritti');
      opened = list.map((u) => u.name).toList();
    });
    final label = find.text('Corsi (ultimi 180 giorni)');
    await tester.pumpAndSettle();
    await tester.tap(label);
    expect(opened, ['oldest', 'previous', 'boundary', 'ongoing', 'current']);
    now = now.add(const Duration(seconds: 1));
    RefreshManager().notifyRefresh();
    await tester.pumpAndSettle();
    await tester.tap(label);
    expect(opened, ['previous', 'boundary', 'ongoing', 'current', 'next']);
    expect(await getAllCourses(firestore: db, clock: clock), same(calendar));
  });

  testWidgets(
      'course metrics and drawers preserve tag precedence and unique clients in input order',
      (tester) async {
    final now = DateTime.now();
    Course lesson(String uid, int capacity, int count,
            {String? tag, int days = 0}) =>
        Course(
          id: uid,
          uid: uid,
          name: uid,
          courseModelV2: true,
          tag: tag,
          startDate: Timestamp.fromDate(now.add(Duration(days: days))),
          endDate: Timestamp.fromDate(now.add(Duration(days: days, hours: 1))),
          capacity: capacity,
          subscribed: count,
        );
    final sessions = [
      lesson('one', 10, 10, tag: 'Yoga'),
      lesson('two', 10, 5, tag: 'Yoga'),
      lesson('three', 0, 0),
      lesson('later', 10, 10, tag: 'Pilates', days: 1),
      lesson('laterYoga', 10, 10, tag: 'Yoga', days: 1),
      lesson('old', 1, 1, tag: 'Tabata', days: -181),
    ];
    final users = [
      client('Z', ['two', 'two', 'one', 'missing']),
      client('A', ['two']),
      client('B', ['three']),
      client('Skip', ['old', 'missing', 'later', 'laterYoga']),
    ];
    List<String>? opened;
    await open(tester, () async => users, () async => sessions,
        onOpen: (_, list) => opened = list.map((u) => u.name).toList());
    await tester.pumpAndSettle();
    expect(find.text('Pilates'), findsNothing);
    expect(find.text('50.0%'), findsOneWidget);
    expect(find.text('Tabata'), findsNothing);
    for (final entry in {
      'Corsi (ultimi 180 giorni)': ['Z', 'A', 'B'],
      'Corsi al completo': ['Z', 'B'],
      'Yoga': ['Z', 'A']
    }.entries) {
      final label = find.text(entry.key);
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(label);
      expect(opened, entry.value);
    }
  });
}
