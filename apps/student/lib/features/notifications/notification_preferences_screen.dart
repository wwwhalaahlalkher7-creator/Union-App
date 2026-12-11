import 'package:material_ui/material_ui.dart';

import '../../core/di/app_dependencies.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/notifications/push_notification_service.dart';
import '../../core/theme/design_tokens.dart';
import '../../data/models/student_notification_preferences.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/app_state_view.dart';
import '../../shared/widgets/list_skeleton.dart';
import '../../shared/widgets/app_feedback.dart';

class NotificationPreferencesScreen extends StatefulWidget {
  const NotificationPreferencesScreen({super.key});

  @override
  State<NotificationPreferencesScreen> createState() => _NotificationPreferencesScreenState();
}

class _NotificationPreferencesScreenState extends State<NotificationPreferencesScreen> {
  late Future<StudentNotificationPreferences> _future;
  StudentNotificationPreferences? _preferences;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<StudentNotificationPreferences> _load() async {
    final value = await AppDependencies.instance.notifications.getPreferences();
    _preferences = value;
    return value;
  }

  Future<void> _reload() async {
    final future = _load();
    setState(() => _future = future);
    await future;
  }

  Future<void> _update(String key, bool value) async {
    final current = _preferences;
    if (current == null || _saving) return;
    final l10n = AppLocalizations.of(context);

    if (key == 'lectureReminders' && value) {
      final granted = await PushNotificationService.instance.requestLocalNotificationPermission();
      if (!granted) {
        if (mounted) {
          AppFeedback.show(
            context,
            message: l10n.t('notificationPermissionRequired'),
            type: AppFeedbackType.warning,
          );
        }
        return;
      }
    }

    final next = switch (key) {
      'announcements' => current.copyWith(announcements: value),
      'news' => current.copyWith(news: value),
      'events' => current.copyWith(events: value),
      'achievements' => current.copyWith(achievements: value),
      'academic' => current.copyWith(academic: value),
      'lectureReminders' => current.copyWith(lectureReminders: value),
      _ => current,
    };

    setState(() {
      _preferences = next;
      _saving = true;
    });
    try {
      final saved = await AppDependencies.instance.notifications.updatePreference(key, value);
      var reminderSyncFailed = false;
      if (key == 'lectureReminders') {
        try {
          if (!saved.lectureReminders) {
            // Disabling is purely local and must not depend on a schedule fetch.
            await PushNotificationService.instance.cancelLectureReminders();
          } else {
            final schedule = await AppDependencies.instance.schedule.getSchedule();
            await PushNotificationService.instance.syncLectureReminders(
              schedule.items,
              enabled: true,
              notificationTitle: l10n.t('lectureReminderTitle'),
              notificationBody: (subject, room) => [
                subject,
                if (room != null && room.isNotEmpty) '${l10n.t('room')} $room',
                l10n.t('lectureStartsInTenMinutes'),
              ].join(' • '),
            );
          }
        } catch (_) {
          // The account preference is saved remotely; the next schedule refresh
          // retries local synchronization without rolling the preference back.
          reminderSyncFailed = true;
        }
      }
      if (!mounted) return;
      setState(() => _preferences = saved);
      AppFeedback.show(
        context,
        message: l10n.t(reminderSyncFailed ? 'lectureReminderSyncDeferred' : 'notificationPreferencesSaved'),
        type: reminderSyncFailed ? AppFeedbackType.warning : AppFeedbackType.success,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _preferences = current);
      AppFeedback.show(
        context,
        message: '${l10n.t('notificationPreferencesFailed')}: $error',
        type: AppFeedbackType.error,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.t('notificationPreferences'))),
      body: FutureBuilder<StudentNotificationPreferences>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const SettingsGroupSkeleton(rows: 5),
                const SizedBox(height: 14),
                const SettingsGroupSkeleton(rows: 2),
              ],
            );
          }
          if (snapshot.hasError) {
            return AppStateView.error(
              icon: Icons.notifications_off_outlined,
              message: l10n.t('connectionFailed'),
              retry: _reload,
            );
          }
          final value = _preferences ?? snapshot.data!;
          return ListView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 32),
            children: [
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(l10n.t('notificationPreferencesHelp'), style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.5)),
                  const SizedBox(height: 8),
                  _PreferenceTile(title: l10n.t('notificationAnnouncements'), subtitle: l10n.t('notificationAnnouncementsHelp'), value: value.announcements, enabled: !_saving, onChanged: (v) => _update('announcements', v)),
                  const Divider(height: 1),
                  _PreferenceTile(title: l10n.t('notificationNews'), subtitle: l10n.t('notificationNewsHelp'), value: value.news, enabled: !_saving, onChanged: (v) => _update('news', v)),
                  const Divider(height: 1),
                  _PreferenceTile(title: l10n.t('notificationEvents'), subtitle: l10n.t('notificationEventsHelp'), value: value.events, enabled: !_saving, onChanged: (v) => _update('events', v)),
                  const Divider(height: 1),
                  _PreferenceTile(title: l10n.t('notificationAchievements'), subtitle: l10n.t('notificationAchievementsHelp'), value: value.achievements, enabled: !_saving, onChanged: (v) => _update('achievements', v)),
                  const Divider(height: 1),
                  _PreferenceTile(title: l10n.t('notificationAcademic'), subtitle: l10n.t('notificationAcademicHelp'), value: value.academic, enabled: !_saving, onChanged: (v) => _update('academic', v)),
                ]),
              ),
              const SizedBox(height: 14),
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(l10n.t('lectureReminders'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 3),
                  Text(l10n.t('lectureRemindersHelp'), style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.4, fontSize: 12)),
                  const SizedBox(height: 6),
                  _PreferenceTile(
                    title: l10n.t('lectureReminders'),
                    subtitle: l10n.t('lectureRemindersTenMinutes'),
                    value: value.lectureReminders,
                    enabled: !_saving,
                    onChanged: (v) => _update('lectureReminders', v),
                  ),
                ]),
              ),
              if (_saving) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(minHeight: 3),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _PreferenceTile extends StatelessWidget {
  const _PreferenceTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 11)),
        value: value,
        onChanged: enabled ? onChanged : null,
      );
}
