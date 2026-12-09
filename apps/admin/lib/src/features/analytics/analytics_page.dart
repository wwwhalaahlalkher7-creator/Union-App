import 'package:material_ui/material_ui.dart';
import '../../design_system/app_feedback.dart';
import '../../design_system/admin_skeletons.dart';

import '../../api_service.dart';
import '../../design_system/trinex_theme.dart';

class AnalyticsPage extends StatefulWidget {
  const AnalyticsPage({super.key, required this.api, this.canRetryNotifications = false});
  final ApiService api;
  final bool canRetryNotifications;

  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage> {
  bool _loading = false;
  String? _error;
  Map<String, dynamic> _data = {};
  bool _retryingNotifications = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  int _number(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;

  double _decimal(dynamic value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

  List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
      : <Map<String, dynamic>>[];

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final result = await widget.api.get('/admin/analytics/overview');
      if (mounted) { setState(() => _data = result); }
    } catch (error) {
      if (mounted) { setState(() => _error = error.toString()); }
    } finally {
      if (mounted) { setState(() => _loading = false); }
    }
  }

  Future<void> _retryFailedNotifications() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('إعادة محاولة الإشعارات الفاشلة؟'),
        content: const Text(
          'ستُعاد جدولة الإشعارات الفاشلة للأجهزة النشطة والإعلانات المنشورة فقط. '
          'ستُستثنى رموز الأجهزة غير المسجلة أو المعطلة.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('إعادة المحاولة')),
        ],
      ),
    );
    if (confirmed != true || !mounted) { return; }
    setState(() => _retryingNotifications = true);
    try {
      final result = await widget.api.post(
        '/admin/notifications/dispatch/retry-failed',
        body: const {'limit': 50},
      );
      if (!mounted) { return; }
      AdminFeedback.show(
        context,
        message: 'أُعيدت جدولة ${_number(result['retried'])} إشعاراً.',
        type: AdminFeedbackType.success,
      );
      await _load();
    } catch (error) {
      if (mounted) {
        AdminFeedback.show(context, message: 'تعذرت إعادة المحاولة: $error', type: AdminFeedbackType.error);
      }
    } finally {
      if (mounted) { setState(() => _retryingNotifications = false); }
    }
  }

  String _dateLabel(dynamic value) {
    final parsed = value == null ? null : DateTime.tryParse(value.toString());
    if (parsed == null) { return 'غير متاح'; }
    final local = parsed.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
  }

  String _driveStatus(dynamic value) => switch (value?.toString()) {
    'success' => 'ناجحة',
    'failed' => 'فاشلة',
    'running' => 'قيد التنفيذ',
    _ => 'غير معروفة',
  };

  String _queueStatus(dynamic value) => switch (value?.toString()) {
    'pending' => 'قيد الانتظار',
    'delivered' => 'تم التسليم',
    'failed' => 'فشل',
    _ => value?.toString() ?? 'غير معروف',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final counts = (_data['counts'] is Map)
        ? Map<String, dynamic>.from(_data['counts'] as Map)
        : <String, dynamic>{};
    final cards = <({String title, String key, IconData icon})>[
      (title: 'الطلاب', key: 'students', icon: Icons.school_outlined),
      (title: 'الطلاب النشطون', key: 'activeStudents', icon: Icons.verified_user_outlined),
      (title: 'حسابات الموظفين', key: 'staffUsers', icon: Icons.manage_accounts_outlined),
      (title: 'الأخبار', key: 'contentNews', icon: Icons.article_outlined),
      (title: 'الفعاليات', key: 'contentEvents', icon: Icons.event_outlined),
      (title: 'الإنجازات', key: 'contentAchievements', icon: Icons.emoji_events_outlined),
      (title: 'المواد النشطة', key: 'activeMaterials', icon: Icons.menu_book_outlined),
      (title: 'صفوف الجداول', key: 'scheduleRows', icon: Icons.calendar_month_outlined),
      (title: 'التعليقات', key: 'comments', icon: Icons.forum_outlined),
      (title: 'عناصر السوق', key: 'marketItems', icon: Icons.storefront_outlined),
      (title: 'البلاغات', key: 'feedbackReports', icon: Icons.report_outlined),
      (title: 'بلاغات الدردشة', key: 'chatReports', icon: Icons.chat_bubble_outline),
    ];
    final probe = _data['databaseProbe'] is Map
        ? Map<String, dynamic>.from(_data['databaseProbe'] as Map)
        : <String, dynamic>{};
    final auditDaily = _rows(_data['auditDaily']);
    final auditByResource = _rows(_data['auditByResource']);
    final authFailures = _rows(_data['authFailures']);
    final driveSync = _rows(_data['driveSync']);
    final driveLatest = _data['driveSyncLatest'] is Map
        ? Map<String, dynamic>.from(_data['driveSyncLatest'] as Map)
        : <String, dynamic>{};
    final notifications = _data['notifications'] is Map
        ? Map<String, dynamic>.from(_data['notifications'] as Map)
        : <String, dynamic>{};
    final notificationTargets = notifications['targets30d'] is Map
        ? Map<String, dynamic>.from(notifications['targets30d'] as Map)
        : <String, dynamic>{};
    final pushQueue = _rows(notifications['pushQueue']);
    final failedPush = _rows(notifications['failedPush']);
    final retryableFailedPush = _number(notifications['retryableFailed']);
    final r2Quota = _data['r2Quota'] is Map
        ? Map<String, dynamic>.from(_data['r2Quota'] as Map)
        : <String, dynamic>{};
    final d1Queries = _rows(probe['observedQueries']);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('مراقبة النظام', style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 5),
              const Text('بيانات تشغيلية تفيد التطوير: نمو الجداول، نشاط التدقيق، أحداث الدخول، ومزامنة Drive.'),
              if (_data['generatedAt'] != null)
                Padding(padding: const EdgeInsets.only(top: 5), child: Text('آخر تحديث: ${_data['generatedAt']}', style: theme.textTheme.bodySmall)),
              if (_data['requestId'] != null)
                Padding(padding: const EdgeInsets.only(top: 3), child: SelectableText('معرّف طلب المراقبة: ${_data['requestId']}', style: theme.textTheme.bodySmall)),
            ])),
            IconButton(onPressed: _loading ? null : _load, tooltip: 'تحديث البيانات', icon: const Icon(Icons.refresh)),
          ]),
          const SizedBox(height: 14),
          if (_loading && _data.isEmpty) const AdminListSkeleton(count: 5),
          if (_error != null) Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('تعذّر تحميل بيانات المراقبة: $_error'),
            Align(alignment: AlignmentDirectional.centerEnd, child: TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة'))),
          ]))),
          if (counts.isNotEmpty) LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= TrinexMetrics.gridWideBreakpoint
                ? 4
                : constraints.maxWidth >= TrinexMetrics.gridMediumBreakpoint
                    ? 3
                    : 2;
            final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
            return Wrap(spacing: 10, runSpacing: 10, children: [
              for (final card in cards)
                SizedBox(width: width, child: Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(card.icon, color: theme.colorScheme.primary, size: 23),
                  const SizedBox(height: 10),
                  Text('${_number(counts[card.key])}', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(card.title, style: theme.textTheme.bodySmall),
                ])))),
            ]);
          }),
          const SizedBox(height: 16),
          _SectionCard(title: 'فحص D1 التشخيصي', icon: Icons.storage_outlined, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _MetricLine(label: 'عدد الجداول المكتشفة', value: '${_number(probe['tableCount'])}'),
            _MetricLine(label: 'زمن استعلام الفحص (ms)', value: probe['probeDurationMs'] == null ? '—' : '${_number(probe['probeDurationMs'])}'),
            _MetricLine(label: 'الصفوف المقروءة في استعلام الفحص', value: probe['probeRowsRead'] == null ? '—' : '${_number(probe['probeRowsRead'])}'),
            _MetricLine(label: 'الصفوف المكتوبة في استعلام الفحص', value: probe['probeRowsWritten'] == null ? '—' : '${_number(probe['probeRowsWritten'])}'),
            if (d1Queries.isNotEmpty) ...[
              const Divider(height: 22),
              Text('أعلى استعلامات العدّ من حيث الصفوف المقروءة', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              for (final row in d1Queries)
                _MetricLine(
                  label: '${row['query'] ?? '—'} · قراءة ${row['rowsRead'] ?? '—'} · كتابة ${row['rowsWritten'] ?? '—'}',
                  value: row['durationMs'] == null ? '—' : '${row['durationMs']} ms',
                ),
            ],
            const SizedBox(height: 8),
            Text('${probe['note'] ?? 'لا تتوفر تفاصيل إضافية.'}', style: theme.textTheme.bodySmall),
          ])),
          const SizedBox(height: 12),
          _SectionCard(title: 'استهلاك وسعة R2 المدارة من التطبيق', icon: Icons.cloud_queue_outlined, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _MetricLine(label: 'التخزين المحجوز', value: '${(_number(r2Quota['storageBytes']) / (1024 * 1024)).toStringAsFixed(1)} MB / ${(_number(r2Quota['storageLimitBytes']) / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB'),
            LinearProgressIndicator(value: (_decimal(r2Quota['storagePercent']) / 100).clamp(0, 1).toDouble()),
            const SizedBox(height: 12),
            _MetricLine(label: 'عمليات الرفع Class A هذا الشهر', value: '${_number(r2Quota['classAUsed'])} / ${_number(r2Quota['classALimit'])}'),
            LinearProgressIndicator(value: (_decimal(r2Quota['classAPercent']) / 100).clamp(0, 1).toDouble()),
            const SizedBox(height: 8),
            Text(r2Quota['configured'] == true ? 'حاوية R2 مربوطة.' : 'حاوية R2 غير مهيأة في هذه البيئة.', style: theme.textTheme.bodySmall),
            Text('${r2Quota['note'] ?? 'لا تتوفر بيانات حصة التخزين.'}', style: theme.textTheme.bodySmall),
          ])),
          const SizedBox(height: 12),
          _SectionCard(title: 'حالة آخر مزامنة Google Drive', icon: Icons.cloud_sync_outlined, child: driveLatest.isEmpty
            ? const Text('لا توجد مزامنة مسجلة بعد.')
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _MetricLine(label: 'الحالة', value: _driveStatus(driveLatest['status'])),
                _MetricLine(label: 'بدأت', value: _dateLabel(driveLatest['startedAt'])),
                _MetricLine(label: 'انتهت', value: _dateLabel(driveLatest['finishedAt'])),
                _MetricLine(label: 'المدة', value: driveLatest['durationMs'] == null ? 'قيد التنفيذ / غير متاحة' : '${(_number(driveLatest['durationMs']) / 1000).toStringAsFixed(1)} ثانية'),
                _MetricLine(label: 'المجلدات / الملفات', value: '${_number(driveLatest['foldersSeen'])} / ${_number(driveLatest['filesSeen'])}'),
                _MetricLine(label: 'مواد أضيفت / عُطلت', value: '${_number(driveLatest['materialsUpserted'])} / ${_number(driveLatest['materialsDeactivated'])}'),
                if ((driveLatest['errorMessage'] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('تفاصيل الفشل: ${driveLatest['errorMessage']}', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                ],
              ])),
          const SizedBox(height: 12),
          _SectionCard(title: 'توصيل الإشعارات — Push', icon: Icons.notifications_active_outlined, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final row in pushQueue)
              _MetricLine(label: '${_queueStatus(row['status'])} · مؤجل مستحق ${_number(row['pendingDue'])}', value: '${_number(row['count'])}'),
            const Divider(height: 22),
            _MetricLine(label: 'أهداف الإشعار خلال 30 يوماً', value: '${_number(notificationTargets['targets'])}'),
            _MetricLine(label: 'تم التسليم / تمت القراءة', value: '${_number(notificationTargets['delivered'])} / ${_number(notificationTargets['read'])}'),
            _MetricLine(label: 'غير مقروءة', value: '${_number(notificationTargets['unread'])}'),
            if (failedPush.isNotEmpty) ...[
              const Divider(height: 22),
              Text('آخر الإشعارات الفاشلة', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              for (final row in failedPush.take(8))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(Icons.error_outline, color: theme.colorScheme.error),
                  title: Text('${row['announcementTitle'] ?? 'إشعار'}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${row['lastError'] ?? 'سبب غير محدد'} · محاولات ${_number(row['attempts'])}'),
                ),
            ] else
              const Text('لا توجد عمليات Push فاشلة حالياً.'),
            if (widget.canRetryNotifications && retryableFailedPush > 0) ...[
              const SizedBox(height: 8),
              Align(alignment: AlignmentDirectional.centerEnd, child: FilledButton.tonalIcon(
                onPressed: _retryingNotifications ? null : _retryFailedNotifications,
                icon: _retryingNotifications ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.replay),
                label: Text(_retryingNotifications ? 'جارٍ إعادة الجدولة…' : 'إعادة محاولة القابل للإعادة ($retryableFailedPush)'),
              )),
            ],
            const SizedBox(height: 6),
            Text('${notifications['note'] ?? ''}', style: theme.textTheme.bodySmall),
          ])),
          const SizedBox(height: 12),
          _CloudflareWorkerMonitor(api: widget.api),
          const SizedBox(height: 12),
          _SectionCard(title: 'نشاط سجل التدقيق — آخر 7 أيام', icon: Icons.receipt_long_outlined, child: _DailyBars(rows: auditDaily)),
          const SizedBox(height: 12),
          _SectionCard(title: 'أكثر العمليات الإدارية تكرارًا', icon: Icons.query_stats_outlined, child: auditByResource.isEmpty
            ? const Text('لا توجد عمليات تدقيق مسجلة خلال الفترة.')
            : Column(children: [for (final row in auditByResource) _MetricLine(label: '${row['resource'] ?? '—'} · ${row['action'] ?? '—'}', value: '${_number(row['count'])}') ])),
          const SizedBox(height: 12),
          _SectionCard(title: 'أحداث المصادقة — آخر 7 أيام', icon: Icons.lock_clock_outlined, child: authFailures.isEmpty
            ? const Text('لا توجد أحداث مصادقة مسجلة خلال الفترة.')
            : Column(children: [for (final row in authFailures) _MetricLine(label: '${row['event'] ?? '—'}', value: '${_number(row['count'])}') ])),
          const SizedBox(height: 12),
          _SectionCard(title: 'نتائج مزامنة Drive — آخر 30 يومًا', icon: Icons.cloud_sync_outlined, child: driveSync.isEmpty
            ? const Text('لا توجد عمليات مزامنة مسجلة خلال الفترة.')
            : Column(children: [for (final row in driveSync) _MetricLine(label: '${row['status'] ?? 'غير معروف'}', value: '${_number(row['count'])}') ])),
          const SizedBox(height: 16),
          const Text('حدود القياس: هذه بيانات التطبيق وقاعدة البيانات وسجل التدقيق. لا تمثل إجمالي طلبات Worker أو استهلاك CPU أو فاتورة حساب Cloudflare؛ هذه تتطلب ربط Cloudflare Analytics API أو Analytics Engine بشكل مستقل.'),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.icon, required this.child});
  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(child: Padding(
    padding: const EdgeInsets.all(16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(icon, size: 20), const SizedBox(width: 8), Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)))]),
      const SizedBox(height: 12),
      child,
    ]),
  ));
}

