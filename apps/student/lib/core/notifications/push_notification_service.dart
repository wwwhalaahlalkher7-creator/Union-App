import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../data/models/schedule_item.dart';
import 'lecture_reminder_planner.dart';

import '../di/app_dependencies.dart';
import '../app_version.dart';

/// FCM bootstrap. Firebase config is supplied by Firebase Console.
/// Missing config is handled safely so the app still runs during setup.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();
  final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _timeZonesInitialized = false;
  static const MethodChannel _systemChannel = MethodChannel('app.trinex/system');
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  final StreamController<void> _notificationArrived =
      StreamController<void>.broadcast();
  Stream<void> get notificationArrived => _notificationArrived.stream;
  final StreamController<String> _einoConversationOpened = StreamController<String>.broadcast();
  Stream<String> get einoConversationOpened => _einoConversationOpened.stream;
  String? _pendingEinoConversationId;
  String? takePendingEinoConversationId() {
    final value = _pendingEinoConversationId;
    _pendingEinoConversationId = null;
    return value;
  }
  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'association_notifications_v2', 'إشعارات الرابطة',
    description: 'إشعارات الأخبار والتنبيهات الجامعية',
    importance: Importance.max,
  );
  static const AndroidNotificationChannel _einoChannel = AndroidNotificationChannel(
    'eino_completion_v1', 'إكمال مهام إينو',
    description: 'إشعارات مؤقتة عند اكتمال إجابات إينو',
    importance: Importance.max,
  );
  static const AndroidNotificationChannel _lectureChannel = AndroidNotificationChannel(
    'trinex_lecture_reminders_v1', 'تذكيرات المحاضرات',
    description: 'تنبيهات محلية قبل مواعيد المحاضرات بعشر دقائق',
    importance: Importance.defaultImportance,
  );

  Future<void> initializeForCurrentSession() async {
    await initializeAtFirstLaunch();
    await registerCurrentDevice();
  }

  Future<void> initializeAtFirstLaunch() async {
    if (_initialized || kIsWeb || !Platform.isAndroid) return;
    try {
      const init = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      );
      await _local.initialize(init, onDidReceiveNotificationResponse: _handleLocalNotificationResponse);
      final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(_channel);
      await android?.createNotificationChannel(_einoChannel);
      await android?.createNotificationChannel(_lectureChannel);
      _initialized = true;
      final launchDetails = await _local.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true && launchDetails?.notificationResponse != null) {
        _handleLocalNotificationResponse(launchDetails!.notificationResponse!);
      }
    } catch (e) {
      debugPrint('Local notifications are unavailable: $e');
      return;
    }

    // FCM is optional for local reminders; a missing Firebase config must not
    // disable the device-local lecture reminder feature.
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.getNotificationSettings();
      if (permission.authorizationStatus == AuthorizationStatus.notDetermined) {
        await messaging.requestPermission(alert: true, badge: true, sound: true);
      }
      _foregroundSubscription ??=
          FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
      _openedSubscription ??=
          FirebaseMessaging.onMessageOpenedApp.listen(_handleOpenedMessage);
      _tokenRefreshSubscription ??=
          messaging.onTokenRefresh.listen((_) => registerCurrentDevice());
      final initial = await messaging.getInitialMessage();
      if (initial != null) _handleOpenedMessage(initial);
      await registerCurrentDevice();
    } catch (e) {
      debugPrint('FCM is not configured yet: $e');
    }
  }

  Future<bool> requestLocalNotificationPermission() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    await initializeAtFirstLaunch();
    final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    try {
      await android?.requestNotificationsPermission();
      // A permission dialog may not appear when permission was already granted.
      // Read the effective OS state after the request instead of interpreting
      // a null/no-op request result as a denial.
      return await android?.areNotificationsEnabled() ?? false;
    } catch (e) {
      debugPrint('Notification permission request failed: $e');
      return false;
    }
  }

  Future<tz.Location> _deviceTimeZone() async {
    if (!_timeZonesInitialized) {
      tzdata.initializeTimeZones();
      _timeZonesInitialized = true;
    }

    String? zoneName;
    try {
      zoneName = await _systemChannel.invokeMethod<String>('getTimeZoneId');
    } on PlatformException catch (e) {
      throw StateError('Could not read device timezone: ${e.code}');
    } on MissingPluginException {
      throw StateError('Device timezone channel is unavailable.');
    }
    if (zoneName == null || zoneName.trim().isEmpty) {
      throw StateError('Device timezone is empty.');
    }

    try {
      final location = tz.getLocation(zoneName.trim());
      tz.setLocalLocation(location);
      return location;
    } catch (_) {
      throw StateError('Device timezone is not present in the bundled timezone database.');
    }
  }

  int _reminderId(String value) {
    // Stable positive 31-bit FNV-1a hash, independent of Dart's randomized hashCode.
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash & 0x7fffffff;
  }

  Future<void> syncLectureReminders(
    List<ScheduleItem> items, {
    required bool enabled,
    required String notificationTitle,
    required String Function(String subject, String? room) notificationBody,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    await initializeAtFirstLaunch();
    if (!_initialized) return;

    // Resolve the time zone before deleting existing alarms. If the device
    // timezone cannot be resolved, keep the previously valid reminders intact.
    final location = enabled ? await _deviceTimeZone() : null;
    final pending = await _local.pendingNotificationRequests();
    for (final request in pending) {
      if (request.payload?.startsWith('trinex-lecture-reminder:') == true) {
        await _local.cancel(request.id);
      }
    }
    if (!enabled) return;

    final now = tz.TZDateTime.now(location!);
    for (final item in items) {
      if (item.id.trim().isEmpty) continue;
      final reminder = LectureReminderPlanner.nextReminder(
        location: location,
        now: now,
        apiWeekday: item.dayOfWeek,
        startTime: item.startTime,
      );
      if (reminder == null) continue;
      final subject = item.subjectName.trim().isEmpty ? 'محاضرة قادمة' : item.subjectName.trim();
      final room = item.room?.trim();
      final body = notificationBody(subject, room);
      await _local.zonedSchedule(
        _reminderId(item.id),
        notificationTitle,
        body,
        reminder,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _lectureChannel.id,
            _lectureChannel.name,
            channelDescription: _lectureChannel.description,
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            icon: '@mipmap/ic_launcher',
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        payload: 'trinex-lecture-reminder:${item.id}',
      );
    }
  }

  Future<void> cancelLectureReminders() async {
    if (kIsWeb || !Platform.isAndroid) return;
    await initializeAtFirstLaunch();
    if (!_initialized) return;
    final pending = await _local.pendingNotificationRequests();
    for (final request in pending) {
      if (request.payload?.startsWith('trinex-lecture-reminder:') == true) {
        await _local.cancel(request.id);
      }
    }
  }

  Future<void> unregisterCurrentDevice() async {
    await cancelLectureReminders();
    if (!_initialized) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) return;
      await AppDependencies.instance.apiClient.deleteJson(
        '/api/v1/student/notifications/device',
        body: {'token': token},
      );
    } catch (e) {
      // Local logout must continue even when the device is offline. The
      // backend will also deactivate stale tokens during token refresh.
      debugPrint('FCM device unregistration deferred: $e');
    }
  }

  Future<void> registerCurrentDevice() async {
    if (!_initialized) return;
    try {
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return;
      }
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) return;
      await AppDependencies.instance.apiClient.postJson('/api/v1/student/notifications/device', body: {
        'token': token, 'platform': 'android', 'appVersion': AppVersion.full,
      });
    } catch (e) {
      // Login may not have completed; login screen calls this again after saving session.
      debugPrint('FCM device registration deferred: $e');
    }
  }

  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    final notification = message.notification;
    if (message.data['type']?.toString() == 'eino_completion') {
      final conversationId = message.data['conversationId']?.toString() ?? '';
      if (conversationId.isEmpty || notification == null) return;
      final jobId = message.data['jobId']?.toString() ?? conversationId;
      await _local.show(
        _reminderId('eino-completion:$jobId'),
        notification.title ?? 'إينو أكملت الإجابة',
        notification.body ?? 'اضغط لفتح المحادثة.',
        NotificationDetails(android: AndroidNotificationDetails(
          _einoChannel.id, _einoChannel.name, channelDescription: _einoChannel.description,
          importance: Importance.max, priority: Priority.max, icon: '@mipmap/ic_launcher',
        )),
        payload: jsonEncode({'type': 'eino_completion', 'conversationId': conversationId}),
      );
      return; // Never increment the association notification feed badge.
    }
    if (notification == null) return;
    _notificationArrived.add(null);
    await _local.show(
      message.hashCode,
      notification.title ?? 'إشعار جديد',
      notification.body ?? '',
      NotificationDetails(android: AndroidNotificationDetails(
        _channel.id, _channel.name, channelDescription: _channel.description,
        importance: Importance.max, priority: Priority.max, icon: '@mipmap/ic_launcher',
      )),
      payload: message.data['announcementId']?.toString(),
    );
  }

  void _handleLocalNotificationResponse(NotificationResponse response) {
    if (response.id != null) { unawaited(_local.cancel(response.id!)); }
    final raw = response.payload;
    if (raw == null || raw.isEmpty) return;
    try {
      final data = jsonDecode(raw);
      if (data is Map && data['type'] == 'eino_completion') {
        final id = data['conversationId']?.toString() ?? '';
        if (id.isNotEmpty) _publishEinoConversation(id);
      }
    } catch (_) {}
  }

  void _publishEinoConversation(String conversationId) {
    if (_einoConversationOpened.hasListener) {
      _einoConversationOpened.add(conversationId);
    } else {
      _pendingEinoConversationId = conversationId;
    }
  }

  void _handleOpenedMessage(RemoteMessage message) {
    if (message.data['type']?.toString() == 'eino_completion') {
      final id = message.data['conversationId']?.toString() ?? '';
      if (id.isNotEmpty) _publishEinoConversation(id);
    }
  }
}
