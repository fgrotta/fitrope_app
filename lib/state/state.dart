import 'package:fitrope_app/types/course.dart';
import 'package:fitrope_app/types/fitrope_user.dart';
import 'package:fitrope_app/utils/course_snapshot.dart';

class AppState {
  final bool isLoading;
  final FitropeUser? user;
  final CourseSnapshot _courses;

  List<Course> get allCourses => _courses.courses;
  CourseDays get courseDays => _courses.days;
  Map<String, Course> get coursesByUid => _courses.byUid;

  AppState(
      {required this.user,
      required this.isLoading,
      required List<Course> allCourses})
      : _courses = CourseSnapshot(allCourses);

  AppState.initialState(bool isLoading, List<Course> allCourses)
      : this(user: null, isLoading: isLoading, allCourses: allCourses);

  AppState._(this.user, this.isLoading, this._courses);

  AppState withUser(FitropeUser? value) =>
      AppState._(value, isLoading, _courses);
  AppState withLoading(bool value) => AppState._(user, value, _courses);
}
