import 'package:fitrope_app/types/course.dart';
import 'package:fitrope_app/types/fitrope_user.dart';

/// Open interval, one row per enrolled client and one occurrence per course.
List<(FitropeUser, List<Course>)> coursesInWindow(
  List<FitropeUser> users,
  Map<String, Course> byUid,
  DateTime from,
  DateTime until, {
  bool descending = false,
}) {
  final rows = <(FitropeUser, List<Course>)>[];
  for (final user in users) {
    final matches = <Course>[];
    for (final id in user.courses.toSet()) {
      final course = byUid[id];
      if (course == null) continue;
      final start = course.startDate.toDate();
      if (start.isAfter(from) && start.isBefore(until)) matches.add(course);
    }
    if (matches.isEmpty) continue;
    matches.sort((a, b) => descending
        ? b.startDate.compareTo(a.startDate)
        : a.startDate.compareTo(b.startDate));
    rows.add((user, matches));
  }
  return rows;
}

/// Course metrics count sessions, while the drawers count each client only
/// once per category, in the same order as the input list.
class CourseReport {
  final clientsWithCourse = <FitropeUser>[];
  final clientsInFullCourse = <FitropeUser>[];
  final clientsByTag = <String, List<FitropeUser>>{};
  final List<MapEntry<String, int>> tagEntries;
  final int full;
  final double averageFill;

  CourseReport._(this.tagEntries, this.full, this.averageFill);

  factory CourseReport(List<Course> courses, List<FitropeUser> clients) {
    final tagById = <String, String>{};
    final fullIds = <String>{};
    final counts = <String, int>{};
    var full = 0;
    var sum = 0.0;
    for (final course in courses) {
      final tag = course.displayTag ?? course.resolvedTypeTag;
      tagById.putIfAbsent(course.uid, () => tag);
      counts[tag] = (counts[tag] ?? 0) + 1;
      if (course.subscribed >= course.capacity) {
        full++;
        fullIds.add(course.uid);
      }
      if (course.capacity > 0) sum += course.subscribed / course.capacity;
    }
    final report = CourseReport._(
      counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)),
      full,
      courses.isEmpty ? 0 : sum / courses.length,
    );
    for (final client in clients) {
      final tags = <String>{};
      var hasFull = false;
      for (final id in client.courses) {
        final tag = tagById[id];
        if (tag == null) continue;
        tags.add(tag);
        if (fullIds.contains(id)) hasFull = true;
      }
      if (tags.isNotEmpty) report.clientsWithCourse.add(client);
      if (hasFull) report.clientsInFullCourse.add(client);
      for (final tag in tags) {
        (report.clientsByTag[tag] ??= []).add(client);
      }
    }
    return report;
  }
}
