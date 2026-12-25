import 'package:material_ui/material_ui.dart';
import '../../design_system/app_feedback.dart';
import '../../design_system/admin_skeletons.dart';

import '../../api_service.dart';

class EinoMonitorPage extends StatefulWidget {
  const EinoMonitorPage({super.key, required this.api});
  final ApiService api;

  @override
  State<EinoMonitorPage> createState() => _EinoMonitorPageState();
}

class _EinoMonitorPageState extends State<EinoMonitorPage> {
  int _hours = 24;
  bool _loading = false;
  String? _error;
  Map<String, dynamic> _data = {};
  Map<String, dynamic> _queueData = {};
  String? _queueError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
      : <Map<String, dynamic>>[];

  int _int(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      // Usage and queue status are separate so an unapplied queue migration
      // does not hide the existing Eino telemetry dashboard.
      final result = await widget.api.get('/admin/security/eino-usage?hours=$_hours');
      Map<String, dynamic> queue = {};
      String? queueError;
      try {
        queue = await widget.api.get('/admin/eino/index-queue');
      } catch (error) {
        queueError = error.toString();
      }
      if (mounted) { setState(() {
        _data = result['data'] is Map
            ? Map<String, dynamic>.from(result['data'] as Map)
            : result;
        _queueData = queue['data'] is Map
            ? Map<String, dynamic>.from(queue['data'] as Map)
            : queue;
        _queueError = queueError;
      }); }
    } catch (error) {
      if (mounted) { setState(() => _error = error.toString()); }
    } finally {
      if (mounted) { setState(() => _loading = false); }
    }
  }

  Future<void> _retryIndex(String materialId) async {
    try {
      await widget.api.post('/admin/eino/materials/${Uri.encodeComponent(materialId)}/index');
      if (!mounted) { return; }
      AdminFeedback.show(context, message: 'أُعيدت إضافة الملف إلى قائمة الفهرسة.', type: AdminFeedbackType.success);
      await _load();
    } catch (error) {
      if (mounted) { AdminFeedback.show(context, message: 'تعذرت إعادة الفهرسة: $error', type: AdminFeedbackType.error); }
    }
  }

  String _indexStatusLabel(String? value) => switch (value) {
        'queued' => 'بانتظار المعالجة',
        'processing' => 'قيد المعالجة',
        'done' => 'مفهرس',
        'failed' => 'فشل',
        'cancelled' => 'ملغى',
        _ => value ?? 'غير معروف',
      };

  Widget _metric(String title, String value, IconData icon) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon),
              const SizedBox(height: 10),
              Text(value, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(title, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      );

  String _budgetUnit(dynamic value) => switch (value?.toString()) {
        '4k_context_chars' => 'وحدة سياق (نحو 4 آلاف حرف)',
        'MiB_image' => 'ميغابايت صور',
        'MiB_file' => 'ميغابايت ملفات',
        'MiB_audio' => 'ميغابايت صوت',
        'characters' => 'حرف',
        _ => value?.toString() ?? 'وحدة',
      };

  @override
  Widget build(BuildContext context) {
    final summary = _rows(_data['summary']);
    final buckets = _rows(_data['buckets']);
    final providerSummary = _rows(_data['providerSummary']);
    final detailBuckets = _rows(_data['detailBuckets']);
    final capabilityBudgets = _rows(_data['capabilityBudgets']);
    final total = summary.fold<int>(0, (sum, row) => sum + _int(row['eventCount']));
    final totalLatency = buckets.fold<int>(0, (sum, row) => sum + _int(row['totalLatencyMs']));
    final average = total == 0 ? 0 : (totalLatency / total).round();
    final limits = _data['limits'] is Map ? Map<String, dynamic>.from(_data['limits'] as Map) : <String, dynamic>{};

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(20), children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('مراقبة إينو', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 5),
            const Text('استخدام وأداء Eino حسب نوع الحدث والدور، دون عرض نصوص المحادثات أو معرفات الطلاب.'),
          ])),
          IconButton(onPressed: _loading ? null : _load, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
        ]),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1, label: Text('ساعة')),
              ButtonSegment(value: 24, label: Text('24 ساعة')),
              ButtonSegment(value: 72, label: Text('3 أيام')),
              ButtonSegment(value: 168, label: Text('7 أيام')),
            ],
            selected: {_hours},
            onSelectionChanged: _loading ? null : (selection) { setState(() => _hours = selection.first); _load(); },
          ),
        ),
        if (_error != null)
          Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('تعذر تحميل بيانات مراقبة إينو: $_error'),
            Align(alignment: AlignmentDirectional.centerEnd, child: TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة'))),
          ]))),
        if (_loading && _data.isEmpty) const AdminListSkeleton(count: 4),
        if (!_loading && _error == null && _data.isEmpty)
          const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('لم يُرجع الخادم بيانات مراقبة لهذه الفترة.'))),
        if (_data.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(children: [
            _metric('الأحداث المسجلة', '$total', Icons.query_stats_outlined),
            const SizedBox(width: 8),
            _metric('متوسط زمن الاستجابة', '$average ms', Icons.speed_outlined),
          ]),
          const SizedBox(height: 16),
          Text('ملخص أنواع الأحداث', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (summary.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('لا توجد أحداث مسجلة في الفترة المحددة.'))),
          for (final row in summary)
            Card(child: ListTile(
              leading: const Icon(Icons.bolt_outlined),
              title: Text('${row['eventType'] ?? 'حدث غير معروف'}'),
              subtitle: Text('الفئة: ${row['actorType'] ?? 'غير معروفة'} • متوسط زمن الاستجابة: ${_int(row['averageLatencyMs'])} ms'),
              trailing: Text('${_int(row['eventCount'])} حدث', style: const TextStyle(fontWeight: FontWeight.w700)),
            )),
          const SizedBox(height: 14),
          Text('الاستخدام حسب المهمة والمزوّد', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (providerSummary.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('تفصيل المزوّد والمهمة سيظهر للطلبات الجديدة بعد تطبيق ترحيل قاعدة البيانات.'))),
          for (final row in providerSummary)
            Card(child: ListTile(
              leading: const Icon(Icons.hub_outlined),
              title: Text('${row['capability'] ?? 'مهمة غير معروفة'} • ${row['provider'] ?? 'مزوّد غير معروف'}'),
              subtitle: Text('النموذج: ${row['model'] ?? '—'} • متوسط الاستجابة: ${_int(row['averageLatencyMs'])} ms • الحالة: ${row['status'] ?? '—'}'),
              isThreeLine: true,
              trailing: Text('${_int(row['eventCount'])} طلب', style: const TextStyle(fontWeight: FontWeight.w700)),
            )),
          const SizedBox(height: 14),
          Text('آخر الساعات حسب المزوّد (بيانات مجمّعة)', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (detailBuckets.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('لا توجد فترات مجمّعة بعد لتفصيل المزوّد.'))),
          for (final row in detailBuckets.take(40))
            Card(child: ListTile(
              leading: const Icon(Icons.schedule_outlined),
              title: Text('${row['capability'] ?? '—'} • ${row['provider'] ?? '—'} / ${row['model'] ?? '—'}'),
              subtitle: Text('${row['bucketStartedAt'] ?? 'وقت غير معروف'} • ${row['status'] ?? '—'} • آخر حدث ${row['lastEventAt'] ?? '—'}'),
              isThreeLine: true,
              trailing: Text('${_int(row['eventCount'])} طلب\n${_int(row['averageLatencyMs'])} ms', textAlign: TextAlign.end),
            )),
          const SizedBox(height: 14),
          Text('آخر الساعات المسجلة', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (buckets.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('لا توجد بيانات زمنية متاحة.'))),
          for (final row in buckets.take(100))
            Card(child: ListTile(
              leading: const Icon(Icons.schedule_outlined),
              title: Text('${row['eventType'] ?? 'حدث غير معروف'} • ${row['actorType'] ?? 'غير معروف'}'),
              subtitle: Text('${row['bucketStartedAt'] ?? 'وقت غير معروف'}\nآخر حدث: ${row['lastEventAt'] ?? '—'}'),
              isThreeLine: true,
              trailing: Text('${_int(row['eventCount'])} حدث\n${row['totalLatencyMs'] ?? 0} ms', textAlign: TextAlign.end),
            )),
          const SizedBox(height: 14),
          Text('الميزانية اليومية حسب القدرة', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (capabilityBudgets.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('لا تتوفر بيانات ميزانيات القدرات بعد.'))),
          for (final row in capabilityBudgets)
            Card(child: ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text('${row['capability'] ?? '—'}'),
              subtitle: Text('الوحدة: ${_budgetUnit(row['unit'])} • المتبقي: ${_int(row['remaining'])}'),
              trailing: Text('${_int(row['used'])} / ${_int(row['limit'])}', style: const TextStyle(fontWeight: FontWeight.w800)),
            )),
          const SizedBox(height: 14),
          Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('حدود الاستخدام العامة', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text('حد الوحدات: ${limits['window'] ?? '—'} وحدة خلال ${limits['windowSeconds'] ?? '—'} ثانية.'),
            Text('حد الطلبات المجانية/العامة: ${limits['requestWindow'] ?? '—'} طلب خلال ${limits['windowSeconds'] ?? '—'} ثانية.'),
            Text('الحد اليومي للطالب: ${limits['studentDaily'] ?? '—'} وحدة.'),
            Text('الحد اليومي للزائر: ${limits['guestDaily'] ?? '—'} وحدة.'),
            Text('الحد اليومي العام: ${limits['globalDaily'] ?? '—'} وحدة.'),
          ]))),
          const SizedBox(height: 16),
          Text('فهرسة ملفات PDF الأكاديمية', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text('الملفات التي فُهرست قبل دعم أرقام الصفحات ستظل مصادرها ظاهرة دون رقم صفحة حتى إعادة فهرستها من إدارة المواد.'),
          const SizedBox(height: 8),
          if (_queueError != null)
            Card(child: Padding(padding: const EdgeInsets.all(14), child: Text('تعذرت قراءة قائمة الفهرسة: $_queueError'))),
          if (_queueData.isNotEmpty) ...[
            Builder(builder: (context) {
              final counts = _queueData['counts'] is Map
                  ? Map<String, dynamic>.from(_queueData['counts'] as Map)
                  : <String, dynamic>{};
              final usage = _queueData['dailyUsage'] is Map
                  ? Map<String, dynamic>.from(_queueData['dailyUsage'] as Map)
                  : <String, dynamic>{};
              final daily = _queueData['dailyLimits'] is Map
                  ? Map<String, dynamic>.from(_queueData['dailyLimits'] as Map)
                  : <String, dynamic>{};
              final items = _rows(_queueData['recent']);
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  _metric('بانتظار المعالجة', '${_int(counts['queued'])}', Icons.hourglass_bottom_rounded),
                  const SizedBox(width: 8),
                  _metric('قيد المعالجة', '${_int(counts['processing'])}', Icons.sync_rounded),
                  const SizedBox(width: 8),
                  _metric('فشلت', '${_int(counts['failed'])}', Icons.error_outline_rounded),
                ]),
                Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('ميزانية اليوم (${usage['day'] ?? 'UTC'})', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text('الصفحات: ${_int(usage['pagesProcessed'])} / ${_int(daily['pages'])}'),
                  LinearProgressIndicator(value: _int(daily['pages']) <= 0 ? 0 : (_int(usage['pagesProcessed']) / _int(daily['pages'])).clamp(0.0, 1.0)),
                  const SizedBox(height: 8),
                  Text('الملفات: ${_int(usage['documentsProcessed'])} / ${_int(daily['documents'])} • الأحرف المستخرجة: ${_int(usage['charactersExtracted'])}'),
                  Text('عمق القائمة: ${_int(_queueData['queueDepth'])} / ${_int(_queueData['queueLimit'])} • ملفات في كل دورة: ${_int(daily['batchSize'])}'),
                  const SizedBox(height: 6),
                  const Text('يُوقف المجدول بدء ملفات جديدة عند بلوغ الميزانية. قد يتجاوز مجموع الصفحات الحد بمقدار ملف واحد قيد المعالجة، لأن عدد الصفحات الدقيق يصل بعد استجابة OCR.'),
                ]))),
                const SizedBox(height: 8),
                if (items.isEmpty)
                  const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('قائمة الفهرسة فارغة.'))),
                for (final row in items)
                  Card(child: ListTile(
                    leading: Icon(row['status'] == 'done' ? Icons.check_circle_outline : row['status'] == 'failed' ? Icons.error_outline : Icons.picture_as_pdf_outlined),
                    title: Text('${row['title'] ?? row['materialId'] ?? 'ملف PDF'}', maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${_indexStatusLabel(row['status']?.toString())} • محاولات: ${_int(row['attempts'])} • صفحات مفهرسة: ${_int(row['pagesIndexed'])}${row['pagesEstimated'] == true ? ' (تقديري)' : ''}\n${row['lastError'] ?? row['updatedAt'] ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis),
                    isThreeLine: true,
                    trailing: row['status'] == 'failed' && _queueData['canManageIndexing'] == true
                        ? IconButton(tooltip: 'إعادة المحاولة', onPressed: () => _retryIndex(row['materialId'].toString()), icon: const Icon(Icons.refresh_rounded))
                        : null,
                  )),
              ]);
            }),
          ],
          const SizedBox(height: 8),
          const Text('الخصوصية: بيانات المراقبة مجمّعة ولا تتضمن نصوص المحادثات أو معرفات الطلاب أو عناوين IP.'),
        ],
      ]),
    );
  }
}
