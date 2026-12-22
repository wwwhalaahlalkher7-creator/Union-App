import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/core/widgets/home_widget_sync.dart';
import 'package:leo_association/data/models/schedule_item.dart';

void main() {
  ScheduleItem lecture({
    required int day,
    required String start,
    required String end,
    String name = 'Engineering Mechanics',
    String? room,
  }) => ScheduleItem(
        id: '$day-$start',
        departmentId: 'civil',
        semesterId: 'semester-1',
        dayOfWeek: day,
        startTime: start,
        endTime: end,
        subjectName: name,
        room: room,
      );

  HomeWidgetSnapshot build(List<ScheduleItem> items, DateTime now) =>
      HomeWidgetSync.buildSnapshot(
        items: items,
        now: now,
        locale: 'en',
        nextLectureLabel: 'Next lecture',
        todayLabel: 'Today',
        tomorrowLabel: 'Tomorrow',
        inProgressLabel: 'In progress',
        upcomingLabel: 'Upcoming',
        noLecturesLabel: 'No upcoming lectures',
        roomLabel: 'Room',
        openScheduleLabel: 'Open schedule',
        amLabel: 'AM',
        pmLabel: 'PM',
        accentColor: 0xFFE78100,
      );

  group('HomeWidgetSync.buildSnapshot', () {
    test('shows an ongoing lecture before later lectures', () {
      final result = build(
        [
          lecture(day: 1, start: '09:00', end: '10:00', room: 'A12'),
          lecture(day: 1, start: '11:00', end: '12:00', name: 'Surveying'),
        ],
        DateTime(2026, 12, 21, 9, 30), // Monday
      );

      expect(result.title, 'Engineering Mechanics');
      expect(result.status, 'In progress');
      expect(result.subtitle, contains('Today'));
      expect(result.subtitle, contains('9:00 AM'));
      expect(result.detail, 'Room A12');
    });

    test('finds the next scheduled day after today has ended', () {
      final result = build(
        [lecture(day: 2, start: '08:30', end: '10:00', name: 'Surveying')],
        DateTime(2026, 12, 21, 17, 0), // Monday
      );

      expect(result.title, 'Surveying');
      expect(result.subtitle, startsWith('Tomorrow'));
      expect(result.status, 'Upcoming');
    });

    test('does not expose an old lecture when the timetable is empty', () {
      final result = build([], DateTime(2026, 12, 21, 17, 0));
      expect(result.title, 'No upcoming lectures');
      expect(result.subtitle, isEmpty);
      expect(result.detail, isEmpty);
    });

    test('falls through to next week when the only weekly lecture has passed', () {
      final result = build(
        [lecture(day: 1, start: '09:00', end: '10:00')],
        DateTime(2026, 12, 21, 17, 0), // Monday, after the lecture
      );

      expect(result.subtitle, contains('Monday'));
      expect(result.subtitle, contains('28/12'));
      expect(result.status, 'Upcoming');
    });
  });
}
