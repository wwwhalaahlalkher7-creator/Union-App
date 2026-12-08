import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/data/models/student_notification_preferences.dart';

void main() {
  group('StudentNotificationPreferences', () {
    test('defaults preserve current broadcast notifications and keep lecture reminders opt-in', () {
      const value = StudentNotificationPreferences();
      expect(value.announcements, isTrue);
      expect(value.news, isTrue);
      expect(value.events, isTrue);
      expect(value.achievements, isTrue);
      expect(value.academic, isTrue);
      expect(value.lectureReminders, isFalse);
    });

    test('parses booleans and SQLite integer values', () {
      final value = StudentNotificationPreferences.fromJson({
        'announcements': 1,
        'news': 0,
        'events': true,
        'achievements': false,
        'academic': '0',
        'lectureReminders': '1',
      });
      expect(value.announcements, isTrue);
      expect(value.news, isFalse);
      expect(value.events, isTrue);
      expect(value.achievements, isFalse);
      expect(value.academic, isFalse);
      expect(value.lectureReminders, isTrue);
    });

    test('copyWith and JSON serialization preserve all categories', () {
      const value = StudentNotificationPreferences();
      final changed = value.copyWith(news: false, lectureReminders: true);
      expect(changed.toJson(), {
        'announcements': true,
        'news': false,
        'events': true,
        'achievements': true,
        'academic': true,
        'lectureReminders': true,
      });
    });
  });
}

