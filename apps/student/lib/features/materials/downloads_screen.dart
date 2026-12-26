import 'package:material_ui/material_ui.dart';
import 'package:showcaseview/showcaseview.dart';

import '../../shared/widgets/trinex_refresh.dart';
import '../../core/di/app_dependencies.dart';
import '../../core/localization/app_localizations.dart';
import '../../data/repositories/downloaded_materials_store.dart';
import '../../data/repositories/material_download_runtime.dart';
import '../../data/repositories/material_background_download_service.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/list_skeleton.dart';
import '../../shared/widgets/app_feedback.dart';
import '../../shared/widgets/eino_tour_targets.dart';
import 'materials_screen.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key, this.focusMaterialId});
  final String? focusMaterialId;

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  final DownloadedMaterialsStore _store = DownloadedMaterialsStore();
  List<DownloadedMaterial> _items = const [];
  String _ownerKey = 'guest';
  bool _loading = true;
  String _runtimeTaskSignature = '';
  bool _reloadScheduled = false;
  final Map<String, GlobalKey> _focusKeys = <String, GlobalKey>{};
  final Map<String, GlobalKey> _savedTourKeys = <String, GlobalKey>{};

  GlobalKey _tourKeyForSavedItem(String materialId) {
    if (_items.isNotEmpty && _items.first.materialId == materialId) return einoDownloadsListKey;
    return _savedTourKeys.putIfAbsent(materialId, () => GlobalKey(debugLabel: 'eino-saved-download-$materialId'));
  }
  String? _focusedMaterialId;

  @override
  void initState() {
    super.initState();
    _load();
    MaterialDownloadRuntime.instance.addListener(_onRuntimeChanged);
  }

  void _onRuntimeChanged() {
    if (!mounted) return;
    final tasks = MaterialDownloadRuntime.instance.tasksForOwner(_ownerKey);
    final signature = tasks.map((task) => '${task.materialId}:${task.isPaused}:${task.progress}').join('|');
    final completedTask = _runtimeTaskSignature.isNotEmpty && tasks.length < _runtimeTaskSignature.split('|').where((value) => value.isNotEmpty).length;
    _runtimeTaskSignature = signature;
    setState(() {});
    if (completedTask && !_reloadScheduled) {
      _reloadScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        _reloadScheduled = false;
        if (mounted) await _load();
      });
    }
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final profile = await AppDependencies.instance.authStorage.profile;
    final ownerKey = (profile?['studentId'] ?? profile?['studentNumber'] ?? 'guest').toString();
    await MaterialBackgroundDownloadService.instance.reconcileCompletedForOwner(ownerKey);
    await MaterialBackgroundDownloadService.instance.syncActiveTasksForOwner(ownerKey);
    final items = await _store.list(ownerKey: ownerKey);
    if (!mounted) return;
    setState(() {
      _ownerKey = ownerKey;
      _items = items;
      _loading = false;
    });
    final focusId = widget.focusMaterialId;
    if (focusId != null && focusId.isNotEmpty && _focusedMaterialId != focusId) {
      _focusedMaterialId = focusId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final targetContext = _focusKeys[focusId]?.currentContext;
        if (targetContext != null) {
          Scrollable.ensureVisible(targetContext, duration: const Duration(milliseconds: 900), curve: Curves.easeInOut, alignment: .18);
      }
      });
    }
  }

  String _formatDate(String value, AppLocalizations l10n) {
    final date = DateTime.tryParse(value);
    if (date == null) return l10n.t('downloadUnknownValue');
    final local = date.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '${local.year}/$month/$day';
  }

  String _formatBytes(int? bytes, AppLocalizations l10n) {
    if (bytes == null || bytes <= 0) return l10n.t('downloadUnknownValue');
    const units = ['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
  }

  Future<void> _open(DownloadedMaterial item) async {
    final l10n = AppLocalizations.of(context);
    final file = item.file;
    if (!await _store.isValidPdfFile(file)) {
      if (mounted) {
        AppFeedback.show(context, message: l10n.t('downloadFileMissing'), type: AppFeedbackType.warning);
      }
      await _load();
      return;
    }
    if (!mounted) return;
    final token = (await AppDependencies.instance.authStorage.accessToken) ?? '';
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PdfMaterialViewerScreen(
        title: item.title,
        materialId: item.materialId,
        url: null,
        accessToken: token,
        localFile: file,
      ),
    ));
  }

  Future<void> _toggleActiveDownload(String materialId) async {
    final pausedBefore = MaterialDownloadRuntime.instance.isPaused(materialId);
    final changed = await MaterialBackgroundDownloadService.instance.setPaused(
      ownerKey: _ownerKey, materialId: materialId, paused: !pausedBefore,
    );
    if (!changed) {
      if (mounted) AppFeedback.show(context, message: 'تعذر تغيير حالة التنزيل حاليًا.', type: AppFeedbackType.warning);
      return;
    }
    await MaterialDownloadRuntime.instance.togglePause(materialId);
    if (!mounted) return;
    final paused = MaterialDownloadRuntime.instance.isPaused(materialId);
    AppFeedback.show(
      context,
      message: paused ? 'تم إيقاف التنزيل مؤقتًا.' : 'استؤنف التنزيل.',
      type: AppFeedbackType.info,
    );
  }

  Future<void> _saveCopy(DownloadedMaterial item) async {
    final success = await _store.exportToPublicDownloads(item);
    if (!mounted) return;
    AppFeedback.show(
      context,
      message: success ? 'تم حفظ نسخة في مجلد التنزيلات العام.' : 'تعذر حفظ نسخة خارج التطبيق.',
      type: success ? AppFeedbackType.success : AppFeedbackType.error,
    );
  }

  Future<bool> _confirmDelete(DownloadedMaterial item) async {
    final l10n = AppLocalizations.of(context);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف النسخة المحفوظة'),
        content: Text('سيتم حذف نسخة التطبيق من هذا الجهاز: ${item.title}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(l10n.t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(l10n.t('delete'))),
        ],
      ),
    );
    return accepted == true;
  }

  Future<void> _deleteItem(DownloadedMaterial item) async {
    await _store.deleteDownloadedFile(ownerKey: _ownerKey, materialId: item.materialId);
    await _load();
    if (mounted) AppFeedback.show(context, message: 'تم حذف النسخة المحفوظة من التطبيق.', type: AppFeedbackType.success);
  }

  @override
  void dispose() {
    MaterialDownloadRuntime.instance.removeListener(_onRuntimeChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return TrinexRefresh(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 30),
        children: [
          Text(l10n.t('downloadsTitle'), textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          Text(l10n.t('downloadsIntro'),
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
          const SizedBox(height: 12),
          AnimatedBuilder(
            animation: MaterialDownloadRuntime.instance,
            builder: (context, _) {
              final active = MaterialDownloadRuntime.instance.tasksForOwner(_ownerKey);
              if (active.isEmpty) return const SizedBox.shrink();
              return Showcase(
                key: einoDownloadsActiveKey,
                title: 'التنزيلات الجارية',
                description: 'تابع تقدم الملفات الجارية وأوقف التنزيل أو استأنفه.',
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('التنزيلات الجارية', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                for (final task in active) Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppCard(key: _focusKeys.putIfAbsent(task.materialId, GlobalKey.new), child: Row(children: [
                    const Icon(Icons.downloading_rounded, size: 25),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(task.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Semantics(
                        button: true,
                        label: task.isPaused ? 'استئناف التنزيل' : 'إيقاف التنزيل مؤقتًا',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _toggleActiveDownload(task.materialId),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: LinearProgressIndicator(value: task.progress, minHeight: 5),
                          ),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(task.isPaused ? 'متوقف مؤقتًا' : 'جارٍ التنزيل${task.progress == null ? '' : ' • ${(task.progress! * 100).round()}%'}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                    ])),
                    IconButton(
                      tooltip: task.isPaused ? 'استئناف' : 'إيقاف مؤقت',
                      onPressed: () => _toggleActiveDownload(task.materialId),
                      icon: Icon(task.isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded),
                    ),
                  ])),
                ),
                const SizedBox(height: 8),
              ]));
            },
          ),
          if (_loading)
            const MaterialRowSkeleton(count: 3)
          else if (_items.isEmpty && MaterialDownloadRuntime.instance.tasksForOwner(_ownerKey).isEmpty)
            AppCard(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.download_for_offline_outlined, size: 36),
              const SizedBox(height: 8),
              Text(l10n.t('downloadsEmpty'), textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(l10n.t('downloadsEmptyHint'), textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
            ]))
          else
            for (final item in _items)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: _SwipeRevealDelete(
                  key: ValueKey('saved-download-${item.materialId}'),
                  onDelete: () async {
                    final accepted = await _confirmDelete(item);
                    if (accepted) await _deleteItem(item);
                    return accepted;
                  },
                  child: Showcase(
                    key: _tourKeyForSavedItem(item.materialId),
                    title: 'الملفات المحفوظة',
                    description: 'افتح الملف لقراءته أو احفظ نسخة منه خارج التطبيق.',
                    child: AppCard(
                    key: _focusKeys.putIfAbsent(item.materialId, GlobalKey.new),
                    onTap: () => _open(item),
                    child: Row(children: [
                      const Icon(Icons.picture_as_pdf_outlined, size: 28),
                      const SizedBox(width: 10),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(
                          '${_formatBytes(item.fileSizeBytes, l10n)} • ${l10n.t('downloadedAt', {'date': _formatDate(item.downloadedAt, l10n)})}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        if (item.sourceModifiedAt != null && item.sourceModifiedAt!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(l10n.t('downloadSourceUpdated', {'date': _formatDate(item.sourceModifiedAt!, l10n)}),
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                        ],
                      ])),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'حفظ نسخة في الجهاز',
                        onPressed: () => _saveCopy(item),
                        icon: const Icon(Icons.save_alt_rounded),
                      ),
                    ]),
                  )),
                ),
              ),
        ],
      ),
    );
  }
}


