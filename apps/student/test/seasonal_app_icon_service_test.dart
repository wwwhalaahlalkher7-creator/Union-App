import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/core/app_icons/seasonal_app_icon_service.dart';

void main() {
  group('SeasonalAppIconService', () {
    test('selects Sudan Independence Day on 19 December', () {
      expect(
        SeasonalAppIconService.iconForDate(DateTime(2026, 12, 19)),
        'independence',
      );
      expect(
        SeasonalAppIconService.iconForDate(DateTime(2026, 12, 18)),
        isNot('independence'),
      );
    });

    test('selects Ramadan using the offline Hijri calendar', () {
      expect(
        SeasonalAppIconService.iconForDate(DateTime(2027, 2, 7)),
        'ramadan',
      );
    });

    test('selects Eid al-Fitr', () {
      expect(
        SeasonalAppIconService.iconForDate(DateTime(2027, 3, 9)),
        'eid_fitr',
      );
    });

    test('selects Eid al-Adha', () {
      expect(
        SeasonalAppIconService.iconForDate(DateTime(2027, 5, 16)),
        'eid_adha',
      );
    });

    test('does not create an academic-year or start-of-term icon', () {
      expect(
        SeasonalAppIconService.iconForDate(DateTime(2027, 9, 1)),
        isNull,
      );
    });

    test('returns to the default icon outside seasonal windows', () {
      expect(
        SeasonalAppIconService.iconForDate(DateTime(2027, 1, 15)),
        isNull,
      );
    });
  });
}
