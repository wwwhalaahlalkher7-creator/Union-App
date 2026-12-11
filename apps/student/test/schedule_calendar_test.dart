import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/data/models/schedule_item.dart';
import 'package:leo_association/features/schedule/schedule_calendar.dart';

void main() {
  group('ScheduleCalendar', () {
    test('weekly strip always starts Sunday and ends Saturday', () {
      final dates = ScheduleCalendar.week(DateTime(2026, 12, 9)); // Wednesday

      expect(dates, hasLength(7));
      expect(dates.first, DateTime(2026, 12, 6));
      expect(dates.last, DateTime(2026, 12, 12));
      expect(dates.map((date) => date.weekday % 7), [0, 1, 2, 3, 4, 5, 6]);
    });

    test('month grid is six continuous Sunday-first weeks', () {
      final dates = ScheduleCalendar.monthGrid(DateTime(2026, 12, 15));

      expect(dates, hasLength(42));
      expect(dates.first.weekday, DateTime.sunday);
      expect(dates.last.weekday, DateTime.saturday);
      for (var index = 1; index < dates.length; index++) {
        expect(dates[index].difference(dates[index - 1]), const Duration(days: 1));
      }
    });

    test('month navigation preserves the selected day and clamps short months', () {
      expect(
        ScheduleCalendar.moveMonth(DateTime(2024, 1, 31), 1),
        DateTime(2024, 2, 29),
      );
      expect(
        ScheduleCalendar.moveMonth(DateTime(2026, 3, 31), -1),
        DateTime(2026, 2, 28),
      );
    });

    test('API weekday values map to the expected calendar dates', () {
      const sundayLecture = ScheduleItem(
        id: 'sun',
        departmentId: 'dept',
        semesterId: 'semester',
        dayOfWeek: 0,
        startTime: '09:00',
        endTime: '10:00',
        subjectName: 'Sunday class',
      );
      const saturdayLecture = ScheduleItem(
        id: 'sat',
        departmentId: 'dept',
        semesterId: 'semester',
        dayOfWeek: 6,
        startTime: '10:00',
        endTime: '11:00',
        subjectName: 'Saturday class',
      );

      expect(ScheduleCalendar.hasLectures(DateTime(2026, 12, 13), [sundayLecture]), isTrue);
      expect(ScheduleCalendar.hasLectures(DateTime(2026, 12, 12), [saturdayLecture]), isTrue);
      expect(ScheduleCalendar.hasLectures(DateTime(2026, 12, 12), [sundayLecture]), isFalse);
    });

    test('selected-date lectures are sorted by clock time numerically', () {
      const nine = ScheduleItem(
        id: 'nine', departmentId: 'd', semesterId: 's', dayOfWeek: 1,
        startTime: '09:00', endTime: '10:00', subjectName: 'Nine',
      );
      const ten = ScheduleItem(
        id: 'ten', departmentId: 'd', semesterId: 's', dayOfWeek: 1,
        startTime: '10:00', endTime: '11:00', subjectName: 'Ten',
      );
      const invalid = ScheduleItem(
        id: 'invalid', departmentId: 'd', semesterId: 's', dayOfWeek: 2,
        startTime: 'bad', endTime: 'bad', subjectName: 'Other day',
      );

      final result = ScheduleCalendar.lecturesForDate(DateTime(2026, 12, 7), [ten, invalid, nine]);
      expect(result.map((item) => item.id), ['nine', 'ten']);
    });

    test('12-hour clock formats midnight, noon and invalid values safely', () {
      expect(
        ScheduleCalendar.formatTime('00:05', amLabel: 'AM', pmLabel: 'PM'),
        '12:05 AM',
      );
      expect(
        ScheduleCalendar.formatTime('12:30', amLabel: 'AM', pmLabel: 'PM'),
        '12:30 PM',
      );
      expect(
        ScheduleCalendar.formatTime('15:07', amLabel: 'AM', pmLabel: 'PM'),
        '3:07 PM',
      );
      expect(
        ScheduleCalendar.formatTime('bad', amLabel: 'AM', pmLabel: 'PM'),
        'bad',
      );
    });
  });
}
