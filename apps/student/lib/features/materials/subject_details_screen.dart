import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/trinex_refresh.dart';
import '../../shared/widgets/lightweight_entry.dart';
import '../../core/constants/app_constants.dart';
import '../../core/di/app_dependencies.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/theme/design_tokens.dart';
import '../../data/models/material_item.dart';
import '../../data/models/material_progress.dart';
import '../../data/models/schedule_item.dart';
import '../../data/repositories/downloaded_materials_store.dart';
import '../../data/repositories/progress_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/app_state_view.dart';
import '../../shared/widgets/login_required_card.dart';
import 'materials_screen.dart' show PdfMaterialViewerScreen;
import '../../shared/widgets/app_feedback.dart';

class SubjectDetailsScreen extends StatefulWidget {
  const SubjectDetailsScreen({
    required this.subjectId,
    this.semesterId,
    super.key,
  });

  final String subjectId;
  final String? semesterId;

  @override
  State<SubjectDetailsScreen> createState() => _SubjectDetailsScreenState();
}

class _SubjectPageData {
  const _SubjectPageData({
    required this.subject,
    required this.materials,
    required this.exams,
    required this.schedule,
    required this.progress,
    required this.downloadedIds,
    required this.downloadedFiles,
  });

  final Map<String, dynamic> subject;
  final List<MaterialItem> materials;
  final List<MaterialItem> exams;
  final List<ScheduleItem> schedule;
  final List<MaterialProgress> progress;
  final Set<String> downloadedIds;
  final List<DownloadedMaterial> downloadedFiles;

  DateTime? get lastUpdated {
    final dates = [
      ...materials.map((item) => DateTime.tryParse(item.modifiedAt ?? '')),
      ...exams.map((item) => DateTime.tryParse(item.modifiedAt ?? '')),
    ].whereType<DateTime>().toList();
    if (dates.isEmpty) return null;
    dates.sort();
    return dates.last;
  }
}

class _SubjectDetailsScreenState extends State<SubjectDetailsScreen> {
  late Future<_SubjectPageData> _future;
  final DownloadedMaterialsStore _downloads = DownloadedMaterialsStore();

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_SubjectPageData> _load() async {
    final deps = AppDependencies.instance;
    final semesterId = widget.semesterId?.trim().isNotEmpty == true
        ? widget.semesterId!.trim()
        : (await deps.authStorage.currentSemesterId ?? '').trim();
    if (semesterId.isEmpty) {
      throw StateError('لا يوجد فصل دراسي محدد لهذا الحساب.');
    }
    final results = await Future.wait<dynamic>([
      deps.materials.subjects(semesterId: semesterId),
      deps.materials.list(semesterId: semesterId, subjectId: widget.subjectId),
      deps.materials.exams(semesterId: semesterId, subjectId: widget.subjectId),
      deps.schedule.getSchedule(semesterId: semesterId),
      deps.progress.getProgress(),
      _downloads.list(ownerKey: await _ownerKey()),
    ]);

    final subjectRows = results[0] as List<Map<String, dynamic>>;
    final matchingSubjects = subjectRows.where((row) => row['id']?.toString() == widget.subjectId);
    final subject = matchingSubjects.isEmpty
        ? <String, dynamic>{'id': widget.subjectId, 'name_ar': ''}
        : matchingSubjects.first;
    final materials = (results[1] as List<MaterialItem>)
        .where((item) => (item.mimeType ?? '').trim().toLowerCase() == 'application/pdf')
        .toList(growable: false);
    final exams = (results[2] as List<MaterialItem>)
        .where((item) => (item.mimeType ?? '').trim().toLowerCase() == 'application/pdf')
        .toList(growable: false);
    final scheduleData = results[3] as ScheduleData;
    final progress = results[4] as ProgressSnapshot;
    final downloaded = results[5] as List<DownloadedMaterial>;
    final materialIds = materials.map((item) => item.id).toSet();
    final subjectCode = (subject['code'] ??
            (materials.isEmpty ? null : materials.first.subjectCode) ??
            '')
        .toString()
        .trim()
        .toLowerCase();

    return _SubjectPageData(
      subject: subject,
      materials: materials,
      exams: exams,
      schedule: scheduleData.items.where((item) {
        if (item.subjectId == widget.subjectId) return true;
        final itemCode = item.subjectCode?.trim().toLowerCase() ?? '';
        return (item.subjectId == null || item.subjectId!.isEmpty) &&
            subjectCode.isNotEmpty && itemCode == subjectCode;
      }).toList(),
      progress: progress.items.where((item) => materialIds.contains(item.materialId)).toList(),
      downloadedIds: downloaded.map((item) => item.materialId).toSet(),
      downloadedFiles: downloaded,
    );
  }

