import '../../core/network/api_client.dart';
import '../models/notification_item.dart';
import '../models/student_notification_preferences.dart';
import 'repository_parser.dart';

class NotificationsRepository {
  NotificationsRepository(this._client);
  final ApiClient _client;

  Future<List<NotificationItem>> list() async {
    final json = await _client.getJson('/api/v1/student/notifications');
    return RepositoryParser.maps(json)
        .map(NotificationItem.fromJson)
        .toList(growable: false);
  }


  Future<StudentNotificationPreferences> getPreferences() async {
    final json = await _client.getJson(
      '/api/v1/student/notification-preferences',
      forceRefresh: true,
    );
    return StudentNotificationPreferences.fromJson(RepositoryParser.map(json));
  }

  Future<StudentNotificationPreferences> updatePreference(
    String key,
    bool value,
  ) async {
    const allowed = {
      'announcements',
      'news',
      'events',
      'achievements',
      'academic',
      'lectureReminders',
    };
    if (!allowed.contains(key)) {
      throw ArgumentError.value(key, 'key', 'Unknown notification preference');
    }
    final json = await _client.patchJson(
      '/api/v1/student/notification-preferences',
      body: {key: value},
    );
    return StudentNotificationPreferences.fromJson(RepositoryParser.map(json));
  }

  Future<void> delete(String id) async {
    await _client.deleteJson('/api/v1/student/notifications/${Uri.encodeComponent(id)}');
  }

  Future<void> markRead(Iterable<String> ids) async {
    final list = ids.where((id) => id.isNotEmpty).toList(growable: false);
    if (list.isEmpty) return;
    await _client.postJson(
      '/api/v1/student/notifications/read',
      body: {'ids': list},
    );
  }
}
