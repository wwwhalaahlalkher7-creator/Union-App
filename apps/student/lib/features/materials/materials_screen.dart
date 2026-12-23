import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:pdfrx/pdfrx.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../shared/widgets/trinex_refresh.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/errors/error_message.dart';
import '../../core/errors/app_error.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/constants/app_constants.dart';
import '../../data/models/material_item.dart';
import '../../data/models/material_progress.dart';
import '../../data/models/student_profile.dart';
import '../../data/repositories/progress_repository.dart';
import '../../data/repositories/downloaded_materials_store.dart';
import '../../data/repositories/material_download_runtime.dart';
import '../../core/di/app_dependencies.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/login_required_card.dart';
import '../../shared/widgets/animated_download_button.dart';
import '../../shared/widgets/app_state_view.dart';
import '../../shared/widgets/responsive_content.dart';
import '../../shared/widgets/list_skeleton.dart';
import '../../shared/widgets/app_feedback.dart';
import '../../shared/widgets/eino_navigation_scope.dart';

part 'material_row.dart';
part 'pdf_material_viewer.dart';

class MaterialsScreen extends StatefulWidget {
  const MaterialsScreen({this.initialSemesterId, this.initialSubjectId, this.initialExamMode = false, super.key});

  final String? initialSemesterId;
  final String? initialSubjectId;
  final bool initialExamMode;

  @override
  State<MaterialsScreen> createState() => _MaterialsScreenState();
}

class _MaterialsScreenState extends State<MaterialsScreen> {
  late Future<List<MaterialItem>> _future;
  List<Map<String, dynamic>> _semesters = [];
  String? _semesterId;
  String _query = '';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  bool _searchExpanded = false;
  bool _examMode = false;
  Future<List<MaterialItem>>? _examFuture;
  Future<ProgressSnapshot>? _progressFuture;
  final Set<String> _downloadingIds = <String>{};
  final DownloadedMaterialsStore _downloadStore = DownloadedMaterialsStore();
  final Map<String, DownloadedMaterial> _downloadedMaterials = <String, DownloadedMaterial>{};
  final Map<String, DownloadActionPhase> _downloadPhases = <String, DownloadActionPhase>{};
  final Map<String, double?> _downloadProgress = <String, double?>{};
  Future<void>? _downloadsLoadFuture;
  String? _downloadOwnerKey;
  bool _batchDownloading = false;
  int _batchCompleted = 0;
  int _batchTotal = 0;

  @override
  void initState() {
    super.initState();
    _semesterId = widget.initialSemesterId;
    _examMode = widget.initialExamMode;
    _future = _load();
    _downloadsLoadFuture = _loadDownloadedMaterials();
    MaterialDownloadRuntime.instance.addListener(_onDownloadRuntimeChanged);
  }