class _MetricLine extends StatelessWidget {
  const _MetricLine({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [Expanded(child: Text(label)), const SizedBox(width: 12), Text(value, style: const TextStyle(fontWeight: FontWeight.w800))]),
  );
}

class _DailyBars extends StatelessWidget {
  const _DailyBars({required this.rows});
  final List<Map<String, dynamic>> rows;
  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) { return const Text('لا توجد عمليات تدقيق مسجلة خلال الفترة.'); }
    final max = rows.map((row) => row['count'] is num ? (row['count'] as num).toInt() : 0).fold<int>(1, (a, b) => a > b ? a : b);
    return Column(children: [for (final row in rows) Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [Expanded(child: Text('${row['day'] ?? '—'}')), Text('${row['count'] ?? 0}', style: const TextStyle(fontWeight: FontWeight.w800))]),
        const SizedBox(height: 5),
        ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: (_number(row['count']) / max).clamp(0, 1).toDouble(), minHeight: 7)),
      ]),
    )]);
  }

  int _number(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;
}


class _CloudflareWorkerMonitor extends StatefulWidget {
  const _CloudflareWorkerMonitor({required this.api});
  final ApiService api;

  @override
  State<_CloudflareWorkerMonitor> createState() => _CloudflareWorkerMonitorState();
}

