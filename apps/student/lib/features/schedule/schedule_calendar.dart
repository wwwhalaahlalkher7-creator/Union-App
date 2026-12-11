import '../../data/models/schedule_item.dart';

/// Date helpers for the weekly timetable. Schedule API weekdays use
/// Sunday=0 through Saturday=6, matching [DateTime.weekday] modulo 7.
class ScheduleCalendar {
  const ScheduleCalendar._();

  static DateTime dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static DateTime sundayOfWeek(DateTime value) {
    final date = dateOnly(value);
    return date.subtract(Duration(days: date.weekday % 7));
  }

  static List<DateTime> week(DateTime selectedDate) {
    final first = sundayOfWeek(selectedDate);
    return List<DateTime>.generate(
      7,
      (index) => first.add(Duration(days: index)),
      growable: false,
    );
  }

  /// Always returns six complete calendar rows, beginning on Sunday.
  /// Adjacent-month dates are included so the grid never jumps in height.
  static List<DateTime> monthGrid(DateTime month) {
    final first = DateTime(month.year, month.month);
    final firstVisible = first.subtract(Duration(days: first.weekday % 7));
    return List<DateTime>.generate(
      42,
      (index) => firstVisible.add(Duration(days: index)),
      growable: false,
    );
  }

  static DateTime moveMonth(DateTime value, int offset) {
    final targetMonth = DateTime(value.year, value.month + offset, 1);
    final lastDay = DateTime(targetMonth.year, targetMonth.month + 1, 0).day;
    return DateTime(
      targetMonth.year,
      targetMonth.month,
      value.day.clamp(1, lastDay).toInt(),
    );
  }

  static bool sameDay(DateTime left, DateTime right) =>
      left.year == right.year &&
      left.month == right.month &&
      left.day == right.day;

  static bool hasLectures(DateTime date, Iterable<ScheduleItem> items) {
    final weekday = date.weekday % 7;
    return items.any((item) => item.dayOfWeek == weekday);
  }

  static List<ScheduleItem> lecturesForDate(
    DateTime date,
    Iterable<ScheduleItem> items,
  ) {
    final weekday = date.weekday % 7;
    final result = items.where((item) => item.dayOfWeek == weekday).toList();
    result.sort((left, right) => _minutes(left.startTime).compareTo(_minutes(right.startTime)));
    return result;
  }

  static int _minutes(String value) {
    final parts = value.split(':');
    if (parts.length < 2) return 24 * 60;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return 24 * 60;
    }
    return hour * 60 + minute;
  }

  static String formatTime(
    String value, {
    required String amLabel,
    required String pmLabel,
  }) {
    final parts = value.split(':');
    final hour24 = int.tryParse(parts.isNotEmpty ? parts[0] : '');
    final minute = int.tryParse(parts.length > 1 ? parts[1] : '');
    if (hour24 == null || minute == null || hour24 < 0 || hour24 > 23 || minute < 0 || minute > 59) {
      return value;
    }
    final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    final suffix = hour24 < 12 ? amLabel : pmLabel;
    return '$hour12:${minute.toString().padLeft(2, '0')} $suffix';
  }
}
