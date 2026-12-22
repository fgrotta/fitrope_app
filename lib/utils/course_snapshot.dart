import 'package:fitrope_app/types/course.dart';
import 'package:fitrope_app/utils/italian_time.dart';

/// One immutable course snapshot and its lookup table. First UID wins, matching
/// the previous linear searches even for malformed lists with duplicate UIDs.
class CourseSnapshot {
  CourseSnapshot(List<Course> courses) : courses = List.unmodifiable(courses);

  final List<Course> courses;
  late final CourseDays days = CourseDays(courses);
  late final Map<String, Course> byUid = _index();

  Map<String, Course> _index() {
    final result = <String, Course>{};
    for (final course in courses) {
      result.putIfAbsent(course.uid, () => course);
    }
    return Map.unmodifiable(result);
  }
}

/// Civil date in the calendar. Only course timestamps need converting to Rome:
/// the picker's dates already refer to the displayed year, month and day.
int calendarDayKey(DateTime day) =>
    day.year * 10000 + day.month * 100 + day.day;

class CourseDays {
  CourseDays(List<Course> courses) {
    for (final course in courses) {
      final key = calendarDayKey(toItalianTime(course.startDate.toDate()));
      (_byDay[key] ??= []).add(course);
    }
    for (final entry in _byDay.entries) {
      entry.value.sort((a, b) => a.startDate.compareTo(b.startDate));
      _byDay[entry.key] = List.unmodifiable(entry.value);
    }
  }

  final _byDay = <int, List<Course>>{};
  late final Set<int> filledDays = Set.unmodifiable(_byDay.keys);

  List<Course> on(DateTime day) => _byDay[calendarDayKey(day)] ?? const [];
}
