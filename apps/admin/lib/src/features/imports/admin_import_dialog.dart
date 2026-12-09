import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';

import '../../api_service.dart';
import 'admin_import_parser.dart';

class AdminImportDialog extends StatefulWidget {
  const AdminImportDialog({
    super.key,
    required this.api,
    required this.kind,
    required this.departments,
    required this.semesters,
    this.subjects = const [],
  });

  final ApiService api;
  final String kind;
  final List<Map<String, dynamic>> departments;
  final List<Map<String, dynamic>> semesters;
  final List<Map<String, dynamic>> subjects;

  static Future<bool> show(
    BuildContext context, {
    required ApiService api,
    required String kind,
    required List<Map<String, dynamic>> departments,
    required List<Map<String, dynamic>> semesters,
    List<Map<String, dynamic>> subjects = const [],
  }) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AdminImportDialog(
          api: api,
          kind: kind,
          departments: departments,
          semesters: semesters,
          subjects: subjects,
        ),
      ) ??
      false;

  @override
  State<AdminImportDialog> createState() => _AdminImportDialogState();
}

class _AdminImportDialogState extends State<AdminImportDialog> {
  List<Map<String, dynamic>> _sourceRows = [];
  List<Map<String, dynamic>> _previewRows = [];
  Map<String, dynamic> _summary = {};
  String? _fileName;
  String? _error;
  Map<String, dynamic>? _committed;
  bool _busy = false;
  String? _busyLabel;

  String get _title => widget.kind == 'students' ? 'استيراد الطلاب' : 'استيراد الجداول الدراسية';

