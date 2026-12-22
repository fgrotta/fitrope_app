import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fitrope_app/components/course_preview_card.dart';
import 'package:fitrope_app/types/course.dart';
import 'package:fitrope_app/utils/refresh_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/counting_store.dart';
import 'helpers/simulation_users.dart';

void main() {
  late CountingStore db;
  setUp(() async {
    db = CountingStore();
    await db.collection('users').doc('u').set({
      'uid': 'u',
      'name': 'Secret',
      'lastName': 'Name',
      'isAnonymous': true,
      'courses': ['c']
    });
    await db.collection('users').doc('w').set({
      'uid': 'w',
      'name': 'Waiting',
      'lastName': 'Name',
      'waitlistCourses': ['c']
    });
  });
  Future<void> mount(WidgetTester t,
      {String uid = 'u', String role = 'User', String id = 'c'}) async {
    final date = DateTime.now().add(const Duration(days: 3));
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: CoursePreviewCard(
        currentUser: simUser(uid: uid, role: role),
        trainers: const [],
        onRefresh: () {},
        firestore: db,
        showDate: false,
        course: Course(
            id: id,
            uid: id,
            name: 'Test',
            startDate: Timestamp.fromDate(date),
            endDate: Timestamp.fromDate(date.add(const Duration(hours: 1))),
            capacity: 10,
            subscribed: 1,
            waitlist: const ['w']),
      ),
    ))));
    await t.pump();
  }

  Future<void> open(WidgetTester t) async {
    await t.tap(find.byTooltip('Vedi iscritti'));
    await t.pumpAndSettle();
  }

  Future<void> close(WidgetTester t) async {
    await t.tap(find.text('Chiudi'));
    await t.pumpAndSettle();
  }

  testWidgets(
      'members only read names on demand and see anonymous users masked',
      (t) async {
    await mount(t);
    expect(db.reads, isEmpty);
    await open(t);
    expect(find.text('(Anonimo)'), findsOneWidget);
    expect(find.textContaining('Secret'), findsNothing);
    await close(t);
    await open(t);
    expect(db.reads, ['users.courses']);
    await close(t);
    RefreshManager().notifyRefresh();
    await t.pump();
    expect(db.reads, hasLength(1));
    await open(t);
    expect(db.reads, hasLength(2));
    await close(t);
    await mount(t, uid: 'next');
    await open(t);
    expect(db.reads, hasLength(3));
    await close(t);
    await mount(t, uid: 'next', id: 'other');
    await open(t);
    expect(find.text('Nessun iscritto'), findsOneWidget);
    expect(db.reads, hasLength(4));
  });
  testWidgets('loading, failure and retry are distinct from an empty list',
      (t) async {
    final gate = Completer<void>();
    db.beforeRead = (_) => gate.future;
    await mount(t);
    await t.tap(find.byTooltip('Vedi iscritti'));
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    db.beforeRead = null;
    gate.completeError(StateError('offline'));
    await t.pumpAndSettle();
    expect(find.text('Nessun iscritto'), findsNothing);
    await t.tap(find.text('Riprova'));
    await t.pumpAndSettle();
    expect(find.text('(Anonimo)'), findsOneWidget);
    expect(db.reads, hasLength(2));
  });
  testWidgets('staff starts both reads before either completes', (t) async {
    final gate = Completer<void>();
    db.beforeRead = (_) => gate.future;
    await mount(t, role: 'Trainer');
    expect(db.reads, ['users.courses', 'users.waitlistCourses']);
    gate.complete();
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.expand_more));
    await t.pumpAndSettle();
    expect(find.textContaining('Secret'), findsOneWidget);
    expect(find.textContaining('Waiting'), findsOneWidget);
  });

  testWidgets(
      'refresh while member dialog loads never reports a false empty roster',
      (t) async {
    final gate = Completer<void>();
    db.afterRead = (_) => gate.future;
    await mount(t);
    await t.tap(find.byTooltip('Vedi iscritti'));
    await t.pump();
    expect(db.reads, ['users.courses']);
    db.afterRead = null;
    RefreshManager().notifyRefresh();
    await t.pump();
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text('Nessun iscritto'), findsNothing);
    expect(find.text('(Anonimo)'), findsOneWidget);
    await close(t);
    await open(t);
    expect(db.reads, hasLength(2));
  });
  testWidgets('an open list respects a newly enabled anonymity preference',
      (t) async {
    final ref = db.collection('users').doc('u');
    await ref.update({'isAnonymous': false});
    await mount(t);
    await open(t);
    expect(find.textContaining('Secret'), findsOneWidget);
    await ref.update({'isAnonymous': true});
    RefreshManager().notifyRefresh();
    await t.pumpAndSettle();
    expect(find.textContaining('Secret'), findsNothing);
    expect(find.text('(Anonimo)'), findsOneWidget);
  });

  testWidgets('a dialog cannot outlive the member identity that opened it',
      (t) async {
    await db.collection('users').doc('u').update({'isAnonymous': false});
    await mount(t);
    await open(t);
    expect(find.textContaining('Secret'), findsOneWidget);
    await mount(t, uid: 'next');
    await t.pumpAndSettle();
    expect(find.textContaining('Secret'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(db.reads, hasLength(1));
  });
}