class _CloudflareWorkerMonitorState extends State<_CloudflareWorkerMonitor> {
  int _hours = 24;
  bool _loading = false;
  String? _error;
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  int _int(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;

  List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
      : <Map<String, dynamic>>[];

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final result = await widget.api.get('/admin/analytics/cloudflare-worker?hours=$_hours');
      if (mounted) { setState(() => _data = result); }
    } catch (error) {
      if (mounted) { setState(() => _error = error.toString()); }
    } finally {
      if (mounted) { setState(() => _loading = false); }
    }
  }

  String _cpu(Object? value) {
    if (value == null) { return '—'; }
    final us = value is num ? value.toDouble() : double.tryParse('$value');
    if (us == null) { return '—'; }
    if (us >= 1000) { return '${(us / 1000).toStringAsFixed(2)} ms'; }
    return '${us.toStringAsFixed(0)} µs';
  }

  @override
  Widget build(BuildContext context) {
    final summary = _data['summary'] is Map
        ? Map<String, dynamic>.from(_data['summary'] as Map)
        : <String, dynamic>{};
    final rows = _rows(_data['rows']);
    final configured = _data['configured'] == true;
    final theme = Theme.of(context);

    return _SectionCard(
      title: 'استهلاك Cloudflare Worker',
      icon: Icons.cloud_outlined,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('بيانات تشغيلية مباشرة من Cloudflare: عدد الطلبات والأخطاء والطلبات الفرعية ومئينات زمن CPU.'),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1, label: Text('ساعة')),
              ButtonSegment(value: 24, label: Text('24 ساعة')),
              ButtonSegment(value: 168, label: Text('7 أيام')),
              ButtonSegment(value: 720, label: Text('30 يومًا')),
            ],
            selected: {_hours},
            onSelectionChanged: _loading ? null : (value) { setState(() => _hours = value.first); _load(); },
          ),
        ),
        if (_loading && _data.isEmpty)
          const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text('تعذر تحميل بيانات Cloudflare: $_error'),
          Align(alignment: AlignmentDirectional.centerEnd, child: TextButton.icon(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة'))),
        ],
        if (!_loading && _error == null && !configured) ...[
          const SizedBox(height: 8),
          const Text('التكامل غير مفعّل بعد. أضف الأسرار CF_ANALYTICS_ACCOUNT_ID وCF_ANALYTICS_API_TOKEN إلى إعدادات النشر. استخدم رمزًا منفصلًا بأقل صلاحية لازمة: Account Analytics Read.'),
          const SizedBox(height: 6),
          Text('${_data['message'] ?? ''}', style: theme.textTheme.bodySmall),
        ],
        if (configured) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _MiniMetric(title: 'طلبات Worker', value: '${_int(summary['requests'])}', icon: Icons.sync_alt_outlined),
            _MiniMetric(title: 'أخطاء Worker', value: '${_int(summary['errors'])}', icon: Icons.error_outline),
            _MiniMetric(title: 'طلبات فرعية', value: '${_int(summary['subrequests'])}', icon: Icons.call_split_outlined),
            _MiniMetric(title: 'نسبة الأخطاء', value: '${summary['errorRatePercent'] ?? 0}%', icon: Icons.percent_outlined),
          ]),
          const SizedBox(height: 10),
          if (rows.isEmpty) const Text('لا توجد بيانات ضمن الفترة المحددة.'),
          for (final row in rows.take(50))
            Card(
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.monitor_heart_outlined),
                title: Text('${row['datetime'] ?? 'وقت غير متاح'}'),
                subtitle: Text('الحالة: ${row['status'] ?? '—'} • CPU P50: ${_cpu(row['cpuTimeP50'])} • CPU P99: ${_cpu(row['cpuTimeP99'])}'),
                isThreeLine: true,
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('طلبات ${_int(row['requests'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('أخطاء ${_int(row['errors'])}'),
                ]),
              ),
            ),
          const SizedBox(height: 6),
          Text('${_data['note'] ?? 'مقاييس تشغيلية وليست فاتورة Cloudflare.'}', style: theme.textTheme.bodySmall),
        ],
      ]),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({required this.title, required this.value, required this.icon});
  final String title;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 150,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 21, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 6),
              Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              Text(title, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      );
}
