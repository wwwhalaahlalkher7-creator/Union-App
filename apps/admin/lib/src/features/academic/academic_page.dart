import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../../design_system/admin_skeletons.dart';
import '../../design_system/app_feedback.dart';

import '../../api_service.dart';
import '../imports/admin_import_dialog.dart';

class AcademicPage extends StatefulWidget {
  const AcademicPage({super.key, required this.api, required this.initialTab, this.onOpenExams});
  final ApiService api;
  final int initialTab;
  final VoidCallback? onOpenExams;

  @override
  State<AcademicPage> createState() => _AcademicPageState();
}

class _AcademicPageState extends State<AcademicPage> with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _search = TextEditingController();
  final List<Map<String, dynamic>> _subjects = [];
  final List<Map<String, dynamic>> _materials = [];
  final List<Map<String, dynamic>> _schedules = [];
  final List<Map<String, dynamic>> _departments = [];
  final List<Map<String, dynamic>> _semesters = [];
  bool _loading = false;
  bool _syncing = false;
  String? _error;
  final Set<String> _selectedIds = <String>{};

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this, initialIndex: widget.initialTab == 2 ? 1 : 0);
    _tabs.addListener(() { if (!_tabs.indexIsChanging && mounted) { setState(() {}); } });
    _loadAll();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _rows(dynamic value) {
    if (value is List) { return value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList(); }
    if (value is Map && value['data'] is List) { return _rows(value['data']); }
    return [];
  }

  Future<List<Map<String, dynamic>>> _fetch(String path) async {
    final result = await widget.api.get(path);
    return _rows(result['data'] ?? result);
  }

  Future<List<Map<String, dynamic>>> _fetchAllAdminRows(String path) async {
    const pageSize = 100;
    final rows = <Map<String, dynamic>>[];
    var offset = 0;
    while (true) {
      final response = await widget.api.get('$path?limit=$pageSize&offset=$offset');
      final page = _rows(response['data'] ?? response);
      if (page.isEmpty) { break; }
      rows.addAll(page);
      final meta = response['meta'];
      final total = meta is Map ? int.tryParse(meta['total']?.toString() ?? '') : null;
      offset += page.length;
      if (page.length < pageSize || (total != null && offset >= total)) { break; }
    }
    return rows;
  }

  Future<void> _loadAll() async {
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        _fetch('/admin/subjects?limit=100'),
        _fetch('/admin/materials?limit=100'),
        _fetch('/admin/schedule?limit=100'),
        _fetch('/departments'),
        _fetch('/semesters'),
      ]);
      if (!mounted) { return; }
      setState(() {
        _replace(_subjects, results[0]);
        _replace(_materials, results[1]);
        _replace(_schedules, results[2]);
        _replace(_departments, results[3]);
        _replace(_semesters, results[4]);
      });
    } catch (e) {
      if (mounted) { setState(() => _error = e.toString()); }
    } finally {
      if (mounted) { setState(() => _loading = false); }
    }
  }

  void _replace(List<Map<String, dynamic>> target, List<Map<String, dynamic>> values) {
    target..clear()..addAll(values);
  }

  List<Map<String, dynamic>> get _activeRows {
    final rows = switch (_tabs.index) {
      0 => _subjects,
      _ => _schedules,
    };
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) { return rows; }
    return rows.where((row) => row.values.any((value) => value.toString().toLowerCase().contains(q))).toList();
  }

  String get _resource => _tabs.index == 0 ? 'subjects' : 'schedule';
  String get _title => _tabs.index == 0 ? 'المواد الدراسية' : 'الجداول الأكاديمية';

  bool get _selectionMode => _selectedIds.isNotEmpty;

  String _rowId(Map<String, dynamic> row) => row['id']?.toString() ?? '';

  void _toggleSelection(Map<String, dynamic> row) {
    final id = _rowId(row);
    if (id.isEmpty) { return; }
    setState(() {
      if (!_selectedIds.add(id)) { _selectedIds.remove(id); }
    });
  }

  void _startSelection(Map<String, dynamic> row) {
    final id = _rowId(row);
    if (id.isEmpty) { return; }
    setState(() => _selectedIds.add(id));
  }

  void _selectAllVisible() {
    setState(() {
      final ids = _activeRows.map(_rowId).where((id) => id.isNotEmpty).toSet();
      if (ids.isNotEmpty && _selectedIds.containsAll(ids)) {
        _selectedIds.removeAll(ids);
      } else {
        _selectedIds.addAll(ids);
      }
    });
  }

  void _clearSelection() => setState(_selectedIds.clear);

  Future<void> _deleteSelected() async {
    final visible = _activeRows.where((row) => _selectedIds.contains(_rowId(row))).toList();
    if (visible.isEmpty) { _clearSelection(); return; }
    final confirm = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('حذف السجلات المحددة؟'),
      content: Text('سيتم حذف ${visible.length} سجلًا من ${_tabs.index == 0 ? 'المواد الدراسية' : 'الجداول'} نهائيًا. قد يؤدي حذف مادة إلى حذف موادها/ملفاتها وجداولها المرتبطة.'),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حذف المحدد'))],
    ));
    if (confirm != true || !mounted) { return; }
    setState(() => _loading = true);
    var deleted = 0;
    final failed = <String>[];
    try {
      for (final row in visible) {
        final id = _rowId(row);
        try {
          await widget.api.delete('/admin/$_resource/$id');
          deleted++;
        } catch (error) {
          failed.add('${row['name_ar'] ?? row['title'] ?? id}: $error');
        }
      }
      _selectedIds.clear();
      await _loadAll();
      if (mounted) { _message(failed.isEmpty ? 'تم حذف $deleted سجلًا.' : 'حُذف $deleted سجلًا، وفشل ${failed.length}. راجع السجلات الفاشلة.', error: failed.isNotEmpty); }
    } finally {
      if (mounted) { setState(() { _loading = false; _selectedIds.clear(); }); }
    }
  }

  Future<void> _importSchedules() async {
    if (_departments.isEmpty || _semesters.isEmpty) {
      _message('تعذر الاستيراد لأن قوائم الأقسام أو الفصول غير متاحة.', error: true);
      return;
    }
    setState(() => _loading = true);
    try {
      // The list page is intentionally paged for responsiveness; imports need
      // the complete subject lookup catalogue to resolve every code or name.
      final importSubjects = (await _fetchAllAdminRows('/admin/subjects'))
          .where((subject) => subject['active'] == 1 || subject['active'] == true)
          .toList(growable: false);
      if (!mounted) { return; }
      if (importSubjects.isEmpty) {
        _message('لا توجد مواد نشطة يمكن ربط الجدول بها.', error: true);
        return;
      }
      final completed = await AdminImportDialog.show(
        context,
        api: widget.api,
        kind: 'schedules',
        departments: _departments,
        semesters: _semesters,
        subjects: importSubjects,
      );
      if (completed && mounted) { await _loadAll(); }
    } catch (error) {
      if (mounted) { _message('تعذر تحميل قوائم المواد للاستيراد: $error', error: true); }
    } finally {
      if (mounted) { setState(() => _loading = false); }
    }
  }

  Future<void> _syncDrive() async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('بدء مزامنة الملفات؟'),
      content: const Text('ستجلب المزامنة أحدث فهرس من Google Drive، وتضيف أو تحدّث مواد الفصول النشطة. المواد التي أزيلت من Drive قد تُعطّل داخل الفصول النشطة فقط. الفصول غير النشطة تُستبعد من فهرس Drive دون تعديل سجلاتها الأكاديمية أو موادها.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('بدء المزامنة'))],
    ));
    if (confirmed != true || !mounted) { return; }
    setState(() => _syncing = true);
    try {
      final response = await widget.api.post('/admin/drive/sync?nocache=1', timeout: const Duration(seconds: 235));
      if (!mounted) { return; }
      // Admin ApiService already unwraps the Worker `data` envelope.
      final data = response;
      final addedOrUpdated = int.tryParse(data['materialsUpserted']?.toString() ?? '') ?? 0;
      final removed = int.tryParse(data['materialsDeactivated']?.toString() ?? '') ?? 0;
      final ignoredSemesters = int.tryParse(data['ignoredSemesters']?.toString() ?? '') ?? 0;
      _message('اكتملت المزامنة: $addedOrUpdated مادة أُضيفت أو حُدّثت، $removed أُزيلت من الفصول النشطة، $ignoredSemesters فصل غير نشط أو غير مسجل استُبعد من الفهرس.');
      await _loadAll();
    } catch (e) {
      if (mounted) { _message('تعذرت المزامنة: $e', error: true); }
    } finally {
      if (mounted) { setState(() => _syncing = false); }
    }
  }

  void _message(String message, {bool error = false}) {
    AdminFeedback.show(context, message: message, type: error ? AdminFeedbackType.error : AdminFeedbackType.success);
  }

  Future<void> _createDriveFolder() async {
    if (_departments.isEmpty || _semesters.isEmpty) {
      _message('قائمة الأقسام أو الفصول الدراسية غير متاحة من الخادم.', error: true);
      return;
    }
    final name = TextEditingController();
    String? departmentId = _departments.first['id']?.toString();
    String? semesterId = _semesters.first['id']?.toString();
    String? localError;
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('إنشاء مجلد مادة في Drive'),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'اسم المادة / المجلد')),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: departmentId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'القسم الأكاديمي'),
                items: _departments.map((row) => DropdownMenuItem(value: row['id']?.toString(), child: Text('${row['name_ar'] ?? row['name'] ?? row['id']}'))).toList(),
                onChanged: (value) => setDialogState(() => departmentId = value),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: semesterId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'الفصل الدراسي'),
                items: _semesters.map((row) => DropdownMenuItem(value: row['id']?.toString(), child: Text('${row['name_ar'] ?? row['name'] ?? row['id']}'))).toList(),
                onChanged: (value) => setDialogState(() => semesterId = value),
              ),
              if (localError != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(localError!, style: TextStyle(color: Theme.of(dialogContext).colorScheme.error))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(onPressed: () {
              if (name.text.trim().isEmpty || departmentId == null || semesterId == null) {
                setDialogState(() => localError = 'أدخل الاسم واختر القسم والفصل.');
                return;
              }
              Navigator.pop(dialogContext, {'name': name.text.trim(), 'departmentId': departmentId!, 'semesterId': semesterId!});
            }, child: const Text('إنشاء')),
          ],
        ),
      ),
    );
    name.dispose();
    if (values == null || !mounted) { return; }
    setState(() => _syncing = true);
    try {
      await widget.api.post('/admin/drive/folders', body: values);
      _message('تم إنشاء مجلد المادة وتسجيله في الفهرس.');
      await _loadAll();
    } catch (e) {
      _message('تعذر إنشاء مجلد المادة: $e', error: true);
    } finally {
      if (mounted) { setState(() => _syncing = false); }
    }
  }

  Future<void> _edit([Map<String, dynamic>? item]) async {
    if (_tabs.index > 1) { return; }
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _AcademicEditor(
        resource: _resource,
        initial: item,
        subjects: _subjects,
        departments: _departments,
        semesters: _semesters,
      ),
    );
    if (result == null || !mounted) { return; }
    try {
      final id = item?['id']?.toString();
      if (id == null || id.isEmpty) {
        await widget.api.post('/admin/$_resource', body: result);
      } else if (_resource == 'subjects' && (item?['code']?.toString() ?? '').startsWith('DRIVE:FOLDER:')) {
        if (result['department_id']?.toString() != item?['department_id']?.toString() || result['semester_id']?.toString() != item?['semester_id']?.toString()) {
          _message('المجلد المزامن مرتبط بقسم وفصل محددين؛ لا يمكن نقلهما من هذه النافذة.', error: true);
          return;
        }
        await widget.api.patch('/admin/drive/items/$id', body: {'kind': 'folder', 'name': result['name_ar']});
      } else {
        await widget.api.patch('/admin/$_resource/$id', body: result);
      }
      _message(id == null ? 'تمت إضافة السجل.' : 'تم حفظ التعديلات.');
      await _loadAll();
    } catch (e) {
      if (mounted) { _message('تعذر حفظ السجل: $e', error: true); }
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty) { return; }
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('تأكيد الحذف'),
      content: Text(_tabs.index == 0 && (item['drive_file_id'] ?? '').toString().isNotEmpty
          ? 'هل تريد حذف «${item['title'] ?? 'الملف'}»؟ قد يؤدي ذلك إلى حذف الملف المرتبط نهائيًا.'
          : _tabs.index == 0
              ? 'هل تريد حذف المادة «${item['name_ar'] ?? item['id']}»؟ قد يحذف الخادم المواد والجداول المرتبطة به، وقد يشمل ذلك ملفات Drive المرتبطة.'
              : 'هل تريد حذف «${item['title'] ?? item['name_ar'] ?? item['id']}»؟ قد يؤثر ذلك على البيانات المرتبطة.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حذف'))],
    ));
    if (confirmed != true || !mounted) { return; }
    try {
      await widget.api.delete('/admin/$_resource/$id');
      _message('تم حذف السجل.');
      await _loadAll();
    } catch (e) {
      if (mounted) { _message('تعذر حذف السجل: $e', error: true); }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('الإدارة الأكاديمية', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)), const SizedBox(height: 4), Text('المقررات والمواد والجداول ومزامنة الملفات', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))])),
          IconButton(tooltip: 'تحديث البيانات', onPressed: _loading ? null : _loadAll, icon: const Icon(Icons.refresh)),
        ]),
        const SizedBox(height: 18),
        if (_tabs.index == 0) Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: const Text('إدارة الامتحانات', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('افتح ملفات الامتحانات المرتبطة بالمواد الدراسية.'),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: widget.onOpenExams,
          ),
        ),
        const SizedBox(height: 12),
        if (_selectionMode) Card(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
          Text('تم تحديد ${_selectedIds.length}'),
          TextButton.icon(onPressed: _selectAllVisible, icon: const Icon(Icons.select_all), label: Text(_activeRows.isNotEmpty && _selectedIds.containsAll(_activeRows.map(_rowId).where((id) => id.isNotEmpty)) ? 'إلغاء تحديد الكل' : 'تحديد الكل')),
          OutlinedButton.icon(onPressed: _clearSelection, icon: const Icon(Icons.close), label: const Text('إلغاء')),
          FilledButton.icon(onPressed: _loading ? null : _deleteSelected, icon: const Icon(Icons.delete_outline), label: const Text('حذف المحدد')),
        ]))),
        TextField(controller: _search, onChanged: (_) => setState(() {}), decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'ابحث في $_title...', suffixIcon: _search.text.isEmpty ? null : IconButton(onPressed: () { _search.clear(); setState(() {}); }, icon: const Icon(Icons.close)))),
        const SizedBox(height: 12),
        Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 8, children: [
          if (_tabs.index == 0) OutlinedButton.icon(onPressed: _syncing ? null : _syncDrive, icon: const Icon(Icons.cloud_sync_outlined), label: Text(_syncing ? 'جارٍ المزامنة…' : 'مزامنة الملفات')),
          if (_tabs.index == 0) OutlinedButton.icon(onPressed: _syncing ? null : _createDriveFolder, icon: const Icon(Icons.create_new_folder_outlined), label: const Text('مجلد مادة جديد')),
          if (_tabs.index == 1) OutlinedButton.icon(onPressed: _loading ? null : _importSchedules, icon: const Icon(Icons.upload_file_outlined), label: const Text('استيراد جدول CSV / XLSX')),
          FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: Text(_tabs.index == 0 ? 'إضافة مادة' : 'إضافة موعد')),
        ]),
        const SizedBox(height: 12),
        if (_loading && _activeRows.isEmpty) Expanded(child: ListView(padding: const EdgeInsets.only(top: 4), children: const [AdminTableSkeleton(rows: 5)]))
        else if (_error != null && _activeRows.isEmpty) Expanded(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.cloud_off_outlined, size: 42), const SizedBox(height: 12), Text(_error!, textAlign: TextAlign.center), const SizedBox(height: 12), OutlinedButton.icon(onPressed: _loadAll, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة'))])))
        else Expanded(child: _activeRows.isEmpty ? Center(child: Text(_loading ? 'جارٍ التحميل...' : (_tabs.index == 0 ? 'لا توجد مواد. أضف مادة جديدة أو استخدم المزامنة.' : 'لا توجد جداول مطابقة.'))) : ListView.separated(itemCount: _activeRows.length, separatorBuilder: (_, __) => const SizedBox(height: 8), itemBuilder: (context, index) => _rowCard(_activeRows[index], theme))),
      ]),
    ));
  }

  Widget _rowCard(Map<String, dynamic> row, ThemeData theme) {
    final scheduleSubjectName = _tabs.index == 1 ? _lookupName(_subjects, row['subject_id']) : null;
    final title = (_tabs.index == 1 && scheduleSubjectName != null && scheduleSubjectName.isNotEmpty && scheduleSubjectName != '—'
        ? scheduleSubjectName
        : (row['name_ar'] ?? row['title'] ?? row['subject_name'] ?? (_tabs.index == 0 ? 'مقرر دراسي' : 'موعد دراسي'))).toString();
    final subtitle = switch (_tabs.index) {
      0 => 'القسم: ${_lookupName(_departments, row['department_id'])}  •  الفصل: ${_lookupName(_semesters, row['semester_id'])}  •  الشيتات: ${_materials.where((m) => m['subject_id']?.toString() == row['id']?.toString()).length}',
      _ => '${_dayLabel(row['day_of_week'])}  •  ${_displayApiTime(row['start_time'])} – ${_displayApiTime(row['end_time'])}  •  القاعة: ${row['room'] ?? '—'}',
    };
    return Card(child: ListTile(
      leading: _selectionMode
          ? Checkbox(value: _selectedIds.contains(_rowId(row)), onChanged: (_) => _toggleSelection(row))
          : CircleAvatar(child: Icon(_tabs.index == 0 ? Icons.menu_book_outlined : Icons.event_note_outlined)),
      title: Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      subtitle: Padding(padding: const EdgeInsets.only(top: 5), child: Text(subtitle)),
      isThreeLine: true,
      trailing: PopupMenuButton<String>(onSelected: (action) { if (action == 'select') { _startSelection(row); } if (action == 'edit') { _edit(row); } if (action == 'delete') { _delete(row); } }, itemBuilder: (_) => const [PopupMenuItem(value: 'select', child: Text('تحديد')), PopupMenuItem(value: 'edit', child: Text('تعديل')), PopupMenuItem(value: 'delete', child: Text('حذف'))]),
      onLongPress: () => _startSelection(row),
      onTap: () { if (_selectionMode) { _toggleSelection(row); } else if (_tabs.index == 0) { _openSubject(row); } else { _edit(row); } },
      dense: false,
    ));
  }

  Future<void> _openSubject(Map<String, dynamic> subject) async {
    final id = subject['id']?.toString();
    if (id == null) { return; }
    await showDialog<void>(context: context, builder: (dialogContext) {
      final sheets = _materials.where((m) => m['subject_id']?.toString() == id).toList();
      return AlertDialog(
        title: Text('ملفات ${subject['name_ar'] ?? 'المادة'}'),
        content: SizedBox(width: 560, child: sheets.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(18), child: Text('لا توجد شيتات مضافة لهذه المادة بعد.')))
          : ListView(shrinkWrap: true, children: sheets.map((sheet) => ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: Text('${sheet['title'] ?? 'شيت دون عنوان'}'),
              subtitle: Text((sheet['source']?.toString() == 'drive') ? 'ملف متزامن' : 'ملف مضاف يدويًا'),
              trailing: PopupMenuButton<String>(onSelected: (v) { Navigator.pop(dialogContext); if (v == 'edit') { _editMaterial(sheet); } if (v == 'delete') { _deleteMaterial(sheet); } if (v == 'index') { _indexMaterial(sheet); } }, itemBuilder: (_) => const [PopupMenuItem(value: 'edit', child: Text('تعديل الشيت')), PopupMenuItem(value: 'index', child: Text('إعادة فهرسة إينو')), PopupMenuItem(value: 'delete', child: Text('حذف الشيت'))]),
            )).toList())),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق')), FilledButton.icon(onPressed: () { Navigator.pop(dialogContext); _addSheet(subject); }, icon: const Icon(Icons.add), label: const Text('إضافة شيت PDF'))],
      );
    });
  }

  Future<void> _addSheet(Map<String, dynamic> subject) async {
    final titleController = TextEditingController();
    PlatformFile? selectedFile;
    bool uploading = false;
    String? localError;
    final result = await showDialog<bool>(context: context, barrierDismissible: false, builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: const Text('إضافة شيت PDF'),
        content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('المادة: ${subject['name_ar'] ?? subject['id']}'),
          const SizedBox(height: 14),
          TextField(controller: titleController, enabled: !uploading, decoration: const InputDecoration(labelText: 'عنوان الشيت', hintText: 'مثال: المحاضرة الأولى')),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: uploading ? null : () async {
              try {
                final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf'], withData: true, allowMultiple: false);
                if (picked == null || picked.files.isEmpty) return;
                final file = picked.files.single;
                if (file.bytes == null) { setDialogState(() => localError = 'تعذر قراءة الملف من الجهاز. حاول اختيار الملف مرة أخرى.'); return; }
                if (file.size > 20 * 1024 * 1024) { setDialogState(() => localError = 'الحد الأقصى لحجم PDF هو 20 ميجابايت.'); return; }
                setDialogState(() { selectedFile = file; localError = null; });
              } catch (e) { setDialogState(() => localError = 'تعذر اختيار الملف: $e'); }
            },
            icon: const Icon(Icons.upload_file),
            label: Text(selectedFile == null ? 'اختيار ملف PDF من الجهاز' : 'تغيير الملف'),
          ),
          if (selectedFile != null) Padding(padding: const EdgeInsets.only(top: 8), child: Row(children: [
            const Icon(Icons.picture_as_pdf_outlined), const SizedBox(width: 8),
            Expanded(child: Text(selectedFile!.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
            Text('${(selectedFile!.size / 1024 / 1024).toStringAsFixed(1)} MB'),
          ])),
          if (localError != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(localError!, style: TextStyle(color: Theme.of(dialogContext).colorScheme.error))),
          if (uploading) const Padding(padding: EdgeInsets.only(top: 16), child: LinearProgressIndicator()),
        ]))),
        actions: [
          TextButton(onPressed: uploading ? null : () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton.icon(
            onPressed: uploading ? null : () async {
              if (titleController.text.trim().isEmpty || selectedFile?.bytes == null) {
                setDialogState(() => localError = 'أدخل عنوان الشيت واختر ملف PDF.');
                return;
              }
              setDialogState(() { uploading = true; localError = null; });
              try {
                await widget.api.post('/admin/drive/files', body: {
                  'subjectId': subject['id'],
                  'name': titleController.text.trim(),
                  'base64': base64Encode(selectedFile!.bytes!),
                });
                if (dialogContext.mounted) Navigator.pop(dialogContext, true);
              } catch (e) {
                setDialogState(() { uploading = false; localError = 'تعذر رفع الشيت: $e'; });
              }
            },
            icon: const Icon(Icons.cloud_upload_outlined),
            label: Text(uploading ? 'جارٍ الرفع…' : 'رفع وإضافة الشيت'),
          ),
        ],
      ),
    ));
    titleController.dispose();
    if (result == true && mounted) { _message('تم رفع الشيت إلى Drive وتسجيله في D1.'); await _loadAll(); }
  }

  Future<void> _editMaterial(Map<String, dynamic> sheet) async {
    if (sheet['source']?.toString() == 'drive' && (sheet['drive_file_id']?.toString() ?? '').isNotEmpty) {
      final name = TextEditingController(text: sheet['title']?.toString() ?? '');
      final nextName = await showDialog<String>(context: context, builder: (context) => AlertDialog(
        title: const Text('إعادة تسمية ملف Drive'),
        content: TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'اسم الملف')),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(context, name.text.trim()), child: const Text('حفظ'))],
      ));
      name.dispose();
      if (nextName == null || nextName.isEmpty || !mounted) { return; }
      try {
        await widget.api.patch('/admin/drive/items/${sheet['id']}', body: {'kind': 'file', 'name': nextName});
        _message('تمت إعادة تسمية الملف في Drive.');
        await _loadAll();
      } catch (e) { _message('تعذرت إعادة تسمية الملف: $e', error: true); }
      return;
    }
    final result = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _AcademicEditor(resource: 'materials', initial: sheet, subjects: _subjects, departments: _departments, semesters: _semesters));
    if (result == null || !mounted) { return; }
    try { await widget.api.patch('/admin/materials/${sheet['id']}', body: result); _message('تم تحديث الشيت.'); await _loadAll(); }
    catch (e) { _message('تعذر تحديث الشيت: $e', error: true); }
  }

  Future<void> _indexMaterial(Map<String, dynamic> sheet) async {
    final id = sheet['id']?.toString() ?? '';
    if (id.isEmpty) { return; }
    try {
      await widget.api.post('/admin/eino/materials/$id/index');
      _message('تم إرسال الملف إلى طابور فهرسة إينو.');
    } catch (e) { _message('تعذرت إعادة الفهرسة: $e', error: true); }
  }

  Future<void> _deleteMaterial(Map<String, dynamic> sheet) async {
    try { await widget.api.delete('/admin/materials/${sheet['id']}'); _message('تم حذف الشيت.'); await _loadAll(); }
    catch (e) { _message('تعذر حذف الشيت: $e', error: true); }
  }

  String _lookupName(List<Map<String, dynamic>> rows, dynamic id) {
    for (final row in rows) { if (row['id']?.toString() == id?.toString()) { return '${row['name_ar'] ?? row['name'] ?? row['title'] ?? id}'; } }
    return 'غير محدد';
  }

  String _displayApiTime(dynamic value) {
    final raw = value?.toString() ?? ''; final parts = raw.split(':');
    if (parts.length < 2) { return raw.isEmpty ? 'غير محدد' : raw; }
    final hour = int.tryParse(parts[0]); final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) { return raw; }
    final h = hour % 12 == 0 ? 12 : hour % 12;
    return '$h:${minute.toString().padLeft(2, '0')} ${hour < 12 ? 'صباحًا' : 'مساءً'}';
  }

  String _dayLabel(dynamic value) {
    const days = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
    final index = int.tryParse(value?.toString() ?? '');
    return index != null && index >= 0 && index < days.length ? days[index] : 'يوم غير محدد';
  }

}