  Future<void> _pickAndPreview() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['csv', 'xlsx'],
        withData: true,
        allowMultiple: false,
      );
      if (picked == null || picked.files.isEmpty || !mounted) { return; }
      final file = picked.files.single;
      final bytes = file.bytes;
      setState(() {
        _error = null;
        _previewRows = [];
        _summary = {};
        _sourceRows = [];
        _committed = null;
        _fileName = file.name;
      });
      if (bytes == null) {
        setState(() => _error = 'تعذرت قراءة الملف من الجهاز. اختر الملف مرة أخرى.');
        return;
      }
      setState(() {
        _busy = true;
        _busyLabel = 'جارٍ تحليل الملف محلياً…';
      });
      final request = AdminImportParseRequest(
        bytes: bytes,
        filename: file.name,
        kind: widget.kind,
        departments: widget.departments,
        semesters: widget.semesters,
        subjects: widget.subjects,
      );
      final extension = file.name.toLowerCase().split('.').last;
      // XLSX decoding is CPU-heavy; large CSV files also leave the UI isolate.
      // Small CSVs stay synchronous to avoid isolate startup overhead.
      final rows = extension == 'xlsx' || bytes.length >= 512 * 1024
          ? await compute<AdminImportParseRequest, List<Map<String, dynamic>>>(
              parseAdminImportInBackground,
              request,
              debugLabel: 'admin-import-parse',
            )
          : parseAdminImportInBackground(request);
      if (!mounted) { return; }
      setState(() => _sourceRows = rows);
    } catch (error) {
      if (mounted) { setState(() => _error = 'تعذرت قراءة الملف أو معاينته: $error'); }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
    if (mounted && _sourceRows.isNotEmpty) await _previewSourceRows();
  }

  Future<void> _previewSourceRows() async {
    if (_sourceRows.isEmpty || _busy) { return; }
    setState(() {
      _busy = true;
      _busyLabel = 'جارٍ إرسال البيانات لمعاينة الخادم…';
      _error = null;
      _previewRows = [];
      _summary = {};
      _committed = null;
    });
    try {
      final response = await widget.api.previewAdminImport(widget.kind, _sourceRows);
      if (!mounted) { return; }
      final returnedRows = response['rows'];
      setState(() {
        _previewRows = returnedRows is List
            ? returnedRows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
            : [];
        _summary = response['summary'] is Map
            ? Map<String, dynamic>.from(response['summary'] as Map)
            : {};
      });
      if (_previewRows.isEmpty) { setState(() => _error = 'لم يُرجع الخادم نتيجة معاينة صالحة.'); }
    } catch (error) {
      if (mounted) { setState(() => _error = 'تعذرت معاينة الملف: $error'); }
    } finally {
      if (mounted) { setState(() { _busy = false; _busyLabel = null; }); }
    }
  }

  Future<void> _commit() async {
    final ready = _number('ready');
    if (ready <= 0 || _sourceRows.isEmpty) { return; }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد الاستيراد'),
        content: Text(
          'سيتم استيراد $ready سجل صالح فقط. سيتم تخطي '
          '${_number('duplicate') + _number('conflict') + _number('invalid')} سجل مكرر أو متعارض أو غير صالح. '
          'يعيد الخادم التحقق من البيانات قبل الحفظ.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('مراجعة')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('اعتماد السجلات الصالحة')),
        ],
      ),
    );
    if (confirmed != true || !mounted) { return; }
    setState(() { _busy = true; _busyLabel = 'جارٍ اعتماد السجلات لدى الخادم…'; _error = null; });
    try {
      final result = await widget.api.commitAdminImport(widget.kind, _sourceRows);
      if (!mounted) { return; }
      setState(() => _committed = result);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'تعذر تنفيذ الاستيراد: $error. راجع البيانات ثم أعد المعاينة قبل المحاولة مجدداً.';
          _previewRows = [];
          _summary = {};
        });
      }
    } finally {
      if (mounted) { setState(() { _busy = false; _busyLabel = null; }); }
    }
  }

  int _number(String key) => int.tryParse(_summary[key]?.toString() ?? '') ?? 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 700;
    return AlertDialog(
      title: Row(children: [
        const Icon(Icons.drive_folder_upload_outlined),
        const SizedBox(width: 10),
        Expanded(child: Text(_title)),
      ]),
      content: SizedBox(
        width: wide ? 820 : double.maxFinite,
        child: _committed != null
            ? _buildCommitted(theme)
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('يدعم CSV وXLSX. الحد الأقصى 250 صف بيانات و8 ميجابايت للملف.'),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _pickAndPreview,
                      icon: const Icon(Icons.upload_file_outlined),
                      label: Text(_fileName == null ? 'اختيار ملف ومعاينته' : 'اختيار ملف آخر'),
                    ),
                    if (_fileName != null) Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('الملف: $_fileName · ${_sourceRows.length} صف'),
                    ),
                    if (_sourceRows.isNotEmpty && _previewRows.isEmpty && !_busy)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          onPressed: _previewSourceRows,
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة المعاينة'),
                        ),
                      ),
                    if (_busy) Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_busyLabel != null) ...[
                            Text(_busyLabel!, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                            const SizedBox(height: 8),
                          ],
                          const LinearProgressIndicator(),
                        ],
                      ),
                    ),
                    if (_error != null) Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                    ),
                    if (_previewRows.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        _summaryChip('صالحة', _number('ready'), theme.colorScheme.primary),
                        _summaryChip('مكررة', _number('duplicate'), theme.colorScheme.secondary),
                        _summaryChip('متعارضة', _number('conflict'), theme.colorScheme.tertiary),
                        _summaryChip('غير صالحة', _number('invalid'), theme.colorScheme.error),
                      ]),
                      const SizedBox(height: 10),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 360),
                        decoration: BoxDecoration(
                          border: Border.all(color: theme.colorScheme.outlineVariant),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _previewRows.length,
                          separatorBuilder: (_, __) => Divider(height: 1, color: theme.colorScheme.outlineVariant),
                          itemBuilder: (context, index) => _previewRow(_previewRows[index], theme),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text('سيتم حفظ السجلات الصالحة فقط. لا تُعدّل السجلات الموجودة ولا تُحذف أي بيانات.'),
                    ],
                  ],
                ),
              ),
      ),
      actions: _committed != null
          ? [FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إنهاء'))]
          : [
              TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('إغلاق')),
              FilledButton.icon(
                onPressed: _busy || _number('ready') == 0 ? null : _commit,
                icon: const Icon(Icons.check_circle_outline),
                label: Text('استيراد ${_number('ready')} سجل'),
              ),
            ],
    );
  }

  Widget _buildCommitted(ThemeData theme) {
    final inserted = int.tryParse(_committed?['inserted']?.toString() ?? '') ?? 0;
    final skipped = int.tryParse(_committed?['skipped']?.toString() ?? '') ?? 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(inserted > 0 ? Icons.task_alt : Icons.info_outline, size: 52, color: theme.colorScheme.primary),
        const SizedBox(height: 12),
        Text(inserted > 0 ? 'اكتمل الاستيراد' : 'لم تتم إضافة سجلات', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Text('تمت إضافة $inserted سجل، وتخطي $skipped سجل.'),
      ],
    );
  }

  Widget _summaryChip(String title, int count, Color color) => Chip(
    avatar: CircleAvatar(backgroundColor: color, radius: 5),
    label: Text('$title: $count'),
  );

  Widget _previewRow(Map<String, dynamic> row, ThemeData theme) {
    final status = row['status']?.toString() ?? 'invalid';
    final color = switch (status) {
      'ready' => theme.colorScheme.primary,
      'duplicate' => theme.colorScheme.secondary,
      'conflict' => theme.colorScheme.tertiary,
      _ => theme.colorScheme.error,
    };
    final label = switch (status) {
      'ready' => 'صالحة',
      'duplicate' => 'مكررة',
      'conflict' => 'تعارض',
      _ => 'غير صالحة',
    };
    final issues = row['issues'] is List
        ? (row['issues'] as List).whereType<Map>().map((item) => item['message']?.toString() ?? '').where((text) => text.isNotEmpty).join(' · ')
        : '';
    return ListTile(
      dense: true,
      leading: CircleAvatar(radius: 16, backgroundColor: color.withValues(alpha: 0.12), child: Text('${row['rowNumber'] ?? ''}', style: TextStyle(color: color, fontSize: 11))),
      title: Text(row['label']?.toString() ?? 'سجل دون اسم', maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: issues.isEmpty ? null : Text(issues, maxLines: 3, overflow: TextOverflow.ellipsis),
      trailing: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
    );
  }
}
