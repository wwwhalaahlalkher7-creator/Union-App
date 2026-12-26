import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:showcaseview/showcaseview.dart';

import '../../shared/widgets/eino_tour_targets.dart';

import '../../shared/widgets/trinex_refresh.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/errors/error_message.dart';
import '../../core/errors/app_error.dart';
import '../../data/models/notification_item.dart';
import '../../data/repositories/notifications_repository.dart';
import '../../core/di/app_dependencies.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/app_state_view.dart';
import '../../shared/widgets/login_required_card.dart';
import '../../shared/widgets/list_skeleton.dart';
import '../../shared/widgets/app_feedback.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  NotificationsRepository? _repository;
  Future<List<NotificationItem>>? _future;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      _repository = AppDependencies.instance.notifications;
      final future = _repository!.list();
      setState(() => _future = future);
      unawaited(_markAllReadOnEntry(future));
    } catch (error, stackTrace) {
      if (mounted) {
        setState(() => _future = Future.error(error, stackTrace));
      }
    }
  }



  Future<void> _reload() async {
    final repo = _repository;
    if (repo == null) return;
    final future = repo.list();
    setState(() => _future = future);
    await future;
  }

  Future<void> _markAllReadOnEntry(Future<List<NotificationItem>> future) async {
    final repo = _repository;
    if (repo == null) return;
    try {
      final items = await future;
      final unread = items.where((item) => !item.isRead).map((item) => item.id).toList(growable: false);
      if (unread.isEmpty) return;
      await repo.markRead(unread);
      if (mounted) setState(() => _future = repo.list());
    } catch (_) {
      // The list itself displays any load failure; read-state update can be retried on refresh.
    }
  }


  void _openNotification(NotificationItem item) {
    if ((item.contentType == 'chat_message' || item.category == 'chat_report') && (item.contentId?.isNotEmpty ?? false)) {
      context.push('/general-chat?messageId=${Uri.encodeComponent(item.contentId!)}');
      return;
    }
    if (item.contentType == 'achievement' && (item.contentId?.isNotEmpty ?? false)) {
      context.push('/media/detail?type=achievement&id=${Uri.encodeComponent(item.contentId!)}');
      return;
    }
    if (item.contentType == 'schedule' || item.category == 'schedule') {
      context.push('/schedule');
      return;
    }
    if (item.contentType == 'material' || item.category == 'material') {
      context.push('/materials');
      return;
    }
    if (item.contentType == 'news' && (item.contentId?.isNotEmpty ?? false)) {
      context.push('/media/detail?type=news&id=${Uri.encodeComponent(item.contentId!)}');
      return;
    }
    if (item.contentType == 'activity' && (item.contentId?.isNotEmpty ?? false)) {
      context.push('/media/detail?type=activity&id=${Uri.encodeComponent(item.contentId!)}');
      return;
    }
    showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
      title: Text(item.title), content: SingleChildScrollView(child: Text(item.body)),
      actions: [TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('إغلاق'))],
    ));
  }

  Future<void> _deleteNotification(NotificationItem item) async {
    final repo = _repository;
    if (repo == null) return;
    final action = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.delete_outline_rounded, color: Colors.red),
          title: const Text('حذف'),
          onTap: () => Navigator.of(sheetContext).pop(true),
        ),
      ),
    );
    if (action != true) return;
    try {
      await repo.delete(item.id);
      if (mounted) setState(() => _future = repo.list());
    } catch (error) {
      if (!mounted) return;
      AppFeedback.show(context, message: ErrorMessage.from(context, error, fallbackKey: 'genericError'), type: AppFeedbackType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('notifications')),
        actions: [
          IconButton(
            tooltip: l10n.t('refresh'),
            onPressed: _repository == null ? null : _reload,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<List<NotificationItem>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting || _future == null) {
            return const ListSkeleton(count: 5);
          }
          if (snapshot.hasError) {
            final Object e = snapshot.error ?? Exception('Unknown error');
            if (e is ApiException && (e.kind == ApiErrorKind.auth || e.code == 'AUTH_REQUIRED')) return const LoginRequiredCard();
            return AppStateView.error(
              icon: Icons.cloud_off_rounded,
              message: ErrorMessage.from(
                context,
                e,
                fallbackKey: 'connectionFailed',
              ),
              retry: e is ApiException && !e.retryable ? null : _reload,
            );
          }

          final all = snapshot.data ?? const <NotificationItem>[];
          final items = all;
          return TrinexRefresh(
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsetsDirectional.fromSTEB(14.72, 7.36, 14.72, 33.12),
              children: [
                Showcase(key: einoNotificationsSummaryKey, title: 'ملخص الإشعارات', description: 'عدد الإشعارات غير المقروءة يظهر هنا.', child: _UnreadSummary(items: all)),
                const SizedBox(height: 14),
                if (items.isEmpty)
                  AppStateView.empty(
                    icon: Icons.notifications_off_outlined,
                    message: l10n.t('noData'),
                    compact: true,
                  )
                else
                  for (var index = 0; index < items.length; index++) ...[
                    if (index == 0)
                      Showcase(
                        key: einoNotificationsListKey,
                        title: 'قائمة الإشعارات',
                        description: 'افتح الإشعار للقراءة أو اضغط مطولاً لحذفه.',
                        child: GestureDetector(
                          onTap: () => _openNotification(items[index]),
                          onLongPress: () => _deleteNotification(items[index]),
                          child: _NotificationCard(item: items[index]),
                        ),
                      )
                    else
                      GestureDetector(
                        onTap: () => _openNotification(items[index]),
                        onLongPress: () => _deleteNotification(items[index]),
                        child: _NotificationCard(item: items[index]),
                      ),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _UnreadSummary extends StatelessWidget {
  const _UnreadSummary({required this.items});
  final List<NotificationItem> items;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final unread = items.where((item) => !item.isRead).length;
    final cs = Theme.of(context).colorScheme;
    return AppCard(
      padding: const EdgeInsets.all(16.56),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(15.3)),
            child: Icon(Icons.notifications_active_rounded, color: cs.onPrimaryContainer),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.t('notificationsCenter'), style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 3),
                Text(l10n.t('unreadCount', {'count': '$unread'}), style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({required this.item});
  final NotificationItem item;

  String _formatDateTime(String value) {
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return value;
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$day/$month/${date.year}  $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final title = item.category == 'chat_report'
        ? l10n.t('chatReportNotificationTitle')
        : item.title;
    final body = item.category == 'chat_report'
        ? l10n.t('chatReportNotificationBody')
        : item.body;
    return AppCard(
      padding: const EdgeInsets.all(13.8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12.6),
            ),
            child: Icon(
              item.category == 'chat_report' ? Icons.flag_rounded : item.category == 'schedule' ? Icons.calendar_month_rounded : item.category == 'material' ? Icons.menu_book_rounded : item.category == 'achievement' ? Icons.emoji_events_rounded : (item.isRead ? Icons.notifications_none_rounded : Icons.campaign_rounded),
              color: item.category == 'chat_report' ? cs.error : item.category == 'schedule' ? cs.primary : item.category == 'material' ? cs.tertiary : item.category == 'achievement' ? cs.secondary : cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
                  ],
                ),
                const SizedBox(height: 6),
                Text(body, maxLines: 4, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium),
                if (item.publishAt?.isNotEmpty == true) ...[
                  const SizedBox(height: 7),
                  Text('النشر: ${_formatDateTime(item.publishAt!)}', style: Theme.of(context).textTheme.bodySmall),
                ],
                if (item.expiresAt?.isNotEmpty == true) ...[
                  const SizedBox(height: 4),
                  Text('انتهاء الصلاحية: ${_formatDateTime(item.expiresAt!)}', style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

