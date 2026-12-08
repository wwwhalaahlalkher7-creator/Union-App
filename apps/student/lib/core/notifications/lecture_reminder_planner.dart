import 'package:timezone/timezone.dart' as tz;

/// Converts a weekly timetable entry into its next local reminder instant.
/// API weekdays are Sunday=0 through Saturday=6.
class LectureReminderPlanner {
  const LectureReminderPlanner._();

  static tz.TZDateTime? nextReminder({
    required tz.Location location,
    required tz.TZDateTime now,
    required int apiWeekday,
    required String startTime,
    Duration leadTime = const Duration(minutes: 10),
  }) {
    final parts = startTime.split(':');
    if (parts.length < 2) return null;

    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return null;
    }

    // Validate the API's Sunday=0..Saturday=6 range before translating it.
    // Without this check, API value 7 would be mistaken for Dart's Sunday=7.
    if (apiWeekday < 0 || apiWeekday > 6) return null;

    // API: Sunday=0. Dart/TZDateTime: Monday=1 ... Sunday=7.
    final targetWeekday = apiWeekday == 0 ? DateTime.sunday : apiWeekday;

    final daysAhead = (targetWeekday - now.weekday + 7) % 7;
    var lecture = tz.TZDateTime(
      location,
      now.year,
      now.month,
      now.day + daysAhead,
      hour,
      minute,
    );
    var reminder = lecture.subtract(leadTime);

    // A reminder that has already passed today belongs to the next weekly cycle.
    while (!reminder.isAfter(now)) {
      // Rebuild from local calendar fields so a daylight-saving boundary does
      // not shift the lecture's wall-clock time by an hour.
      lecture = tz.TZDateTime(
        location,
        lecture.year,
        lecture.month,
        lecture.day + 7,
        hour,
        minute,
      );
      reminder = lecture.subtract(leadTime);
    }
    return reminder;
  }
}