  @override
  void dispose() {
    MaterialDownloadRuntime.instance.removeListener(_onDownloadRuntimeChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _collapseSearch() {
    _searchFocusNode.unfocus();
    _searchController.clear();
    if (_searchExpanded || _query.isNotEmpty) {
      setState(() {
        _searchExpanded = false;
        _query = '';
      });
    }
  }

  void _onSearchTapOutside(PointerDownEvent event) {
    if (_searchExpanded) _collapseSearch();
  }

  void _changeSemester(String value) {
    if (value == _semesterId) return;
    _searchFocusNode.unfocus();
    _searchController.clear();
    final repository = AppDependencies.instance.materials;
    setState(() {
      _searchExpanded = false;
      _query = '';
      _semesterId = value;
      // Keep both lists as futures per active semester. Switching back and
      // forth between Materials/Exams does not rebuild the rest of the screen
      // or repeat the request.
      _future = repository.list(semesterId: value, subjectId: widget.initialSubjectId);
      _examFuture = repository.exams(semesterId: value, subjectId: widget.initialSubjectId);
    });
  }

  Future<String> _currentOwnerKey() async {
    final profile = await AppDependencies.instance.authStorage.profile;
    return (profile?['studentId'] ?? profile?['studentNumber'] ?? 'guest').toString();
  }

  Future<void> _loadDownloadedMaterials() async {
    try {
      final ownerKey = await _currentOwnerKey();
      final items = await _downloadStore.list(ownerKey: ownerKey);
      if (!mounted) return;
      setState(() {
        final ownerChanged = _downloadOwnerKey != ownerKey;
        _downloadOwnerKey = ownerKey;
        if (ownerChanged) {
          _downloadedMaterials.clear();
          _downloadPhases.clear();
          _downloadProgress.clear();
          for (final id in _downloadingIds) {
            _downloadPhases[id] = DownloadActionPhase.downloading;
          }
        }
        _downloadedMaterials.addEntries(
          items.map((item) => MapEntry(item.materialId, item)),
        );
        for (final item in items) {
          if (!_downloadingIds.contains(item.materialId)) {
            _downloadPhases[item.materialId] = DownloadActionPhase.view;
          }
        }
        for (final task in MaterialDownloadRuntime.instance.tasksForOwner(ownerKey)) {
          _downloadingIds.add(task.materialId);
          _downloadPhases[task.materialId] = DownloadActionPhase.downloading;
          _downloadProgress[task.materialId] = task.progress;
        }
      });
    } catch (_) {
      // A storage read failure should not block opening online material.
    }
  }

  void _onDownloadRuntimeChanged() {
    if (!mounted || _downloadOwnerKey == null) return;
    final previousActive = _downloadingIds.toSet();
    final tasks = MaterialDownloadRuntime.instance.tasksForOwner(_downloadOwnerKey!);
    setState(() {
      for (final task in tasks) {
        _downloadingIds.add(task.materialId);
        _downloadPhases[task.materialId] = DownloadActionPhase.downloading;
        _downloadProgress[task.materialId] = task.progress;
      }
      final activeIds = tasks.map((task) => task.materialId).toSet();
      for (final id in _downloadingIds.toList()) {
        if (!activeIds.contains(id) && !MaterialDownloadRuntime.instance.isActive(id)) {
          _downloadingIds.remove(id);
          _downloadProgress.remove(id);
          _downloadPhases[id] = _downloadedMaterials.containsKey(id)
              ? DownloadActionPhase.view
              : DownloadActionPhase.idle;
        }
      }
    });
    final currentActive = tasks.map((task) => task.materialId).toSet();
    final finished = previousActive.difference(currentActive);
    if (finished.isNotEmpty) {
      _downloadsLoadFuture = _loadDownloadedMaterials();
    }
  }

  Future<void> _toggleDownloadPause(String materialId) async {
    await MaterialDownloadRuntime.instance.togglePause(materialId);
    if (!mounted) return;
    final paused = MaterialDownloadRuntime.instance.isPaused(materialId);
    AppFeedback.show(
      context,
      message: paused ? 'تم إيقاف التنزيل مؤقتًا.' : 'استؤنف التنزيل.',
      type: AppFeedbackType.info,
    );
  }

  Future<void> _ensureDownloadsLoaded() async {
    await (_downloadsLoadFuture ??= _loadDownloadedMaterials());
    final ownerKey = await _currentOwnerKey();
    if (_downloadOwnerKey != ownerKey) {
      _downloadsLoadFuture = _loadDownloadedMaterials();
      await _downloadsLoadFuture;
    }
  }

  Future<DownloadedMaterial?> _findDownloadedMaterial(String materialId) async {
    await _ensureDownloadsLoaded();
    var item = _downloadedMaterials[materialId];
    try {
      if (item != null && await _downloadStore.isValidPdfFile(item.file)) {
        return item;
      }
      final ownerKey = await _currentOwnerKey();
      item = await _downloadStore.findByMaterialId(
        ownerKey: ownerKey,
        materialId: materialId,
      );
      if (item != null && mounted) {
        setState(() {
          _downloadedMaterials[materialId] = item!;
          _downloadPhases[materialId] = DownloadActionPhase.view;
        });
      } else if (mounted) {
        setState(() {
          _downloadedMaterials.remove(materialId);
          if (!_downloadingIds.contains(materialId)) {
            _downloadPhases[materialId] = DownloadActionPhase.idle;
          }
        });
      }
      return item;
    } on FileSystemException {
      if (mounted) {
        setState(() {
          _downloadedMaterials.remove(materialId);
          _downloadPhases[materialId] = DownloadActionPhase.idle;
        });
      }
      return null;
    }
  }

  Future<List<MaterialItem>> _load() async {

    _progressFuture ??= AppDependencies.instance.progress.getProgress();

    final repo = AppDependencies.instance.materials;
    final studentRepo = AppDependencies.instance.student;
    final results = await Future.wait([
      repo.semesters(),
      studentRepo.profile(),
    ]);
    final semesters = results[0] as List<Map<String, dynamic>>;
    final profile = results[1] as StudentProfile;
    final registeredSemesterId = profile.semesterId?.trim();
    final registeredExists = registeredSemesterId != null &&
        semesters.any((semester) => semester['id']?.toString() == registeredSemesterId);

    if (mounted) {
      setState(() {
        _semesters = semesters;
        if (_semesterId == null ||
            !semesters.any((semester) => semester['id']?.toString() == _semesterId)) {
          _semesterId = registeredExists
              ? registeredSemesterId
              : (semesters.isEmpty ? null : semesters.first['id']?.toString());
        }
      });
    }

    final rows = await repo.list(semesterId: _semesterId, subjectId: widget.initialSubjectId);
    if (_examMode) {
      _examFuture = repo.exams(semesterId: _semesterId, subjectId: widget.initialSubjectId);
    }
    return rows;
  }

  Future<void> _reload() async {
    _progressFuture = null;
    final future = _load();

    setState(() {
      _future = future;
      if (_examMode) {
        _examFuture = AppDependencies.instance.materials.exams(semesterId: _semesterId, subjectId: widget.initialSubjectId);
      }
    });

    try {
      await future;
    } catch (_) {
      // FutureBuilder owns the visible error state.
    }
  }



  Future<void> _openMaterial(MaterialItem material, {bool allowOutdatedLocalCopy = false}) async {
    final l10n = AppLocalizations.of(context);

    if ((material.mimeType ?? '').trim().toLowerCase() != 'application/pdf') return;

    try {
      if (MaterialDownloadRuntime.instance.isActive(material.id) &&
          !MaterialDownloadRuntime.instance.isPaused(material.id)) {
        AppFeedback.show(context, message: 'هذا الملف قيد التنزيل. أوقف التنزيل مؤقتًا قبل فتح نسخة الخادم.', type: AppFeedbackType.warning);
        return;
      }
      // When an existing transfer is paused, open the server copy rather than
      // a stale/partial local copy. A complete download is not an active task.
      final pausedTransfer = MaterialDownloadRuntime.instance.isActive(material.id) &&
          MaterialDownloadRuntime.instance.isPaused(material.id);
      final downloaded = pausedTransfer ? null : await _findDownloadedMaterial(material.id);
      if (!allowOutdatedLocalCopy && _isMaterialUpdateAvailable(material, downloaded)) {
        await _downloadMaterial(material, openWhenAlreadyDownloaded: false);
        if (!mounted) return;
        if (!_isMaterialUpdateAvailable(material, _downloadedMaterials[material.id])) {
          await _openMaterial(material);
        } else if (downloaded != null) {
          final oldCopyValid = await _downloadStore.isValidPdfFile(downloaded.file);
          if (!mounted) return;
          if (oldCopyValid) {
            AppFeedback.show(context, message: l10n.t('downloadUsingOlderCopy'), type: AppFeedbackType.warning);
            await _openMaterial(material, allowOutdatedLocalCopy: true);
          }
        }
        return;
      }
      final localFile = downloaded?.file;
      final hasLocalFile = localFile != null &&
          await _downloadStore.isValidPdfFile(localFile);
      final url = material.url?.trim();
      if (!hasLocalFile && (url == null || url.isEmpty)) {
        if (mounted) {
          AppFeedback.show(context, message: l10n.t('openMaterialUnavailable'), type: AppFeedbackType.warning);
        }
        return;
      }

      final token = await AppDependencies.instance.authStorage.accessToken;
      if (!hasLocalFile && (token == null || token.isEmpty)) {
        if (mounted) {
          AppFeedback.show(context, message: l10n.t('loginToOpenMaterial'), type: AppFeedbackType.info);
        }
        return;
      }

      // Opening a saved copy must still work in airplane mode. Progress sync is
      // best-effort and must never block access to the local PDF.
      if (!hasLocalFile && token != null && token.isNotEmpty) {
        try {
          await AppDependencies.instance.progress.record(
            materialId: material.id,
            eventType: 'open',
            progressPercent: 0,
          ).timeout(const Duration(seconds: 3));
        } catch (_) {
          // Offline progress can be reconciled on a later visit.
        }
      }

      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PdfMaterialViewerScreen(
            title: material.name,
            materialId: material.id,
            url: token == null || token.isEmpty
                ? null
                : Uri.parse('${AppConstants.apiBaseUrl}/api/v1/materials/${Uri.encodeComponent(material.id)}/file'),
            accessToken: token ?? '',
            localFile: hasLocalFile ? localFile : null,
          ),
        ),
      );
      if (mounted) {
        setState(() {
          _progressFuture = AppDependencies.instance.progress.getProgress();
        });
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.show(context, message: ErrorMessage.from(context, e, fallbackKey: 'openMaterialFailed'), type: AppFeedbackType.error);
      }
    }
  }

