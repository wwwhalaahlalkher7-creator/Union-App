class StudentNotificationPreferences {
  const StudentNotificationPreferences({
    this.announcements = true,
    this.news = true,
    this.events = true,
    this.achievements = true,
    this.academic = true,
    this.lectureReminders = false,
  });

  final bool announcements;
  final bool news;
  final bool events;
  final bool achievements;
  final bool academic;
  final bool lectureReminders;

  factory StudentNotificationPreferences.fromJson(Map<String, dynamic> json) {
    bool read(String key, bool fallback) {
      final value = json[key];
      if (value is bool) return value;
      if (value is num) return value != 0;
      if (value is String) {
        if (value == '1' || value.toLowerCase() == 'true') return true;
        if (value == '0' || value.toLowerCase() == 'false') return false;
      }
      return fallback;
    }

    return StudentNotificationPreferences(
      announcements: read('announcements', true),
      news: read('news', true),
      events: read('events', true),
      achievements: read('achievements', true),
      academic: read('academic', true),
      lectureReminders: read('lectureReminders', false),
    );
  }

  Map<String, dynamic> toJson() => {
        'announcements': announcements,
        'news': news,
        'events': events,
        'achievements': achievements,
        'academic': academic,
        'lectureReminders': lectureReminders,
      };

  StudentNotificationPreferences copyWith({
    bool? announcements,
    bool? news,
    bool? events,
    bool? achievements,
    bool? academic,
    bool? lectureReminders,
  }) =>
      StudentNotificationPreferences(
        announcements: announcements ?? this.announcements,
        news: news ?? this.news,
        events: events ?? this.events,
        achievements: achievements ?? this.achievements,
        academic: academic ?? this.academic,
        lectureReminders: lectureReminders ?? this.lectureReminders,
      );
}
