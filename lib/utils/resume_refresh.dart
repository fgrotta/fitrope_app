import 'package:fitrope_app/api/courses/get_courses.dart';
import 'package:fitrope_app/types/course.dart';
import 'package:fitrope_app/utils/refresh_manager.dart';
import 'package:fitrope_app/utils/user_cache_manager.dart';

/// Invalidate silently, then notify once after the course refresh. User pages
/// must still reload when the course read fails; disposed pages do neither.
Future<void> refreshOnResume({
  Future<List<Course>> Function()? loadCourses,
  required bool Function() isMounted,
  required void Function(List<Course>) onCourses,
}) async {
  invalidateCoursesCache();
  invalidateAllUserCaches(notify: false);
  try {
    final courses = await (loadCourses ?? () => getAllCourses(force: true))();
    if (isMounted()) onCourses(courses);
  } finally {
    if (isMounted()) RefreshManager().notifyRefresh();
  }
}
