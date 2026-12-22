import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fitrope_app/state/actions.dart';
import 'package:fitrope_app/state/reducers.dart';
import 'package:fitrope_app/state/state.dart';
import 'package:fitrope_app/types/course.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Course course(String uid, String name) => Course(
        uid: uid,
        id: uid,
        name: name,
        capacity: 10,
        subscribed: 0,
        startDate: Timestamp.fromDate(DateTime(2027, 1, 1)),
        endDate: Timestamp.fromDate(DateTime(2027, 1, 1, 1)),
      );
  test('index follows snapshot replacement and removes absent courses', () {
    var state = AppState.initialState(false, [course('old', 'old')]);
    final replacement = course('new', 'new');
    state = appReducer(state, SetAllCoursesAction([replacement]));
    expect(state.coursesByUid['old'], isNull);
    expect(state.coursesByUid['new'], same(replacement));
    expect(state.coursesByUid['missing'], isNull);
    state = appReducer(state, SetAllCoursesAction([]));
    expect(state.coursesByUid, isEmpty);
  });
  test('duplicate uid resolves to first occurrence', () {
    final first = course('same', 'first');
    final state =
        AppState.initialState(false, [first, course('same', 'second')]);
    expect(state.coursesByUid['same'], same(first));
  });
  test('session/loading changes reuse index; a new snapshot rebuilds it', () {
    var state = AppState.initialState(false, [course('a', 'a')]);
    final index = state.coursesByUid;
    for (final action in [
      StartLoadingAction(),
      FinishLoadingAction(),
      SetUserAction(null)
    ]) {
      state = appReducer(state, action);
      expect(state.coursesByUid, same(index));
    }
    state = appReducer(state, SetAllCoursesAction([course('a', 'updated')]));
    expect(state.coursesByUid, isNot(same(index)));
    expect(state.coursesByUid['a']!.name, 'updated');
  });
  test('snapshot cannot drift when caller changes its source list', () {
    final source = [course('a', 'a')];
    final state = AppState.initialState(false, source);
    source.clear();
    expect(state.allCourses, hasLength(1));
    expect(state.coursesByUid, hasLength(1));
    expect(() => state.allCourses.clear(), throwsUnsupportedError);
    expect(() => state.coursesByUid.clear(), throwsUnsupportedError);
  });
}
