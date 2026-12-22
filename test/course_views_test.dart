import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:async';
import 'package:fitrope_app/api/courses/get_courses.dart';
import 'package:fitrope_app/components/course_card.dart';
import 'package:fitrope_app/types/fitrope_user.dart';
import 'package:fitrope_app/utils/italian_time.dart';
import 'package:fitrope_app/utils/resume_refresh.dart';
import 'helpers/counting_store.dart';
import 'package:fitrope_app/components/calendar.dart';
import 'package:fitrope_app/components/course_agenda_row.dart';
import 'package:fitrope_app/components/course_filter_bar.dart';
import 'package:fitrope_app/pages/protected/calendar_page.dart';
import 'package:fitrope_app/pages/protected/home_page.dart';
import 'package:fitrope_app/state/actions.dart';
import 'package:fitrope_app/state/store.dart';
import 'package:fitrope_app/utils/user_cache_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_redux/flutter_redux.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'helpers/simulation_users.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it_IT'));
  late CountingStore db;
  setUp(() {
    db = CountingStore();
    store.dispatch(SetUserAction(simUser(uid: 'a', role: 'Admin')));
  });
  tearDown(() {
    store.dispatch(SetUserAction(null));
    store.dispatch(SetAllCoursesAction([]));
  });
  Future<void> put(String id, DateTime start, {String tag = 'Open'}) =>
      db.collection('courses').doc(id).set({
        'name': id,
        'startDate': Timestamp.fromDate(start),
        'endDate': Timestamp.fromDate(start.add(const Duration(hours: 1))),
        'capacity': 10,
        'subscribed': 1,
        'tags': [tag],
      });
  Future<void> mount(WidgetTester t, Widget page) async {
    t.view.physicalSize = const Size(1440, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(StoreProvider(
        store: store, child: MaterialApp(home: Scaffold(body: page))));
    await t.pumpAndSettle();
  }

  testWidgets(
      'calendar groups by Rome day across DST and month, orders and keeps filters',
      (t) async {
    final year = DateTime.now().year + 1;
    final march = DateTime.utc(year, 3, 31);
    final sunday = march.subtract(Duration(days: march.weekday % 7));
    await put('late', sunday.add(const Duration(hours: 1, minutes: 30)));
    await put('early', sunday.subtract(const Duration(minutes: 30)));
    await put('pt', sunday.add(const Duration(hours: 4)),
        tag: 'Personal Trainer');
    await put('april', march.add(const Duration(hours: 22, minutes: 15)));
    await mount(t, CalendarPage(firestore: db));
    Calendar calendar() => t.widget<Calendar>(find.byType(Calendar));
    CourseFilterBar filters() =>
        t.widget<CourseFilterBar>(find.byType(CourseFilterBar));
    calendar().onDateChanged(sunday);
    await t.pumpAndSettle();
    expect(
        t
            .widgetList<CourseAgendaRow>(find.byType(CourseAgendaRow))
            .map((r) => r.course.uid),
        ['early', 'late', 'pt']);
    final markers = calendar().filledDays;
    filters().onToggleType('Open');
    await t.pumpAndSettle();
    expect(find.byType(CourseAgendaRow), findsNWidgets(2));
    calendar().onDateChanged(DateTime(year, 4, 1));
    await t.pumpAndSettle();
    expect(filters().selectedTypes, {'Open'});
    expect(filters().courses.single.uid, 'april');
    expect(calendar().filledDays, same(markers));
    expect(markers, {year * 10000 + 300 + sunday.day, year * 10000 + 401});
    await t.tap(find.text('Vista settimana'));
    await t.pumpAndSettle();
    expect(filters().courses.single.uid, 'april');
    await t.tap(find.text('Vista mese'));
    await t.pumpAndSettle();
    expect(calendar().filledDays, same(markers));
  });

  testWidgets(
      'calendar publishes one snapshot on refresh and removes deleted days',
      (t) async {
    await put('old', DateTime.now());
    await mount(t, CalendarPage(firestore: db));
    await db.collection('courses').doc('old').delete();
    var updates = 0;
    final sub = store.onChange.listen((_) {
      updates++;
    });
    addTearDown(sub.cancel);
    final dynamic page = t.state(find.byType(CalendarPage));
    await page.updateCourses();
    await t.pumpAndSettle();
    expect(store.state.allCourses, isEmpty);
    expect(t.widget<Calendar>(find.byType(Calendar)).filledDays, isEmpty);
    expect(updates, 1);
  });

  testWidgets(
      'trial sections have strict bounds, deduplicate enrolments and skip collapsed builds',
      (t) async {
    final now = DateTime.now().toUtc();
    for (final d in [-15, -12, -1, 0, 1, 6, 7]) {
      await put('lesson$d', now.add(Duration(days: d)));
    }
    final ref = db.collection('users').doc('u');
    await ref.set({
      'name': 'Ada',
      'lastName': 'Test',
      'role': 'User',
      'tipologiaIscrizione': 'ABBONAMENTO_PROVA',
      'regolamentoAccettatoIl': Timestamp.fromDate(now),
      'courses': [
        'missing',
        'lesson6',
        'lesson1',
        'lesson1',
        'lesson7',
        'lesson0',
        'lesson-15',
        'lesson-12',
        'lesson-1'
      ]
    });
    int clockReads = 0;
    await mount(
        t,
        HomePage(
            firestore: db,
            clock: () {
              clockReads++;
              return now;
            }));
    Iterable<String?> labels() =>
        t.widgetList<Text>(find.textContaining('lesson')).map((w) => w.data);
    expect(labels(), ['lesson1', 'lesson6', 'lesson-1', 'lesson-12']);
    await t.tap(find.text('Regolamento'));
    await t.pumpAndSettle();
    clockReads = 0;
    await t.tap(find.text('Lezioni di prova'));
    await t.pumpAndSettle();
    expect(labels(), isEmpty);
    expect(clockReads, 0);
    await ref.update({
      'courses': ['lesson6'],
      'regolamentoAccettatoIl': null
    });
    invalidateAllUserCaches();
    await t.pumpAndSettle();
    expect(clockReads, 0);
    await t.tap(find.text('Lezioni di prova'));
    await t.pumpAndSettle();
    expect(labels(), ['lesson6']);
    await t.tap(find.text('Regolamento'));
    await t.pumpAndSettle();
    expect(labels(), ['lesson6', 'lesson6']);
  });

  testWidgets('a late calendar read cannot restore a removed course',
      (t) async {
    await put('removed', DateTime.now());
    final gate = Completer<void>();
    db.afterRead = (label) async {
      if (label == 'courses.startDate') await gate.future;
    };
    await mount(t, CalendarPage(firestore: db));
    expect(db.reads, contains('courses.startDate'));
    db.afterRead = null;
    await db.collection('courses').doc('removed').delete();
    final dynamic page = t.state(find.byType(CalendarPage));
    await page.updateCourses();
    await t.pumpAndSettle();
    expect(store.state.allCourses, isEmpty);
    gate.complete();
    await t.pumpAndSettle();
    expect(store.state.allCourses, isEmpty);
    expect(t.widget<Calendar>(find.byType(Calendar)).filledDays, isEmpty);
  });

  testWidgets(
      'calendar follows same-user enrolment changes without a new query',
      (t) async {
    final date = DateTime.now().add(const Duration(days: 3));
    await put('lesson', date);
    store.dispatch(SetUserAction(simUser(uid: 'member', role: 'User')));
    await mount(t, CalendarPage(firestore: db));
    t
        .widget<Calendar>(find.byType(Calendar))
        .onDateChanged(toItalianTime(date));
    await t.pumpAndSettle();
    CourseState state() =>
        t.widget<CourseAgendaRow>(find.byType(CourseAgendaRow)).courseState;
    expect(state(), CourseState.EXPIRED);
    store.dispatch(SetUserAction(FitropeUser.fromJson({
      'uid': 'member',
      'name': 'Mario',
      'lastName': 'Rossi',
      'role': 'User',
      'courses': ['lesson']
    })));
    await t.pumpAndSettle();
    expect(state(), CourseState.SUBSCRIBED);
    expect(db.reads.where((e) => e == 'courses.startDate'), hasLength(1));
    store.dispatch(SetUserAction(simUser(uid: 'other', role: 'Admin')));
    await t.pumpAndSettle();
    expect(find.text('Crea nuovo corso'), findsNothing);
  });

  testWidgets('admin trial list follows the course snapshot on resume',
      (t) async {
    final date = DateTime.now().add(const Duration(days: 2));
    await put('old lesson', date);
    await db.collection('users').doc('u').set({
      'name': 'Ada',
      'lastName': 'Test',
      'role': 'User',
      'tipologiaIscrizione': 'ABBONAMENTO_PROVA',
      'regolamentoAccettatoIl': Timestamp.now(),
      'courses': ['old lesson', 'new lesson']
    });
    await mount(t, HomePage(firestore: db));
    expect(find.text('old lesson'), findsOneWidget);
    await db.collection('courses').doc('old lesson').delete();
    await put('new lesson', date);
    await refreshOnResume(
        isMounted: () => true,
        loadCourses: () => getAllCourses(firestore: db, force: true),
        onCourses: (rows) => store.dispatch(SetAllCoursesAction(rows)));
    await t.pumpAndSettle();
    expect(find.text('old lesson'), findsNothing);
    expect(find.text('new lesson'), findsOneWidget);
    expect(db.reads.where((e) => e == 'courses.startDate'), hasLength(2));
  });
}
