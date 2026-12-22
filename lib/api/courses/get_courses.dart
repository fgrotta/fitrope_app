import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fitrope_app/types/course.dart';
import 'package:fitrope_app/utils/async_read_cache.dart';

const dashboardCoursePeriod = Duration(days: 180);
const _calendarPeriod = Duration(days: 150);
const _cacheDuration = Duration(minutes: 1);

Expando<_CourseCache> _courseCaches = Expando();

class _CourseCache {
  _CourseCache(this.db, this.clock)
      : recent = AsyncReadCache(_cacheDuration, clock: clock),
        history = AsyncReadCache(_cacheDuration, clock: clock);

  final FirebaseFirestore db;
  final DateTime Function() clock;
  final AsyncReadCache<List<Course>> recent;
  final AsyncReadCache<List<Course>> history;
  late DateTime _asOf;

  Future<List<Course>> calendar({bool force = false}) {
    return recent.read(() {
      _asOf = clock();
      history.invalidate();
      return _readCourses(db.collection('courses').where('startDate',
          isGreaterThan: Timestamp.fromDate(_asOf.subtract(_calendarPeriod))));
    }, force: force);
  }

  // La dashboard riusa la lettura del calendario. La query aggiuntiva termina
  // esattamente sul limite escluso dal calendario, anche a cache calda.
  Future<List<Course>> withHistory() async {
    // Avvia entrambe le letture prima del primo await, così un refresh non
    // può spostare il limite fra le due query.
    final calendarCourses = calendar();
    final older = history.read(() => _readCourses(db
        .collection('courses')
        .where('startDate',
            isGreaterThanOrEqualTo:
                Timestamp.fromDate(_asOf.subtract(dashboardCoursePeriod)))
        .where('startDate',
            isLessThanOrEqualTo:
                Timestamp.fromDate(_asOf.subtract(_calendarPeriod)))));
    final results = await Future.wait([older, calendarCourses]);
    return [...results.first, ...results.last];
  }
}

_CourseCache _cacheFor(
    FirebaseFirestore? firestore, DateTime Function()? clock) {
  final db = firestore ?? FirebaseFirestore.instance;
  return _courseCaches[db] ??= _CourseCache(db, clock ?? DateTime.now);
}

Future<List<Course>> getAllCourses({
  bool force = false,
  FirebaseFirestore? firestore,
  DateTime Function()? clock,
}) =>
    _cacheFor(firestore, clock).calendar(force: force);

Future<List<Course>> getCoursesWithHistory({
  FirebaseFirestore? firestore,
  DateTime Function()? clock,
}) =>
    _cacheFor(firestore, clock).withHistory();

Future<List<Course>> _readCourses(Query<Map<String, dynamic>> query) async {
  final snapshot = await query.get();
  final courses = <Course>[];
  for (final doc in snapshot.docs) {
    try {
      // L'id del documento è la fonte canonica anche per i documenti legacy.
      courses
          .add(Course.fromJson({...doc.data(), 'id': doc.id, 'uid': doc.id}));
    } catch (error) {
      // Un record malformato non deve rendere inutilizzabile il calendario.
      // ignore: avoid_print
      print('Corso ${doc.id} non deserializzabile, saltato: $error');
    }
  }
  return courses;
}

bool isCurrentCourseRead(List<Course> courses,
        {FirebaseFirestore? firestore}) =>
    _courseCaches[firestore ?? FirebaseFirestore.instance]
        ?.recent
        .isCurrent(courses) ??
    false;

void invalidateCoursesCache() {
  _courseCaches = Expando();
}
