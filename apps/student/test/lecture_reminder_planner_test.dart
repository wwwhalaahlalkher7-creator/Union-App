import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:leo_association/core/notifications/lecture_reminder_planner.dart';

void main() {
  late tz.Location khartoum;

  setUpAll(() {
    tzdata.initializeTimeZones();
    khartoum = tz.getLocation('Africa/Khartoum');
  });

  group('LectureReminderPlanner', () {
    test('schedules ten minutes before the next lecture', () {
      final now = tz.TZDateTime(khartoum, 2026, 12, 7, 8, 0); // Monday
      final reminder = LectureReminderPlanner.nextReminder(
        location: khartoum,
        now: now,
        apiWeekday: DateTime.monday,
        startTime: '09:30',
      );
      expect(reminder, tz.TZDateTime(khartoum, 2026, 12, 7, 9, 20));
    });

    test('maps API Sunday zero to timezone Sunday', () {
      final now = tz.TZDateTime(khartoum, 2026, 12, 7, 8, 0); // Monday
      final reminder = LectureReminderPlanner.nextReminder(
        location: khartoum,
        now: now,
        apiWeekday: 0,
        startTime: '10:00',
      );
      expect(reminder, tz.TZDateTime(khartoum, 2026, 12, 13, 9, 50));
    });

    test('moves a past reminder to the next weekly occurrence', () {
      final now = tz.TZDateTime(khartoum, 2026, 12, 7, 9, 25); // Monday, after 09:20 reminder
      final reminder = LectureReminderPlanner.nextReminder(
        location: khartoum,
        now: now,
        apiWeekday: DateTime.monday,
        startTime: '09:30',
      );
      expect(reminder, tz.TZDateTime(khartoum, 2026, 12, 14, 9, 20));
    });

    test('moves a reminder to next week when the ten-minute mark is exactly now', () {
      final now = tz.TZDateTime(khartoum, 2026, 12, 7, 9, 20); // Monday reminder instant
      final reminder = LectureReminderPlanner.nextReminder(
        location: khartoum,
        now: now,
        apiWeekday: DateTime.monday,
        startTime: '09:30',
      );
      expect(reminder, tz.TZDateTime(khartoum, 2026, 12, 14, 9, 20));
    });

    test('rejects invalid weekdays and times', () {
      final now = tz.TZDateTime(khartoum, 2026, 12, 7, 8, 0);
      expect(LectureReminderPlanner.nextReminder(
        location: khartoum, now: now, apiWeekday: 7, startTime: '09:00',
      ), isNull);
      expect(LectureReminderPlanner.nextReminder(
        location: khartoum, now: now, apiWeekday: -1, startTime: '09:00',
      ), isNull);
      expect(LectureReminderPlanner.nextReminder(
        location: khartoum, now: now, apiWeekday: 1, startTime: '25:90',
      ), isNull);
    });
  });
}