class _SwipeRevealDelete extends StatefulWidget {
  const _SwipeRevealDelete({required this.child, required this.onDelete, super.key});
  final Widget child;
  final Future<bool> Function() onDelete;

  @override
  State<_SwipeRevealDelete> createState() => _SwipeRevealDeleteState();
}

class _SwipeRevealDeleteState extends State<_SwipeRevealDelete> {
  static const double _actionWidth = 68;
  double _revealed = 0;
  bool _busy = false;

  double get _directionSign => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  Future<void> _delete() async {
    if (_busy) return;
    setState(() => _busy = true);
    var removed = false;
    try {
      removed = await widget.onDelete();
    } finally {
      if (mounted) setState(() { _busy = false; if (!removed) _revealed = 0; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final sign = _directionSign;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        alignment: AlignmentDirectional.centerEnd,
        children: [
          PositionedDirectional(
            end: 0,
            top: 0,
            bottom: 0,
            width: _actionWidth,
            child: Material(
              color: colors.errorContainer,
              child: InkWell(
                onTap: _busy || _revealed == 0 ? null : _delete,
                child: Center(
                  child: _busy
                      ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: colors.onErrorContainer))
                      : Icon(Icons.delete_outline_rounded, color: colors.onErrorContainer, size: 25),
                ),
              ),
            ),
          ),
          GestureDetector(
            onHorizontalDragUpdate: _busy ? null : (details) {
              setState(() => _revealed = (_revealed - details.delta.dx * sign).clamp(0.0, _actionWidth).toDouble());
            },
            onHorizontalDragEnd: _busy ? null : (_) {
              setState(() => _revealed = _revealed >= _actionWidth * .34 ? _actionWidth : 0);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 170),
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(-sign * _revealed, 0, 0),
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}