  Future<String> _ownerKey() async {
    final profile = await AppDependencies.instance.authStorage.profile;
    return (profile?['studentId'] ?? profile?['studentNumber'] ?? 'guest').toString();
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _future = next);
    await next;
  }

  String _subjectName(_SubjectPageData data, AppLocalizations l10n) {
    final language = l10n.locale.languageCode;
    final value = language == 'en'
        ? (data.subject['name_en'] ?? data.subject['name_ar'])
        : (data.subject['name_ar'] ?? data.subject['name_en']);
    final name = value?.toString().trim() ?? '';
    if (name.isNotEmpty) return name;
    final fromMaterial = data.materials.isEmpty ? null : data.materials.first.subject?.trim();
    return fromMaterial?.isNotEmpty == true ? fromMaterial! : l10n.t('unknownSubject');
  }

  String _day(AppLocalizations l10n, int day) => {
        0: l10n.t('daySunday'),
        1: l10n.t('dayMonday'),
        2: l10n.t('dayTuesday'),
        3: l10n.t('dayWednesday'),
        4: l10n.t('dayThursday'),
        5: l10n.t('dayFriday'),
        6: l10n.t('daySaturday'),
      }[day] ?? '';

  String _formatDate(DateTime? value) {
    if (value == null) return '—';
    final date = value.toLocal();
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Future<void> _openPdf(MaterialItem item, {bool exam = false}) async {
    final l10n = AppLocalizations.of(context);
    try {
      final ownerKey = await _ownerKey();
      final saved = await _downloads.findByMaterialId(ownerKey: ownerKey, materialId: item.id);
      final localFile =
          saved != null && await _downloads.isValidPdfFile(saved.file) ? saved.file : null;
      final token = await AppDependencies.instance.authStorage.accessToken;
      if (localFile == null && (token == null || token.isEmpty)) {
        if (!mounted) return;
        AppFeedback.show(context, message: l10n.t('loginToOpenMaterial'), type: AppFeedbackType.warning);
        return;
      }
      final mime = (item.mimeType ?? '').toLowerCase();
      // Unsupported formats are filtered from the subject catalog; keep this
      // defensive guard silent rather than offering a file the PDF reader
      // cannot open.
      if (mime != 'application/pdf') return;
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PdfMaterialViewerScreen(
          title: item.name,
          materialId: item.id,
          url: token == null || token.isEmpty
              ? null
              : Uri.parse('${AppConstants.apiBaseUrl}/api/v1/materials/${Uri.encodeComponent(item.id)}/file'),
          accessToken: token ?? '',
          localFile: localFile,
          trackProgress: !exam,
        ),
      ));
      if (mounted) await _reload();
    } catch (error) {
      if (!mounted) return;
      AppFeedback.show(context, message: '${l10n.t('openMaterialFailed')}: $error', type: AppFeedbackType.error);
    }
  }

  void _askEino(String subjectName) {
    final prompt = 'أريد دراسة مادة "$subjectName". ساعدني في فهم موضوعاتها، واربط إجاباتك بملفات المادة ومصادرها المتاحة. ما الذي يمكنك توضيحه لي؟';
    context.push('/eino?from=subject', extra: {'initialPrompt': prompt});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.t('subjectPageTitle'))),
      body: FutureBuilder<_SubjectPageData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) return const AppStateView.loading();
          if (snapshot.hasError) {
            final error = snapshot.error;
            if (error is Exception && error.toString().contains('AUTH_REQUIRED')) return const LoginRequiredCard();
            return AppStateView.error(
              icon: Icons.cloud_off_outlined,
              message: l10n.t('connectionFailed'),
              retry: _reload,
            );
          }
          final data = snapshot.data!;
          final subjectName = _subjectName(data, l10n);
          final completed = data.progress.where((item) => item.completed).length;
          final avgProgress = data.progress.isEmpty
              ? 0
              : (data.progress.fold<int>(0, (sum, item) => sum + item.percent) / data.progress.length).round();
          final subjectSavedFiles = data.downloadedFiles
              .where((item) => data.materials.any((material) => material.id == item.materialId) ||
                  data.exams.any((exam) => exam.id == item.materialId))
              .toList(growable: false);
          return TrinexRefresh(
            onRefresh: _reload,
            child: ListView(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 96),
              children: [
                LightweightEntry(
                  order: 0,
                  child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(subjectName, textAlign: TextAlign.end, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                      const SizedBox(height: 14),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _Metric(label: l10n.t('subjectMaterials'), value: '${data.materials.length}', icon: Icons.menu_book_outlined),
                          _Metric(label: l10n.t('subjectExams'), value: '${data.exams.length}', icon: Icons.assignment_outlined),
                          _Metric(label: l10n.t('subjectCompleted'), value: '$completed', icon: Icons.task_alt_rounded),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(child: Text(l10n.t('subjectProgress'), style: TextStyle(color: context.colors.onSurfaceVariant))),
                        Text('$avgProgress%', style: const TextStyle(fontWeight: FontWeight.w800)),
                      ]),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(value: avgProgress / 100),
                      const SizedBox(height: 10),
                      Text('${l10n.t('lastUpdated')}: ${_formatDate(data.lastUpdated)}', textAlign: TextAlign.end, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () => _askEino(subjectName),
                        icon: const Icon(Icons.auto_awesome_rounded),
                        label: Text(l10n.t('askEinoAboutSubject')),
                      ),
                    ],
                  ),
                ),
                ),
                const SizedBox(height: 14),
                _SectionTitle(title: l10n.t('subjectMaterials'), count: data.materials.length),
                if (data.materials.isEmpty)
                  AppStateView.empty(icon: Icons.menu_book_outlined, message: l10n.t('noSubjectFiles'), compact: true)
                else
                  for (var index = 0; index < data.materials.length; index++)
                    LightweightEntry(
                      order: index + 1,
                      child: _ResourceTile(
                    title: data.materials[index].name,
                    subtitle: [if (data.materials[index].size != null) _formatBytes(data.materials[index].size!), if (data.downloadedIds.contains(data.materials[index].id)) l10n.t('downloadedLabel')].join(' • '),
                    icon: data.downloadedIds.contains(data.materials[index].id) ? Icons.download_done_rounded : Icons.picture_as_pdf_outlined,
                    onTap: () => _openPdf(data.materials[index]),
                  ),
                    ),
                const SizedBox(height: 14),
                _SectionTitle(title: l10n.t('savedFiles'), count: subjectSavedFiles.length),
                if (subjectSavedFiles.isEmpty)
                  AppStateView.empty(icon: Icons.download_for_offline_outlined, message: l10n.t('noSavedSubjectFiles'), compact: true)
                else
                  for (final saved in subjectSavedFiles)
                    _ResourceTile(
                      title: saved.title,
                      subtitle: '${l10n.t('downloadedLabel')} • ${_formatDate(DateTime.tryParse(saved.downloadedAt))}',
                      icon: Icons.download_done_rounded,
                      onTap: () {
                        final matching = [...data.materials, ...data.exams].where((item) => item.id == saved.materialId);
                        if (matching.isNotEmpty) _openPdf(matching.first, exam: data.exams.any((item) => item.id == saved.materialId));
                      },
                    ),
                const SizedBox(height: 14),
                _SectionTitle(title: l10n.t('subjectExams'), count: data.exams.length),
                if (data.exams.isEmpty)
                  AppStateView.empty(icon: Icons.assignment_outlined, message: l10n.t('noSubjectExams'), compact: true)
                else
                  for (final item in data.exams) _ResourceTile(
                    title: item.name,
                    subtitle: item.modifiedAt == null ? l10n.t('previousExamsTitle') : '${l10n.t('lastUpdated')}: ${_formatDate(DateTime.tryParse(item.modifiedAt!))}',
                    icon: Icons.assignment_outlined,
                    onTap: () => _openPdf(item, exam: true),
                  ),
                const SizedBox(height: 14),
                _SectionTitle(title: l10n.t('subjectSchedule'), count: data.schedule.length),
                if (data.schedule.isEmpty)
                  AppStateView.empty(icon: Icons.calendar_month_outlined, message: l10n.t('noSubjectSchedule'), compact: true)
                else
                  for (final item in data.schedule) _ResourceTile(
                    title: _day(l10n, item.dayOfWeek),
                    subtitle: '${item.startTime} – ${item.endTime}${item.room?.isNotEmpty == true ? ' • ${item.room}' : ''}',
                    icon: Icons.calendar_today_outlined,
                    onTap: () => context.push('/schedule'),
                  ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => context.push('/materials?semesterId=${Uri.encodeComponent(widget.semesterId ?? '')}&subjectId=${Uri.encodeComponent(widget.subjectId)}'),
                  icon: const Icon(Icons.folder_open_outlined),
                  label: Text(l10n.t('openSubjectMaterials')),
                ),
                OutlinedButton.icon(
                  onPressed: () => context.push('/materials?semesterId=${Uri.encodeComponent(widget.semesterId ?? '')}&subjectId=${Uri.encodeComponent(widget.subjectId)}&exams=1'),
                  icon: const Icon(Icons.assignment_outlined),
                  label: Text(l10n.t('openSubjectExams')),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 88),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(color: context.colors.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: context.colors.primary, size: 18),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
          Text(label, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 10)),
        ]),
      );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.count});
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(bottom: 8),
        child: Row(children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900))),
          Text('$count', style: TextStyle(color: context.colors.onSurfaceVariant, fontWeight: FontWeight.w800)),
        ]),
      );
}

class _ResourceTile extends StatelessWidget {
  const _ResourceTile({required this.title, required this.subtitle, required this.icon, required this.onTap});
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          child: InkWell(
            onTap: onTap,
            child: Row(children: [
              Icon(icon, color: context.colors.primary),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (subtitle.isNotEmpty) Text(subtitle, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 11)),
              ])),
              const Icon(Icons.chevron_right_rounded),
            ]),
          ),
        ),
      );
}
