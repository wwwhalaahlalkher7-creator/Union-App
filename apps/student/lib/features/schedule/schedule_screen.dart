import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/errors/error_message.dart';
import '../../core/errors/app_error.dart';
import '../../core/theme/design_tokens.dart';
import '../../data/models/schedule_item.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../core/di/app_dependencies.dart';
import '../../core/notifications/push_notification_service.dart';
import '../../shared/widgets/login_required_card.dart';
import '../../shared/widgets/app_state_view.dart';
import '../../shared/widgets/list_skeleton.dart';
import '../../shared/widgets/responsive_content.dart';

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() =>
      _ScheduleScreenState();
}

class _ScheduleScreenState
    extends State<ScheduleScreen> {
  late Future<ScheduleData> _future;
  int? _selectedDay;
  bool _week = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<ScheduleData> _load() async {
    final deps = AppDependencies.instance;
    final data = await deps.schedule.getSchedule();
    if (!mounted) return data;
    final l10n = AppLocalizations.of(context);
    // Local reminders are best-effort and never block viewing the schedule.
    try {
      final preferences = await deps.notifications.getPreferences();
      if (!mounted) return data;
      await PushNotificationService.instance.syncLectureReminders(
        data.items,
        enabled: preferences.lectureReminders,
        notificationTitle: l10n.t('lectureReminderTitle'),
        notificationBody: (subject, room) => [
          subject,
          if (room != null && room.isNotEmpty) '${l10n.t('room')} $room',
          l10n.t('lectureStartsInTenMinutes'),
        ].join(' • '),
      );
    } catch (_) {
      // Offline mode or an unavailable notification plugin must not affect the timetable.
    }
    return data;
  }

  Future<void> _reload() async {
    final future = _load();

    setState(() {
      _future = future;
    });

    await future;
  }



  String _day(AppLocalizations l10n, int number) {
    return {
          0: l10n.t('daySunday'),
          1: l10n.t('dayMonday'),
          2: l10n.t('dayTuesday'),
          3: l10n.t('dayWednesday'),
          4: l10n.t('dayThursday'),
          5: l10n.t('dayFriday'),
          6: l10n.t('daySaturday'),
        }[number] ??
        l10n.t('today');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return RefreshIndicator(
      onRefresh: _reload,
      child: FutureBuilder<ScheduleData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 14, 30),
              children: const [
                ShimmerBox(width: 150, height: 20),
                SizedBox(height: 8),
                ShimmerBox(width: 190, height: 10),
                SizedBox(height: 18),
                Row(children: [
                  Expanded(child: ShimmerBox(width: double.infinity, height: 38, radius: 12)),
                  SizedBox(width: 8),
                  Expanded(child: ShimmerBox(width: double.infinity, height: 38, radius: 12)),
                ]),
                SizedBox(height: 16),
                ScheduleRowSkeleton(count: 4),
              ],
            );
          }

          if (snapshot.hasError) {
            final Object e = snapshot.error ?? Exception('Unknown error');
            if (e is ApiException && (e.kind == ApiErrorKind.auth || e.code == 'AUTH_REQUIRED')) return const LoginRequiredCard();
            return AppStateView.error(
              icon: Icons.wifi_off_outlined,
              message: ErrorMessage.from(
                context,
                e,
                fallbackKey: 'connectionFailed',
              ),
              retry: e is ApiException && !e.retryable ? null : _reload,
            );
          }

          final data = snapshot.data!;

          // Schedule day numbers use Sunday=0 ... Saturday=6.
          // Keep today's selection on first load even when there are no
          // lectures today; never silently label another day as 'Today'.
          final today = DateTime.now().weekday % 7;
          final days = <int>{
            ...data.days,
            ...data.items.map((item) => item.dayOfWeek),
            today,
          }.toList()
            ..sort();

          _selectedDay ??= today;

          final shown = _week
              ? data.items
              : data.items
                  .where(
                    (item) =>
                        item.dayOfWeek ==
                        _selectedDay,
                  )
                  .toList();

          return ListView(
            padding: const EdgeInsetsDirectional.fromSTEB(
              14.72,
              12,
              14.72,
              92,
            ),
            children: [
              Text(
                l10n.t('scheduleTitle'),
                textAlign: TextAlign.end,
                style: const TextStyle(
                  fontSize: 20.2,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${data.department?['name_ar'] ?? ''} • '
                '${data.semester?['name_ar'] ?? ''}',
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: context.colors.onSurfaceVariant,
                  fontSize: 11.5,
                ),
              ),
              const SizedBox(height: 10),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(l10n.t('today')),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(l10n.t('week')),
                  ),
                ],
                selected: {_week},
                onSelectionChanged: (values) {
                  setState(() {
                    _week = values.first;
                  });
                },
              ),
              const SizedBox(height: 10),
              if (days.isNotEmpty)
                SizedBox(
                  height: 62,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: days.length,
                    separatorBuilder: (
                      context,
                      index,
                    ) =>
                        const SizedBox(width: 6),
                    itemBuilder: (
                      context,
                      index,
                    ) {
                      final day = days[index];

                      return ChoiceChip(
                        label: Text(
                          _day(l10n, day),
                          style: const TextStyle(
                            fontSize: 10,
                          ),
                        ),
                        selected: !_week &&
                            day == _selectedDay,
                        onSelected: (_) {
                          setState(() {
                            _selectedDay = day;
                          });
                        },
                      );
                    },
                  ),
                ),
              const SizedBox(height: 12),
              if (shown.isEmpty)
                Container(
                  height: 180,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: context.colors.surface,
                    borderRadius:
                        BorderRadius.circular(15),
                    border: Border.all(
                      color: context.colors.outline,
                    ),
                  ),
                  child: Text(
                    l10n.t('noScheduledLectures'),
                    style: TextStyle(
                      color:
                          context.colors.onSurfaceVariant,
                    ),
                  ),
                )
              else
                for (final item in shown)
                  Padding(
                    padding:
                        const EdgeInsets.only(bottom: 8),
                    child: _Lecture(
                      item: item,
                      onTap: item.subjectId?.isNotEmpty == true
                          ? () => context.push('/materials/subject/${Uri.encodeComponent(item.subjectId!)}?semesterId=${Uri.encodeComponent(item.semesterId)}')
                          : null,
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _Lecture extends StatelessWidget {
  const _Lecture({
    required this.item,
    this.onTap,
  });

  final ScheduleItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isRtl = l10n.locale.languageCode == 'ar';
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: context.colors.outline,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: context.colors.primary.withValues(
                alpha: .12,
              ),
              borderRadius:
                  BorderRadius.circular(11),
            ),
            child: Icon(
              Icons.menu_book_rounded,
              color: context.colors.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.end,
              children: [
                Text(
                  item.subjectName,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  [
                    if (item.room?.isNotEmpty == true)
                       '${AppLocalizations.of(context).t('room')} ${item.room}',
                    if (item.lecturer?.isNotEmpty == true)
                      item.lecturer!,
                  ].join(' • '),
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 9.5,
                    color:
                        context.colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Text(
            '${_formatClock12(item.startTime)}\n${_formatClock12(item.endTime)}',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.colors.primary,
              fontSize: 10.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
          ),
        ),
      ),
    );
  }
}

String _formatClock12(String value) {
  final parts = value.split(':');
  final hour24 = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
  final minute = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
  final hour = hour24 % 12 == 0 ? 12 : hour24 % 12;
  final suffix = hour24 < 12 ? 'ص' : 'م';
  return '$hour:${minute.toString().padLeft(2, '0')} $suffix';
}

