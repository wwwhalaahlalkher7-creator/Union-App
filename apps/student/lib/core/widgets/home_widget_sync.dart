import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../localization/app_localizations.dart';
import '../../data/models/schedule_item.dart';
import '../../data/repositories/schedule_repository.dart';

/// Lightweight bridge to the native Android home-screen timetable widget.
/// The widget reads only a compact, already-localized snapshot; it never
/// performs network requests or keeps a background service running.
class HomeWidgetSync {
  HomeWidgetSync._();

  static const MethodChannel _channel = MethodChannel('app.trinex/home_widget');

  static Future<void> updateFromSchedule(
    BuildContext context,
    ScheduleData schedule,
  ) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    final l10n = AppLocalizations.of(context);
    final snapshot = buildSnapshot(
      items: schedule.items,
      now: DateTime.now(),
      locale: l10n.locale.languageCode,
      nextLectureLabel: l10n.t('widgetNextLecture'),
      todayLabel: l10n.t('widgetToday'),
      tomorrowLabel: l10n.t('widgetTomorrow'),
      inProgressLabel: l10n.t('widgetInProgress'),
      upcomingLabel: l10n.t('widgetUpcoming'),
      noLecturesLabel: l10n.t('widgetNoLectures'),
      roomLabel: l10n.t('room'),
      openScheduleLabel: l10n.t('widgetOpenSchedule'),
      amLabel: l10n.t('scheduleAm'),
      pmLabel: l10n.t('schedulePm'),
      accentColor: Theme.of(context).colorScheme.primary.toARGB32(),
    );

    final dayNames = _dayNames(l10n.locale.languageCode);
    final payload = snapshot.toMap()
      ..addAll(<String, Object>{
        'scheduleJson': jsonEncode(schedule.items.map((item) => <String, Object?>{
              'day': item.dayOfWeek,
              'start': item.startTime,
              'end': item.endTime,
              'title': item.subjectName,
              'room': item.room,
              'lecturer': item.lecturer,
            }).toList(growable: false)),
        'todayLabel': l10n.t('widgetToday'),
        'tomorrowLabel': l10n.t('widgetTomorrow'),
        'inProgressLabel': l10n.t('widgetInProgress'),
        'upcomingLabel': l10n.t('widgetUpcoming'),
        'noLecturesLabel': l10n.t('widgetNoLectures'),
        'roomLabel': l10n.t('room'),
        'amLabel': l10n.t('scheduleAm'),
        'pmLabel': l10n.t('schedulePm'),
        'dayNamesJson': jsonEncode(dayNames),
      });

    try {
      await _channel.invokeMethod<void>('update', payload);
    } on MissingPluginException {
      // Tests, non-Android builds, and older installed native shells may not
      // have the channel. A widget sync failure must never affect navigation.
    } on PlatformException catch (error) {
      debugPrint('Home widget update skipped: ${error.code} ${error.message}');
    }
  }

  static Future<void> clear(BuildContext context) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final l10n = AppLocalizations.of(context);
    try {
      await _channel.invokeMethod<void>('clear', <String, Object?>{
        'header': l10n.t('widgetNextLecture'),
        'title': l10n.t('widgetSignInToView'),
        'subtitle': l10n.t('widgetOpenAppHint'),
        'openLabel': l10n.t('widgetOpenSchedule'),
        'scheduleJson': '[]',
      });
    } on MissingPluginException {
      // Safe no-op when the native widget is not available.
    } on PlatformException catch (error) {
      debugPrint('Home widget clear skipped: ${error.code} ${error.message}');
    }
  }

  /// Pure schedule-to-widget projection, kept separate from platform code so
  /// weekday rollover, ongoing lectures, and empty timetables can be tested.
  static HomeWidgetSnapshot buildSnapshot({
    required List<ScheduleItem> items,
    required DateTime now,
    required String locale,
    required String nextLectureLabel,
    required String todayLabel,
    required String tomorrowLabel,
    required String inProgressLabel,
    required String upcomingLabel,
    required String noLecturesLabel,
    required String roomLabel,
    required String openScheduleLabel,
    required String amLabel,
    required String pmLabel,
    required int accentColor,
  }) {
    final nowMinutes = now.hour * 60 + now.minute;

    for (var offset = 0; offset < 8; offset++) {
      final date = DateTime(now.year, now.month, now.day + offset);
      final weekday = date.weekday % 7; // Schedule API: Sunday=0.
      final dayItems = items.where((item) => item.dayOfWeek == weekday).toList()
        ..sort((left, right) => _minutes(left.startTime).compareTo(_minutes(right.startTime)));

      for (final item in dayItems) {
        final start = _minutes(item.startTime);
        final end = _minutes(item.endTime);
        if (start < 0 || end < 0 || end <= start) continue;
        final ongoing = offset == 0 && start <= nowMinutes && nowMinutes < end;
        if (offset == 0 && end <= nowMinutes) continue;

        final dayLabel = switch (offset) {
          0 => todayLabel,
          1 => tomorrowLabel,
          _ => '${_dayName(date.weekday % 7, locale)} ${date.day}/${date.month}',
        };
        final time = '${_formatTime(item.startTime, amLabel, pmLabel)} – ${_formatTime(item.endTime, amLabel, pmLabel)}';
        final room = item.room?.trim() ?? '';
        final lecturer = item.lecturer?.trim() ?? '';

        return HomeWidgetSnapshot(
          header: nextLectureLabel,
          title: item.subjectName.trim().isEmpty ? noLecturesLabel : item.subjectName.trim(),
          subtitle: '$dayLabel • $time',
          detail: room.isNotEmpty
              ? '$roomLabel $room'
              : lecturer,
          status: ongoing ? inProgressLabel : upcomingLabel,
          openLabel: openScheduleLabel,
          accentColor: accentColor,
        );
      }
    }

    return HomeWidgetSnapshot(
      header: nextLectureLabel,
      title: noLecturesLabel,
      subtitle: '',
      detail: '',
      status: '',
      openLabel: openScheduleLabel,
      accentColor: accentColor,
    );
  }

  static int _minutes(String value) {
    final parts = value.split(':');
    if (parts.length < 2) return -1;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return -1;
    }
    return hour * 60 + minute;
  }

  static String _formatTime(String value, String amLabel, String pmLabel) {
    final minutes = _minutes(value);
    if (minutes < 0) return value;
    final hour24 = minutes ~/ 60;
    final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    final minute = (minutes % 60).toString().padLeft(2, '0');
    return '$hour12:$minute ${hour24 < 12 ? amLabel : pmLabel}';
  }

  static List<String> _dayNames(String locale) {
    const names = <String, List<String>>{
      'ar': ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'],
      'en': ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'],
      'fr': ['dimanche', 'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi'],
    };
    return names[locale] ?? names['en']!;
  }

  static String _dayName(int weekday, String locale) =>
      _dayNames(locale)[weekday.clamp(0, 6).toInt()];
}

class HomeWidgetSnapshot {
  const HomeWidgetSnapshot({
    required this.header,
    required this.title,
    required this.subtitle,
    required this.detail,
    required this.status,
    required this.openLabel,
    required this.accentColor,
  });

  final String header;
  final String title;
  final String subtitle;
  final String detail;
  final String status;
  final String openLabel;
  final int accentColor;

  Map<String, Object> toMap() => <String, Object>{
        'header': header,
        'title': title,
        'subtitle': subtitle,
        'detail': detail,
        'status': status,
        'openLabel': openLabel,
        'accentColor': accentColor,
      };
}