  Future<void> _openExam(MaterialItem exam, {bool allowOutdatedLocalCopy = false}) async {
    final l10n = AppLocalizations.of(context);
    // Unsupported formats never enter the reader; keep a silent guard for
    // stale or malformed API records.
    if ((exam.mimeType ?? '').trim().toLowerCase() != 'application/pdf') return;

    final downloaded = await _findDownloadedMaterial(exam.id);
    if (!allowOutdatedLocalCopy && _isMaterialUpdateAvailable(exam, downloaded)) {
      await _downloadMaterial(exam, openWhenAlreadyDownloaded: false);
      if (!mounted) return;
      if (!_isMaterialUpdateAvailable(exam, _downloadedMaterials[exam.id])) {
        await _openExam(exam);
      } else if (downloaded != null) {
        final oldCopyValid = await _downloadStore.isValidPdfFile(downloaded.file);
        if (!mounted) return;
        if (oldCopyValid) {
          AppFeedback.show(context, message: l10n.t('downloadUsingOlderCopy'), type: AppFeedbackType.warning);
          await _openExam(exam, allowOutdatedLocalCopy: true);
        }
      }
      return;
    }
    final localFile = downloaded?.file;
    final hasLocalFile = localFile != null &&
        await _downloadStore.isValidPdfFile(localFile);
    final token = await AppDependencies.instance.authStorage.accessToken;
    if (!hasLocalFile && (token == null || token.isEmpty)) {
      if (mounted) AppFeedback.show(context, message: l10n.t('loginToOpenMaterial'), type: AppFeedbackType.info);
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PdfMaterialViewerScreen(
      title: exam.name,
      materialId: exam.id,
      url: token == null || token.isEmpty
          ? null
          : Uri.parse('${AppConstants.apiBaseUrl}/api/v1/materials/${Uri.encodeComponent(exam.id)}/file'),
      accessToken: token ?? '',
      localFile: hasLocalFile ? localFile : null,
      trackProgress: false,
    )));
  }

  DownloadActionPhase _materialDownloadPhase(MaterialItem material) {
    final phase = _downloadPhases[material.id] ?? DownloadActionPhase.idle;
    if (phase == DownloadActionPhase.view &&
        _isMaterialUpdateAvailable(material, _downloadedMaterials[material.id])) {
      return DownloadActionPhase.idle;
    }
    return phase;
  }

  bool _isMaterialUpdateAvailable(MaterialItem material, DownloadedMaterial? saved) {
    if (saved == null) return false;
    final remoteSize = material.size;
    final remoteModified = DateTime.tryParse(material.modifiedAt ?? '');

    // Older downloads did not store source metadata. Refresh them once when
    // the API now provides a size or modification timestamp, then future
    // comparisons can be exact rather than guessing from the download date.
    if (saved.sourceSizeBytes == null &&
        saved.sourceModifiedAt == null &&
        ((remoteSize != null && remoteSize > 0) || remoteModified != null)) {
      return true;
    }

    if (remoteSize != null && remoteSize > 0 && saved.sourceSizeBytes != null &&
        remoteSize != saved.sourceSizeBytes) {
      return true;
    }

    final localModified = DateTime.tryParse(saved.sourceModifiedAt ?? '');
    if (remoteModified != null && localModified != null) {
      return remoteModified.difference(localModified).abs() > const Duration(seconds: 1);
    }
    return false;
  }

  ({int start, int? total})? _parseContentRange(String? value) {
    if (value == null) return null;
    final match = RegExp(r'^bytes\s+(\d+)-(\d+)/(\d+|\*)$', caseSensitive: false)
        .firstMatch(value.trim());
    if (match == null) return null;
    return (
      start: int.parse(match.group(1)!),
      total: match.group(3) == '*' ? null : int.tryParse(match.group(3)!),
    );
  }

  Future<void> _downloadSemesterMaterials(List<MaterialItem> allMaterials) async {
    if (_batchDownloading || _examMode) return;
    final l10n = AppLocalizations.of(context);
    await _ensureDownloadsLoaded();
    if (!mounted) return;

    final pdfs = allMaterials.where((item) =>
        (item.mimeType ?? '').toLowerCase() == 'application/pdf').toList();
    final pending = pdfs.where((item) {
      final saved = _downloadedMaterials[item.id];
      return saved == null || _isMaterialUpdateAvailable(item, saved);
    }).toList();

    if (pending.isEmpty) {
      AppFeedback.show(context, message: l10n.t('batchDownloadCurrent'), type: AppFeedbackType.info);
      return;
    }

    final selectedMaterials = await showDialog<List<MaterialItem>>(
      context: context,
      builder: (dialogContext) {
        final selectedIds = pending.map((item) => item.id).toSet();
        return StatefulBuilder(
          builder: (context, dialogSetState) {
            final selected = pending.where((item) => selectedIds.contains(item.id)).toList();
            final knownBytes = selected.fold<int>(0, (sum, item) => sum + (item.size ?? 0));
            final unknownSizes = selected.where((item) => item.size == null || item.size! <= 0).length;
            return AlertDialog(
              title: Text(l10n.t('batchDownload')),
              content: SizedBox(
                width: double.maxFinite,
                height: MediaQuery.of(context).size.height * 0.52,
                child: Column(
                  children: [
                    Text(
                      '${l10n.t('batchDownloadPrompt', {
                        'count': '${selected.length}',
                        'size': knownBytes > 0
                            ? _formatFileSize(knownBytes)
                            : l10n.t('downloadUnknownValue'),
                      })}'
                      '${unknownSizes > 0 ? '\n${l10n.t('batchDownloadUnknown', {'count': '$unknownSizes'})}' : ''}',
                      textAlign: TextAlign.end,
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        l10n.t('batchDownloadSelectInstruction'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: ListView.builder(
                        itemCount: pending.length,
                        itemBuilder: (context, index) {
                          final item = pending[index];
                          final checked = selectedIds.contains(item.id);
                          return CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: checked,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                              item.size != null && item.size! > 0
                                  ? _formatFileSize(item.size!)
                                  : l10n.t('downloadUnknownValue'),
                            ),
                            onChanged: (value) => dialogSetState(() {
                              if (value == true) {
                                selectedIds.add(item.id);
                              } else {
                                selectedIds.remove(item.id);
                              }
                            }),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(l10n.t('batchDownloadResumeHint'),
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.end),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(l10n.t('cancel')),
                ),
                FilledButton(
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.pop(dialogContext, selected),
                  child: Text(l10n.t('downloadAction')),
                ),
              ],
            );
          },
        );
      },
    );
    if (selectedMaterials == null || selectedMaterials.isEmpty || !mounted) return;

    final wifiOnly = await DownloadPreferences.wifiOnly;
    final connectedToWifi = wifiOnly ? await DownloadPreferences.isWifiConnected() : true;
    if (!mounted) return;
    if (wifiOnly && !connectedToWifi) {
      if (mounted) {
        AppFeedback.show(context, message: l10n.t('batchDownloadWifiBlocked'), type: AppFeedbackType.warning);
      }
      return;
    }

    setState(() {
      _batchDownloading = true;
      _batchCompleted = 0;
      _batchTotal = selectedMaterials.length;
    });
    var succeeded = 0;
    var failed = 0;
    try {
      for (final material in selectedMaterials) {
        if (!mounted) break;
        await _downloadMaterial(
          material,
          openWhenAlreadyDownloaded: false,
          showFeedback: false,
        );
        final phase = _downloadPhases[material.id];
        if (_downloadedMaterials.containsKey(material.id) &&
            phase != DownloadActionPhase.failed) {
          succeeded++;
        } else {
          failed++;
        }
        if (mounted) setState(() => _batchCompleted = succeeded + failed);
      }
    } finally {
      if (mounted) {
        setState(() => _batchDownloading = false);
        AppFeedback.show(
          context,
          message: l10n.t('batchDownloadComplete', {'success': '$succeeded', 'failed': '$failed'}),
          type: failed == 0 ? AppFeedbackType.success : AppFeedbackType.warning,
        );
      }
    }
  }

  Future<void> _downloadMaterial(
    MaterialItem material, {
    bool openWhenAlreadyDownloaded = true,
    bool showFeedback = true,
  }) async {
    if (_downloadingIds.contains(material.id)) return;
    final l10n = AppLocalizations.of(context);
    await _ensureDownloadsLoaded();
    if (!mounted || _downloadingIds.contains(material.id)) return;

    final existing = _downloadedMaterials[material.id];
    final updateAvailable = _isMaterialUpdateAvailable(material, existing);
    if (existing != null && !updateAvailable) {
      if (openWhenAlreadyDownloaded) {
        if (_examMode) {
          await _openExam(material);
        } else {
          await _openMaterial(material);
        }
      }
      return;
    }

    setState(() {
      _downloadingIds.add(material.id);
      _downloadPhases[material.id] = DownloadActionPhase.downloading;
      _downloadProgress[material.id] = 0.0;
    });

    final client = http.Client();
    String? startedOwnerKey;
    try {
      final ownerKey = await _currentOwnerKey();
      startedOwnerKey = ownerKey;
      MaterialDownloadRuntime.instance.start(
        materialId: material.id,
        title: material.name,
        ownerKey: ownerKey,
        totalBytes: material.size,
        progress: 0,
      );
      final token = await AppDependencies.instance.authStorage.accessToken;
      if (token == null || token.isEmpty) throw Exception(l10n.t('loginToOpenMaterial'));
      if ((material.mimeType ?? '').toLowerCase() != 'application/pdf') {
        throw Exception(l10n.t('notPdf'));
      }
      final wifiOnly = await DownloadPreferences.wifiOnly;
      final connectedToWifi = wifiOnly ? await DownloadPreferences.isWifiConnected() : true;
      if (wifiOnly && !connectedToWifi) {
        throw Exception(l10n.t('batchDownloadWifiBlocked'));
      }

      final partialFile = await _downloadStore.partialFile(
        ownerKey: ownerKey,
        materialId: material.id,
      );
      var partialMetadata = await _downloadStore.readPartialMetadata(
        ownerKey: ownerKey,
        materialId: material.id,
      );
      if (await partialFile.exists()) {
        final storedSourceVersion = partialMetadata?['sourceModifiedAt']?.toString();
        final currentSourceVersion = material.modifiedAt;
        final versionChanged = storedSourceVersion != currentSourceVersion;
        final metadataMissing = partialMetadata == null;
        final hasValidator = (partialMetadata?['etag']?.toString().isNotEmpty ?? false) ||
            (partialMetadata?['lastModified']?.toString().isNotEmpty ?? false);
        final cannotSafelyResume = !hasValidator;
        final partialInvalid = !await _downloadStore.isResumablePartial(partialFile);
        if (versionChanged || metadataMissing || cannotSafelyResume || partialInvalid) {
          await partialFile.delete();
          await _downloadStore.clearPartialMetadata(ownerKey: ownerKey, materialId: material.id);
          partialMetadata = null;
        }
      } else if (partialMetadata != null) {
        await _downloadStore.clearPartialMetadata(ownerKey: ownerKey, materialId: material.id);
        partialMetadata = null;
      }
      var offset = await partialFile.exists() ? await partialFile.length() : 0;
      if (offset > 0 && material.size != null && material.size! > 0) {
        final ratio = (offset / material.size!).clamp(0.0, 1.0).toDouble();
        MaterialDownloadRuntime.instance.update(material.id, progress: ratio, totalBytes: material.size);
        if (mounted) setState(() => _downloadProgress[material.id] = ratio);
      }

      final uri = Uri.parse(
        '${AppConstants.apiBaseUrl}/api/v1/materials/${Uri.encodeComponent(material.id)}/file',
      );
      Future<http.StreamedResponse> sendRequest(int startAt) async {
        final request = http.Request('GET', uri)
          ..headers['Authorization'] = 'Bearer $token'
          ..headers['Accept'] = 'application/pdf';
        if (startAt > 0) {
          request.headers['Range'] = 'bytes=$startAt-';
          final validator = partialMetadata?['etag']?.toString();
          final lastModified = partialMetadata?['lastModified']?.toString();
          if (validator != null && validator.isNotEmpty) {
            request.headers['If-Range'] = validator;
          } else if (lastModified != null && lastModified.isNotEmpty) {
            request.headers['If-Range'] = lastModified;
          }
        }
        return client.send(request).timeout(const Duration(minutes: 3));
      }

      var response = await sendRequest(offset);
      if (response.statusCode == 416 && offset > 0) {
        await response.stream.drain();
        if (await partialFile.exists()) await partialFile.delete();
        await _downloadStore.clearPartialMetadata(ownerKey: ownerKey, materialId: material.id);
        partialMetadata = null;
        offset = 0;
        response = await sendRequest(0);
      }

      if (response.statusCode != 200 && response.statusCode != 206) {
        await response.stream.drain();
        throw Exception(l10n.t('downloadHttpError', {'status': '${response.statusCode}'}));
      }

      if (response.statusCode == 206) {
        final range = _parseContentRange(response.headers['content-range']);
        if (range == null || range.start != offset) {
          await response.stream.drain();
          if (await partialFile.exists()) await partialFile.delete();
          await _downloadStore.clearPartialMetadata(ownerKey: ownerKey, materialId: material.id);
          partialMetadata = null;
          offset = 0;
          response = await sendRequest(0);
          if (response.statusCode != 200 && response.statusCode != 206) {
            await response.stream.drain();
            throw Exception(l10n.t('downloadResumeError'));
          }
          if (response.statusCode == 206) {
            final retryRange = _parseContentRange(response.headers['content-range']);
            if (retryRange == null || retryRange.start != 0) {
              await response.stream.drain();
              throw Exception(l10n.t('downloadRangeError'));
            }
          }
        }
      } else if (offset > 0) {
        // The server ignored Range or If-Range detected a newer source version.
        await partialFile.writeAsBytes(const <int>[], flush: true);
        offset = 0;
      }

      final nextPartialMetadata = <String, dynamic>{
        'sourceModifiedAt': material.modifiedAt,
        'etag': response.headers['etag'] ?? partialMetadata?['etag'],
        'lastModified': response.headers['last-modified'] ?? partialMetadata?['lastModified'],
      };
      await _downloadStore.writePartialMetadata(
        ownerKey: ownerKey,
        materialId: material.id,
        metadata: nextPartialMetadata,
      );
      partialMetadata = nextPartialMetadata;

      final contentType = (response.headers['content-type'] ?? '').toLowerCase();
      if (contentType.isNotEmpty &&
          !contentType.contains('application/pdf') &&
          !contentType.contains('application/octet-stream')) {
        await response.stream.drain();
        throw Exception(l10n.t('downloadContentTypeError'));
      }

      final contentRange = _parseContentRange(response.headers['content-range']);
      final encoded = (response.headers['content-encoding'] ?? '').toLowerCase();
      final canTrustLength = encoded.isEmpty || encoded == 'identity';
      final expectedTotal = response.statusCode == 206
          ? (contentRange?.total ?? material.size)
          : (canTrustLength ? (response.contentLength ?? material.size) : null);
      final output = await partialFile.open(
        mode: offset > 0 ? FileMode.append : FileMode.write,
      );
      var receivedThisRequest = 0;
      var lastShownPercent = -1;
      try {
        await for (final chunk in response.stream) {
          await MaterialDownloadRuntime.instance.waitUntilResumed(material.id);
          await output.writeFrom(chunk);
          receivedThisRequest += chunk.length;
          final currentBytes = offset + receivedThisRequest;
          final totalBytes = expectedTotal ?? material.size;
          if (totalBytes != null && totalBytes > 0) {
            final ratio = (currentBytes / totalBytes).clamp(0.0, 1.0).toDouble();
            final shownPercent = (ratio * 100).round();
            if (shownPercent != lastShownPercent) {
              lastShownPercent = shownPercent;
              // Runtime progress survives page navigation; only widget-local
              // rendering is conditional on this MaterialsScreen still mounted.
              MaterialDownloadRuntime.instance.update(material.id, progress: ratio, totalBytes: totalBytes);
              if (mounted) setState(() => _downloadProgress[material.id] = ratio);
            }
          } else if (mounted && _downloadProgress[material.id] != null) {
            setState(() => _downloadProgress[material.id] = null);
          }
        }
        await output.flush();
      } finally {
        await output.close();
      }

      final finalLength = await partialFile.length();
      if (expectedTotal != null && finalLength != expectedTotal) {
        if (finalLength > expectedTotal && await partialFile.exists()) {
          await partialFile.delete();
        }
        throw Exception(l10n.t('downloadIncomplete'));
      }
      if (!await _downloadStore.isValidPdfFile(partialFile)) {
        if (expectedTotal != null && finalLength >= expectedTotal && await partialFile.exists()) {
          await partialFile.delete();
          await _downloadStore.clearPartialMetadata(ownerKey: ownerKey, materialId: material.id);
        }
        throw Exception(l10n.t('downloadCorrupt'));
      }

      final saved = await _downloadStore.saveCompletedFile(
        ownerKey: ownerKey,
        materialId: material.id,
        title: material.name,
        temporaryFile: partialFile,
        sourceModifiedAt: material.modifiedAt,
        sourceSizeBytes: material.size,
        exportToPublicDownloads: await DownloadPreferences.exportToPublicDownloads,
      );
      MaterialDownloadRuntime.instance.finish(material.id);
      if (!mounted) return;
      final activeOwnerKey = await _currentOwnerKey();
      if (activeOwnerKey != ownerKey) {
        _downloadsLoadFuture = _loadDownloadedMaterials();
        return;
      }

      setState(() {
        _downloadedMaterials[material.id] = saved.item;
        _downloadPhases[material.id] = DownloadActionPhase.success;
        _downloadProgress.remove(material.id);
      });
      if (showFeedback) {
        final message = saved.savedToPublicDownloads
            ? l10n.t('downloadSavedPublic', {'name': material.name})
            : l10n.t('downloadSavedOffline', {'name': material.name});
        if (mounted) AppFeedback.show(context, message: message, type: AppFeedbackType.success);
      }
    } catch (e) {
      MaterialDownloadRuntime.instance.finish(material.id);
      if (!mounted) return;
      var ownerStillActive = true;
      try {
        final activeOwnerKey = await _currentOwnerKey();
        ownerStillActive = startedOwnerKey == null || activeOwnerKey == startedOwnerKey;
      } catch (_) {
        // Preserve the visible failure if the account identity itself cannot be read.
      }
      if (!ownerStillActive) {
        _downloadsLoadFuture = _loadDownloadedMaterials();
        return;
      }
      setState(() {
        _downloadPhases[material.id] = DownloadActionPhase.failed;
        _downloadProgress.remove(material.id);
      });
      if (showFeedback && mounted) {
        final message = e is Exception && e.toString().contains('HTTP')
            ? e.toString().replaceFirst('Exception: ', '')
            : e.toString().replaceFirst('Exception: ', '').isNotEmpty
                ? e.toString().replaceFirst('Exception: ', '')
                : l10n.t('downloadFailed');
        AppFeedback.show(context, message: message, type: AppFeedbackType.error);
      }
    } finally {
      MaterialDownloadRuntime.instance.finish(material.id);
      client.close();
      if (mounted) {
        setState(() {
          _downloadingIds.remove(material.id);
          if (_downloadPhases[material.id] == DownloadActionPhase.downloading) {
            _downloadPhases[material.id] = _downloadedMaterials.containsKey(material.id)
                ? DownloadActionPhase.view
                : DownloadActionPhase.idle;
          }
        });
      }
    }
  }

  void _finishSuccessAnimation(String materialId) {
    if (!mounted || _downloadPhases[materialId] != DownloadActionPhase.success) return;
    setState(() => _downloadPhases[materialId] = DownloadActionPhase.view);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return ResponsiveContent(
      padding: EdgeInsets.zero,
      child: TrinexRefresh(
        onRefresh: _reload,
        child: FutureBuilder<List<MaterialItem>>(
        future: _examMode ? (_examFuture ??= AppDependencies.instance.materials.exams(semesterId: _semesterId, subjectId: widget.initialSubjectId)) : _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 14, 30),
              children: const [
                ShimmerBox(width: 150, height: 20),
                SizedBox(height: 8),
                ShimmerBox(width: double.infinity, height: 11),
                SizedBox(height: 16),
                MaterialRowSkeleton(count: 4),
              ],
            );
          }

          if (snapshot.hasError) {
            final Object e = snapshot.error ?? Exception('Unknown error');
            if (e is ApiException && (e.kind == ApiErrorKind.auth || e.code == 'AUTH_REQUIRED')) return const LoginRequiredCard();
            return AppStateView.error(
              icon: e is ApiException && e.kind == ApiErrorKind.server
                  ? Icons.cloud_off_outlined
                  : Icons.wifi_off_outlined,
              message: e is ApiException ? e.message : l10n.t('connectionFailed'),
              retry: _reload,
            );
          }

          final all = (snapshot.data ?? const <MaterialItem>[])
              .where((material) => (material.mimeType ?? '').trim().toLowerCase() == 'application/pdf')
              .toList(growable: false);

          final filtered = all
              .where(
                (material) =>
                    _query.isEmpty ||
                    '${material.name} '
                            '${material.subject ?? ''} '
                            '${material.subjectCode ?? ''}'
                        .toLowerCase()
                        .contains(_query.toLowerCase()),
              )
              .toList();

          final groups = <String, List<MaterialItem>>{};
          final groupTitles = <String, String>{};

          for (final material in filtered) {
            final subjectId = material.subjectId?.trim();
            final title = material.subject?.trim().isNotEmpty == true
                ? material.subject!.trim()
                : l10n.t('materials');
            final groupKey = subjectId != null && subjectId.isNotEmpty
                ? subjectId
                : 'name:$title';
            groupTitles[groupKey] = title;
            groups.putIfAbsent(groupKey, () => <MaterialItem>[]).add(material);
          }

          return ListView(
            padding: const EdgeInsetsDirectional.fromSTEB(
              DesignTokens.space16,
              DesignTokens.space12,
              DesignTokens.space16,
              92,
            ),
            children: [
              if (snapshot.connectionState == ConnectionState.waiting)
                const LinearProgressIndicator(minHeight: 2),
              Text(
                l10n.t(_examMode ? 'previousExamsTitle' : 'materialsTitle'),
                textAlign: TextAlign.end,
                style: const TextStyle(
                  fontSize: 20.2,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.t(_examMode ? 'previousExamsSubtitle' : 'materialsSubtitle'),
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: context.colors.onSurfaceVariant,
                  fontSize: 11.5,
                ),
              ),
              const SizedBox(height: 14),
              // Semester selector and search share a row. The search field
              // expands over the selector, while batch download occupies the
              // selector's former position in the controls row below.
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  return TapRegion(
                    onTapOutside: _onSearchTapOutside,
                    child: SizedBox(
                      height: 54,
                      width: width,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: Row(
                              children: [
                                if (_semesters.isNotEmpty && !_searchExpanded)
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsetsDirectional.only(end: 58),
                                      child: DropdownButtonFormField<String>(
                                        initialValue: _semesterId,
                                        isExpanded: true,
                                        alignment: Alignment.centerRight,
                                        icon: const Icon(Icons.expand_more_rounded, size: 24),
                                        items: [
                                          for (final semester in _semesters)
                                            DropdownMenuItem(
                                              value: semester['id']?.toString(),
                                              child: Text(
                                                semester['name_ar']?.toString() ?? l10n.t('semester'),
                                                textAlign: TextAlign.start,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                        ],
                                        onChanged: (value) {
                                          if (value != null) _changeSemester(value);
                                        },
                                        decoration: InputDecoration(
                                          labelText: l10n.t('semester'),
                                          contentPadding: const EdgeInsetsDirectional.fromSTEB(14, 14, 10, 14),
                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                                        ),
                                      ),
                                    ),
                                  )
                                else
                                  const Spacer(),
                              ],
                            ),
                          ),
                          AnimatedPositionedDirectional(
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeInOutCubic,
                            end: 0,
                            top: 3,
                            width: _searchExpanded ? width : 48,
                            height: 48,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeInOutCubic,
                              decoration: BoxDecoration(
                                color: context.colors.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(_searchExpanded ? 16 : 24),
                                border: Border.all(color: context.colors.outlineVariant),
                              ),
                              child: _searchExpanded
                                  ? Row(
                                      children: [
                                        const SizedBox(width: 14),
                                        Icon(Icons.search_rounded, color: context.colors.onSurfaceVariant),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TextField(
                                            controller: _searchController,
                                            focusNode: _searchFocusNode,
                                            autofocus: true,
                                            onChanged: (value) => setState(() => _query = value),
                                            textInputAction: TextInputAction.search,
                                            decoration: InputDecoration(
                                              hintText: l10n.t('search'),
                                              filled: true,
                                              fillColor: context.colors.surfaceContainerLow,
                                              border: InputBorder.none,
                                              enabledBorder: InputBorder.none,
                                              focusedBorder: InputBorder.none,
                                              isDense: true,
                                              contentPadding: EdgeInsets.zero,
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: l10n.t('cancel'),
                                          visualDensity: VisualDensity.compact,
                                          onPressed: _collapseSearch,
                                          icon: const Icon(Icons.close_rounded),
                                        ),
                                      ],
                                    )
                                  : IconButton(
                                      tooltip: l10n.t('search'),
                                      onPressed: () {
                                        setState(() {
                                          _searchExpanded = true;
                                                                            });
                                        WidgetsBinding.instance.addPostFrameCallback((_) {
                                          if (mounted) _searchFocusNode.requestFocus();
                                        });
                                      },
                                      icon: const Icon(Icons.search_rounded),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 6,
                    child: SizedBox(
                      height: 54,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          side: BorderSide(color: context.colors.outlineVariant),
                        ),
                        onPressed: _examMode || _batchDownloading
                            ? null
                            : () => _downloadSemesterMaterials(all),
                        icon: Icon(_batchDownloading ? Icons.downloading_rounded : Icons.download_for_offline_rounded, size: 19),
                        label: Text(
                          _batchDownloading
                              ? l10n.t('batchDownloadingProgress', {'done': '$_batchCompleted', 'total': '$_batchTotal'})
                              : l10n.t('batchDownload'),
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 5,
                    child: SizedBox(
                      height: 54,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          side: BorderSide(color: context.colors.outlineVariant),
                        ),
                        onPressed: () {
                          _searchController.clear();
                          _searchFocusNode.unfocus();
                          setState(() {
                            _searchExpanded = false;
                                                  _query = '';
                            _examMode = !_examMode;
                            if (_examMode) {
                              _examFuture ??= AppDependencies.instance.materials.exams(
                                semesterId: _semesterId,
                                subjectId: widget.initialSubjectId,
                              );
                            }
                          });
                        },
                        icon: Icon(_examMode ? Icons.menu_book_rounded : Icons.assignment_rounded, size: 19),
                        label: Text(
                          l10n.t(_examMode ? 'studyMaterialsButton' : 'previousExamsButton'),
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_batchDownloading && !_examMode) ...[
                const SizedBox(height: 7),
                LinearProgressIndicator(
                  value: _batchTotal == 0 ? null : _batchCompleted / _batchTotal,
                  minHeight: 5,
                ),
              ],
              const SizedBox(height: 12),
              const SizedBox(height: 12),
              if (groups.isEmpty)
                AppCard(
                  child: Text(
                    l10n.t('noData'),
                    textAlign: TextAlign.center,
                  ),
                )
              else
                for (final entry in groups.entries)
                  Padding(
                    padding:
                        const EdgeInsets.only(bottom: 9),
                    child: AppCard(
                      padding: EdgeInsets.zero,
                      child: ExpansionTile(
                        title: Text(
                          groupTitles[entry.key] ?? entry.key,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                        subtitle: Text(
                          l10n.t('filesCount', {'count': '${entry.value.length}'}),
                          style: TextStyle(
                            color:
                                context.colors.onSurfaceVariant,
                            fontSize: 10,
                          ),
                        ),
                        children: [
                          if (!_examMode && !entry.key.startsWith('name:'))
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 8),
                                child: TextButton.icon(
                                  onPressed: () => context.push(
                                    '/materials/subject/${Uri.encodeComponent(entry.key)}?semesterId=${Uri.encodeComponent(_semesterId ?? '')}',
                                  ),
                                  icon: const Icon(Icons.open_in_new_rounded, size: 17),
                                  label: Text(l10n.t('openSubjectPage')),
                                ),
                              ),
                            ),
                          for (final material in entry.value)
                            _MaterialRow(
                              material: material,
                              updateAvailable: _isMaterialUpdateAvailable(
                                material,
                                _downloadedMaterials[material.id],
                              ),
                              progressFuture: _examMode ? null : _progressFuture,
                              showProgress: !_examMode,
                              downloadTooltip: _isMaterialUpdateAvailable(
                                      material,
                                      _downloadedMaterials[material.id],
                                    )
                                  ? l10n.t('updateFile')
                                  : l10n.t(_examMode ? 'downloadExam' : 'downloadSheet'),
                              onTap: () => _examMode ? _openExam(material) : _openMaterial(material),
                              onDownload: () => _downloadMaterial(material),
                              onView: () => _examMode ? _openExam(material) : _openMaterial(material),
                              downloadPhase: _materialDownloadPhase(material),
                              downloadProgress: _downloadProgress[material.id],
                              downloadPaused: MaterialDownloadRuntime.instance.isPaused(material.id),
                              onProgressTap: MaterialDownloadRuntime.instance.isActive(material.id) ? () => _toggleDownloadPause(material.id) : null,
                              onSuccessAnimationComplete: () => _finishSuccessAnimation(material.id),
                            ),
                        ],
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
      ),
    );
  }
}


