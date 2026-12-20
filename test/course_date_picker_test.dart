import 'package:flutter_test/flutter_test.dart';
import 'package:fitrope_app/utils/course_date_picker.dart';

void main() {
  group('latestSelectableCourseDate', () {
    test('estende il limite a un anno più 180 giorni', () {
      final now = DateTime(2026, 12, 21, 15, 30);

      expect(latestSelectableCourseDate(now), DateTime(2028, 6, 18));
    });

    test('calcola il limite correttamente a cavallo di un anno bisestile', () {
      final now = DateTime(2026, 8, 1);

      expect(latestSelectableCourseDate(now), DateTime(2028, 1, 28));
    });
  });
}
