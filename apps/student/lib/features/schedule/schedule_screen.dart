import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/trinex_refresh.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/errors/error_message.dart';
import '../../core/errors/app_error.dart';
import '../../core/di/app_dependencies.dart';
import '../../core/widgets/home_widget_sync.dart';
import '../../core/notifications/push_notification_service.dart';
import '../../core/theme/design_tokens.dart';
import '../../data/models/schedule_item.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../shared/widgets/login_required_card.dart';
import '../../shared/widgets/app_state_view.dart';
import '../../shared/widgets/list_skeleton.dart';
import '../../shared/widgets/responsive_content.dart';
import '../../shared/widgets/eino_tour_targets.dart';
import 'schedule_calendar.dart';

enum _ScheduleView { week, month }

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  late Future<ScheduleData> _future;
  late DateTime _selectedDate;
  late DateTime _visibleMonth;
  _ScheduleView _view = _ScheduleView.week;

  @override
  void initState() {
    super.initState();
    _selectedDate = ScheduleCalendar.dateOnly(DateTime.now());
    _visibleMonth = DateTime(_selectedDate.year, _selectedDate.month);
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(HomeWidgetSync.updateFromSchedule(context, data));
    });
    return data;
  }

  Future<void> _reload() async {
    final future = _load();
    setState(() => _future = future);
    await future;
  }

  void _selectDate(DateTime date) {
    setState(() {
      _selectedDate = ScheduleCalendar.dateOnly(date);
      _visibleMonth = DateTime(date.year, date.month);
    });
  }

  void _moveWeek(int offset) => _selectDate(_selectedDate.add(Duration(days: 7 * offset)));

  void _moveMonth(int offset) {
    final next = ScheduleCalendar.moveMonth(_selectedDate, offset);
    setState(() {
      _visibleMonth = DateTime(next.year, next.month);
      _selectedDate = next;
    });
  }


  String _formatDate(BuildContext context, DateTime date) =>
      MaterialLocalizations.of(context).formatFullDate(date);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return TrinexRefresh(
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
            final Object error = snapshot.error ?? Exception('Unknown error');
            if (error is ApiException &&
                (error.kind == ApiErrorKind.auth || error.code == 'AUTH_REQUIRED')) {
              return const LoginRequiredCard();
            }
            return AppStateView.error(
              icon: Icons.wifi_off_outlined,
              message: ErrorMessage.from(context, error, fallbackKey: 'connectionFailed'),
              retry: error is ApiException && !error.retryable ? null : _reload,
            );
          }

          final data = snapshot.data!;
          final lectures = ScheduleCalendar.lecturesForDate(_selectedDate, data.items);
          final weekDates = ScheduleCalendar.week(_selectedDate);
          final monthDates = ScheduleCalendar.monthGrid(_visibleMonth);
          final dateLabel = _formatDate(context, _selectedDate);

          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 92),
            children: [
              Text(
                l10n.t('scheduleTitle'),
                textAlign: TextAlign.end,
                style: const TextStyle(fontSize: 20.2, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 4),
              Text(
                '${data.department?['name_ar'] ?? ''} • ${data.semester?['name_ar'] ?? ''}',
                textAlign: TextAlign.end,
                style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 11.5),
              ),
              const SizedBox(height: 12),
              EinoTourTarget(
                  targetKey: einoScheduleViewKey,
                title: 'طريقة العرض',
                description: 'بدّل بين عرض الأسبوع والشهر.',
                child: SegmentedButton<_ScheduleView>(
                segments: [
                  ButtonSegment(value: _ScheduleView.week, label: Text(l10n.t('week'))),
                  ButtonSegment(value: _ScheduleView.month, label: Text(l10n.t('month'))),
                ],
                selected: {_view},
                onSelectionChanged: (values) => setState(() {
                  _view = values.first;
                  _visibleMonth = DateTime(_selectedDate.year, _selectedDate.month);
                }),
              )),
              const SizedBox(height: 10),
              if (_view == _ScheduleView.week) ...[
                EinoTourTarget(
                  targetKey: einoSchedulePeriodKey,
                  title: 'التنقل بين الفترات',
                  description: 'استخدم السهمين للتنقل بين الأسابيع.',
                  child: _PeriodNavigation(
                  label: '${MaterialLocalizations.of(context).formatShortDate(weekDates.first)} – '
                      '${MaterialLocalizations.of(context).formatShortDate(weekDates.last)}',
                  previousTooltip: l10n.t('previousWeek'),
                  nextTooltip: l10n.t('nextWeek'),
                  onPrevious: () => _moveWeek(-1),
                  onNext: () => _moveWeek(1),
                )),
                const SizedBox(height: 8),
                EinoTourTarget(
                  targetKey: einoScheduleDaysKey,
                  title: 'اختيار اليوم',
                  description: 'اختر يوماً لعرض محاضراته.',
                  child: _WeekStrip(
                  dates: weekDates,
                  selectedDate: _selectedDate,
                  onSelected: _selectDate,
                )),
              ] else ...[
                EinoTourTarget(
                  targetKey: einoSchedulePeriodKey,
                  title: 'التنقل بين الفترات',
                  description: 'استخدم السهمين للتنقل بين الأشهر.',
                  child: _PeriodNavigation(
                  label: MaterialLocalizations.of(context).formatMonthYear(_visibleMonth),
                  previousTooltip: l10n.t('previousMonth'),
                  nextTooltip: l10n.t('nextMonth'),
                  onPrevious: () => _moveMonth(-1),
                  onNext: () => _moveMonth(1),
                )),
                const SizedBox(height: 8),
                _MonthGrid(
                  dates: monthDates,
                  visibleMonth: _visibleMonth,
                  selectedDate: _selectedDate,
                  today: ScheduleCalendar.dateOnly(DateTime.now()),
                  onSelected: _selectDate,
                ),
              ],
              const SizedBox(height: 16),
              Row(
                textDirection: TextDirection.rtl,
                children: [
                  Expanded(
                    child: Text(
                      dateLabel,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: context.colors.onSurface,
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (!ScheduleCalendar.sameDay(_selectedDate, DateTime.now()))
                    TextButton.icon(
                      onPressed: () => _selectDate(DateTime.now()),
                      icon: const Icon(Icons.today_rounded, size: 16),
                      label: Text(l10n.t('today')),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              EinoTourTarget(
                  targetKey: einoScheduleLecturesKey,
                title: 'المحاضرات',
                description: 'تظهر هنا محاضرات اليوم المحدد. اضغط على محاضرة لفتح مادتها عندما يكون ذلك متاحاً.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (lectures.isEmpty)
                      _EmptySchedule(
                        title: l10n.t('noScheduledLectures'),
                        subtitle: l10n.t('scheduleNoLecturesForDate', {'date': dateLabel}),
                      )
                    else
                      for (final item in lectures)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _Lecture(
                            item: item,
                            onTap: item.subjectId?.isNotEmpty == true
                                ? () => context.push(
                                      '/materials/subject/${Uri.encodeComponent(item.subjectId!)}?semesterId=${Uri.encodeComponent(item.semesterId)}',
                                    )
                                : null,
                          ),
                        ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PeriodNavigation extends StatelessWidget {
  const _PeriodNavigation({
    required this.label,
    required this.previousTooltip,
    required this.nextTooltip,
    required this.onPrevious,
    required this.onNext,
  });

  final String label;
  final String previousTooltip;
  final String nextTooltip;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: previousTooltip,
          onPressed: onPrevious,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
          ),
        ),
        IconButton(
          tooltip: nextTooltip,
          onPressed: onNext,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.dates,
    required this.selectedDate,
    required this.onSelected,
  });

  final List<DateTime> dates;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelected;

  @override
  Widget build(BuildContext context) {
    final narrowDays = MaterialLocalizations.of(context).narrowWeekdays;
    return Row(
      children: [
        for (final date in dates)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1.5),
              child: _WeekDayCell(
                date: date,
                dayLabel: narrowDays[date.weekday % 7],
                selected: ScheduleCalendar.sameDay(date, selectedDate),
                today: ScheduleCalendar.sameDay(date, DateTime.now()),
                onTap: () => onSelected(date),
              ),
            ),
          ),
      ],
    );
  }
}

class _WeekDayCell extends StatelessWidget {
  const _WeekDayCell({
    required this.date,
    required this.dayLabel,
    required this.selected,
    required this.today,
    required this.onTap,
  });

  final DateTime date;
  final String dayLabel;
  final bool selected;
  final bool today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? context.colors.primary : context.colors.onSurface;
    return Material(
      color: selected ? context.colors.primaryContainer : context.colors.surface,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          height: 66,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected
                  ? context.colors.primary
                  : today
                      ? context.colors.primary.withValues(alpha: .55)
                      : context.colors.outlineVariant.withValues(alpha: .7),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(dayLabel, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w700)),
              const SizedBox(height: 5),
              Text('${date.day}', style: TextStyle(fontSize: 13, color: color, fontWeight: FontWeight.w900)),
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.dates,
    required this.visibleMonth,
    required this.selectedDate,
    required this.today,
    required this.onSelected,
  });

  final List<DateTime> dates;
  final DateTime visibleMonth;
  final DateTime selectedDate;
  final DateTime today;
  final ValueChanged<DateTime> onSelected;

  @override
  Widget build(BuildContext context) {
    final narrowDays = MaterialLocalizations.of(context).narrowWeekdays;
    final sundayFirstLabels = narrowDays;
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 10, 7, 9),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: context.colors.outlineVariant.withValues(alpha: .75)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              for (final label in sundayFirstLabels)
                Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: context.colors.onSurfaceVariant,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: dates.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              childAspectRatio: 1.18,
            ),
            itemBuilder: (context, index) {
              final date = dates[index];
              final inMonth = date.month == visibleMonth.month && date.year == visibleMonth.year;
              final selected = ScheduleCalendar.sameDay(date, selectedDate);
              final isToday = ScheduleCalendar.sameDay(date, today);
              final textColor = selected
                  ? context.colors.onPrimary
                  : inMonth
                      ? context.colors.onSurface
                      : context.colors.onSurfaceVariant.withValues(alpha: .42);
              return Center(
                child: Material(
                  color: selected ? context.colors.primary : Colors.transparent,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => onSelected(date),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: isToday && !selected
                            ? Border.all(color: context.colors.primary, width: 1.2)
                            : null,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '${date.day}',
                        style: TextStyle(
                          color: textColor,
                          fontSize: 11,
                          fontWeight: selected || isToday ? FontWeight.w900 : FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _EmptySchedule extends StatelessWidget {
  const _EmptySchedule({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 142),
      padding: const EdgeInsets.all(18),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: context.colors.outlineVariant),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.event_busy_rounded, size: 28, color: context.colors.onSurfaceVariant),
          const SizedBox(height: 8),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: context.colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _Lecture extends StatelessWidget {
  const _Lecture({required this.item, this.onTap});

  final ScheduleItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isRtl = l10n.locale.languageCode == 'ar';
    final details = <String>[
      if (item.room?.trim().isNotEmpty == true) '${l10n.t('room')} ${item.room!.trim()}',
      if (item.lecturer?.trim().isNotEmpty == true) item.lecturer!.trim(),
    ];
    final start = ScheduleCalendar.formatTime(
      item.startTime,
      amLabel: l10n.t('scheduleAm'),
      pmLabel: l10n.t('schedulePm'),
    );
    final end = ScheduleCalendar.formatTime(
      item.endTime,
      amLabel: l10n.t('scheduleAm'),
      pmLabel: l10n.t('schedulePm'),
    );
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.outlineVariant),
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
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: context.colors.primary.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(Icons.menu_book_rounded, color: context.colors.primary, size: 21),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: isRtl ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.subjectName,
                      textAlign: isRtl ? TextAlign.end : TextAlign.start,
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                    if (details.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        details.join(' • '),
                        textAlign: isRtl ? TextAlign.end : TextAlign.start,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 9.5, color: context.colors.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 9),
              Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    start,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 10.5, color: context.colors.primary, fontWeight: FontWeight.w900),
                  ),
                  Text(
                    end,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 10, color: context.colors.onSurfaceVariant, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