class _AcademicEditor extends StatefulWidget {
  const _AcademicEditor({required this.resource, required this.subjects, required this.departments, required this.semesters, this.initial});
  final String resource;
  final Map<String, dynamic>? initial;
  final List<Map<String, dynamic>> subjects;
  final List<Map<String, dynamic>> departments;
  final List<Map<String, dynamic>> semesters;
  @override
  State<_AcademicEditor> createState() => _AcademicEditorState();
}

class _AcademicEditorState extends State<_AcademicEditor> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _controllers;
  late String? _subjectId;
  late String? _departmentId;
  late String? _semesterId;
  late int _day;
  late bool _active;
  late bool _pinned;
  TimeOfDay? _startPicker;
  TimeOfDay? _endPicker;
  bool get _isSubject => widget.resource == 'subjects';
  bool get _isMaterial => widget.resource == 'materials';

  @override
  void initState() {
    super.initState();
    final item = widget.initial ?? {};
    final keys = _isSubject
        ? ['name_ar']
        : _isMaterial
            ? ['title', 'description']
            : ['start_time', 'end_time', 'room', 'lecturer'];
    _controllers = {for (final key in keys) key: TextEditingController(text: item[key]?.toString() ?? '')};
    _subjectId = item['subject_id']?.toString();
    _departmentId = item['department_id']?.toString();
    _semesterId = item['semester_id']?.toString();
    _day = int.tryParse(item['day_of_week']?.toString() ?? '') ?? 0;
    _active = item['active'] == null ? true : (item['active'] == 1 || item['active'] == true);
    _pinned = item['pinned'] == 1 || item['pinned'] == true;
    if (!_isSubject && !_isMaterial) {
      _startPicker = _parseTime(item['start_time']?.toString());
      _endPicker = _parseTime(item['end_time']?.toString());
      if (_startPicker != null) { _controllers['start_time']!.text = _displayTime(_startPicker!); }
      if (_endPicker != null) { _controllers['end_time']!.text = _displayTime(_endPicker!); }
    }
  }

  @override
  void dispose() { for (final controller in _controllers.values) { controller.dispose(); } super.dispose(); }

  TimeOfDay? _parseTime(String? value) {
    final parts = (value ?? '').split(':');
    if (parts.length < 2) { return null; }
    final h = int.tryParse(parts[0]); final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) { return null; }
    return TimeOfDay(hour: h, minute: m);
  }
  String _displayTime(TimeOfDay time) { final h = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod; final m = time.minute.toString().padLeft(2, '0'); return '$h:$m ${time.period == DayPeriod.am ? 'صباحًا' : 'مساءً'}'; }
  String _apiTime(TimeOfDay time) => '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  Future<void> _pickScheduleTime(String key) async {
    final current = key == 'start_time' ? _startPicker : _endPicker;
    final picked = await showTimePicker(context: context, initialTime: current ?? TimeOfDay.now(), helpText: key == 'start_time' ? 'اختر وقت البداية' : 'اختر وقت النهاية', builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false), child: child!));
    if (picked == null || !mounted) { return; }
    setState(() { if (key == 'start_time') { _startPicker = picked; } else _endPicker = picked; _controllers[key]!.text = _displayTime(picked); });
  }

  String _label(String key) => switch (key) {
    'name_ar' => 'اسم المادة بالعربية',
    'title' => 'عنوان الملف', 'description' => 'وصف المادة', 'start_time' => 'وقت البداية' ,
    'end_time' => 'وقت النهاية' , 'room' => 'القاعة', 'lecturer' => 'المحاضر', _ => key,
  };

  Future<void> _save() async {
    if (!_form.currentState!.validate()) { return; }
    final result = <String, dynamic>{};
    // Hidden administrative flags are preserved automatically; new records default to active.
    result['active'] = widget.initial == null ? 1 : (_active ? 1 : 0);
    for (final entry in _controllers.entries) {
      final value = entry.value.text.trim();
      if (value.isEmpty) { continue; }
      if (entry.key == 'sort_order') { result[entry.key] = int.tryParse(value) ?? 0; } else { result[entry.key] = value; }
    }
    if (!_isSubject && !_isMaterial) {
      if (_startPicker == null || _endPicker == null) { _showError('اختر وقت البداية والنهاية من أداة الوقت.'); return; }
      result['start_time'] = _apiTime(_startPicker!);
      result['end_time'] = _apiTime(_endPicker!);
    }
    if (_isSubject) {
      if (_departmentId == null || _semesterId == null) { _showError('اختر القسم والفصل الدراسي.'); return; }
      result.addAll({'department_id': _departmentId, 'semester_id': _semesterId});
    } else if (_isMaterial) {
      if (_subjectId == null) { _showError('اختر المقرر المرتبط بالمادة.'); return; }
      result['subject_id'] = _subjectId;
      result['pinned'] = widget.initial == null ? 0 : (_pinned ? 1 : 0);
      result['source'] = widget.initial?['source'] ?? 'manual';
    } else {
      if (_subjectId == null || _departmentId == null || _semesterId == null) { _showError('اختر المقرر والقسم والفصل.'); return; }
      result.addAll({'subject_id': _subjectId, 'department_id': _departmentId, 'semester_id': _semesterId, 'day_of_week': _day});
    }
    Navigator.pop(context, result);
  }

  void _showError(String message) => AdminFeedback.show(context, message: message, type: AdminFeedbackType.warning);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.initial == null ? 'إضافة ${_isSubject ? 'مقرر' : _isMaterial ? 'مادة دراسية' : 'موعد دراسي'}' : 'تعديل السجل'),
    content: SizedBox(width: 480, child: SingleChildScrollView(child: Form(key: _form, child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (_isSubject || !_isMaterial) _dropdown('القسم الأكاديمي', _departmentId, widget.departments, (v) => setState(() { _departmentId = v; _subjectId = null; }), 'name_ar'),
      if (_isSubject || !_isMaterial) _dropdown('الفصل الدراسي', _semesterId, widget.semesters, (v) => setState(() { _semesterId = v; _subjectId = null; }), 'name_ar'),
      if (_isMaterial || !_isSubject) _dropdown('المقرر', _subjectId, widget.subjects.where((s) => (_departmentId == null || s['department_id']?.toString() == _departmentId) && (_semesterId == null || s['semester_id']?.toString() == _semesterId)).toList(), (v) => setState(() => _subjectId = v), 'name_ar'),
      if (!_isSubject && !_isMaterial) DropdownButtonFormField<int>(initialValue: _day, decoration: const InputDecoration(labelText: 'اليوم'), items: const [DropdownMenuItem(value: 0, child: Text('الأحد')), DropdownMenuItem(value: 1, child: Text('الاثنين')), DropdownMenuItem(value: 2, child: Text('الثلاثاء')), DropdownMenuItem(value: 3, child: Text('الأربعاء')), DropdownMenuItem(value: 4, child: Text('الخميس')), DropdownMenuItem(value: 5, child: Text('الجمعة')), DropdownMenuItem(value: 6, child: Text('السبت'))], onChanged: (v) => setState(() => _day = v ?? 0)),
      ..._controllers.entries.map((entry) => Padding(padding: const EdgeInsets.only(top: 10), child: TextFormField(controller: entry.value, readOnly: !_isSubject && !_isMaterial && (entry.key == 'start_time' || entry.key == 'end_time'), onTap: !_isSubject && !_isMaterial && (entry.key == 'start_time' || entry.key == 'end_time') ? () => _pickScheduleTime(entry.key) : null, decoration: InputDecoration(labelText: _label(entry.key), suffixIcon: !_isSubject && !_isMaterial && (entry.key == 'start_time' || entry.key == 'end_time') ? const Icon(Icons.access_time) : null), keyboardType: entry.key == 'sort_order' ? TextInputType.number : TextInputType.text, validator: (v) => entry.key == 'title' && (v == null || v.trim().isEmpty) ? 'العنوان مطلوب' : entry.key == 'name_ar' && (v == null || v.trim().isEmpty) ? 'اسم المادة مطلوب' : null))),

    ])))),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')), FilledButton(onPressed: _save, child: const Text('حفظ'))],
  );

  Widget _dropdown(String label, String? value, List<Map<String, dynamic>> options, ValueChanged<String?> onChanged, String titleKey) {
    final validValue = options.any((row) => row['id']?.toString() == value) ? value : null;
    return Padding(padding: const EdgeInsets.only(bottom: 10), child: DropdownButtonFormField<String>(
      initialValue: validValue,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: options.map((row) => DropdownMenuItem(value: row['id']?.toString(), child: Text('${row[titleKey] ?? row['name'] ?? 'بدون اسم'}', overflow: TextOverflow.ellipsis))).toList(),
      onChanged: onChanged,
    ));
  }
}
