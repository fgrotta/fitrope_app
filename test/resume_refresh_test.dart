import 'dart:async';
import 'package:fitrope_app/types/course.dart';
import 'package:fitrope_app/utils/refresh_manager.dart';
import 'package:fitrope_app/utils/resume_refresh.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => RefreshManager().clearListeners());
  tearDown(() => RefreshManager().clearListeners());

  test('resume publishes courses before notifying exactly once', () async {
    final pending = Completer<List<Course>>();
    final events = <String>[];
    RefreshManager().addListener(() => events.add('notify'));
    final refresh = refreshOnResume(
        loadCourses: () => pending.future,
        isMounted: () => true,
        onCourses: (_) => events.add('courses'));
    expect(events, isEmpty);
    pending.complete([]);
    await refresh;
    expect(events, ['courses', 'notify']);
  });

  test('course failure still notifies user pages and propagates the error',
      () async {
    var notifications = 0;
    RefreshManager().addListener(() => notifications++);
    await expectLater(
        refreshOnResume(
            loadCourses: () async => throw StateError('offline'),
            isMounted: () => true,
            onCourses: (_) => fail('no data to publish')),
        throwsStateError);
    expect(notifications, 1);
  });

  test('completion after disposal neither publishes nor notifies', () async {
    final pending = Completer<List<Course>>();
    var mounted = true;
    RefreshManager().addListener(() => fail('disposed'));
    final refresh = refreshOnResume(
        loadCourses: () => pending.future,
        isMounted: () => mounted,
        onCourses: (_) => fail('disposed'));
    mounted = false;
    pending.complete([]);
    await refresh;
  });
}
