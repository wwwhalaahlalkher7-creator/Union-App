import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'downloaded_materials_store.dart';
import 'material_download_runtime.dart';

/// Native, persistent transfer engine for study materials.
/// Task IDs and directories are namespaced by a one-way local hash of the
/// account key so a second account cannot attach to another account's task.
class MaterialBackgroundDownloadService {
  MaterialBackgroundDownloadService._();
  static final MaterialBackgroundDownloadService instance =
      MaterialBackgroundDownloadService._();

  static const String _group = 'union_materials_v1';
  bool _started = false;
  Future<void>? _starting;
  final Map<String, List<VoidCallback>> _transferListeners = {};
  MaterialDownloadNotificationTap? _pendingTap;
  late final StreamController<MaterialDownloadNotificationTap> _taps =
      StreamController<MaterialDownloadNotificationTap>.broadcast(
    onListen: () {
      final pending = _pendingTap;
      if (pending != null) {
        _pendingTap = null;
        scheduleMicrotask(() => _taps.add(pending));
      }
    },
  );

  Stream<MaterialDownloadNotificationTap> get notificationTaps => _taps.stream;

  void _publishTap(MaterialDownloadNotificationTap tap) {
    if (_taps.hasListener) {
      _taps.add(tap);
    } else {
      _pendingTap = tap;
    }
  }

  String ownerHashFor(String value) => _hash(value);

  String _hash(String value) => sha256.convert(utf8.encode(value)).toString().substring(0, 24);

  Future<void> initialize() async {
    if (_started) return;
    _starting ??= _initialize();
    try {
      await _starting;
    } catch (_) {
      _starting = null;
      rethrow;
    }
  }

  Future<void> _initialize() async {
    try {
      final downloader = FileDownloader();
      downloader
        ..registerCallbacks(
          taskNotificationTapCallback: (task, notificationType) {
            try {
              final metadata = jsonDecode(task.metaData);
              if (metadata is Map) {
                _publishTap(MaterialDownloadNotificationTap(
                  ownerHash: metadata['ownerHash'].toString(),
                  materialId: metadata['materialId'].toString(),
                  taskId: task.taskId,
                  notificationType: notificationType,
                  title: metadata['title']?.toString() ?? task.displayName,
                  sourceModifiedAt: metadata['sourceModifiedAt']?.toString(),
                  expectedBytes: int.tryParse(metadata['expectedBytes']?.toString() ?? ''),
                ));
              }
            } catch (_) {
              // Ignore malformed/legacy task metadata.
            }
          },
        )
        ..configureNotificationForGroup(
          _group,
          running: const TaskNotification('جارٍ تنزيل المادة', '{displayName}'),
          complete: const TaskNotification('اكتمل تنزيل المادة', '{displayName}'),
          error: const TaskNotification('تعذّر تنزيل المادة', '{displayName}'),
          paused: const TaskNotification('توقّف تنزيل المادة مؤقتًا', '{displayName}'),
          progressBar: true,
        );
      await downloader.start(autoCleanDatabase: true);
      await downloader.transfers.rehydrateFromDatabase(group: _group);
      _started = true;
    } catch (error, stack) {
      debugPrint('Material background downloader initialization failed: $error\n$stack');
      rethrow;
    }
  }

  bool responseValidatorSupported(String? value) => value != null && value.isNotEmpty;

  Future<void> syncActiveTasksForOwner(String ownerKey) async {
    await initialize();
    final ownerHash = _hash(ownerKey);
    for (final transfer in FileDownloader().transfers.notifier.value) {
      final task = transfer.task;
      Map<String, dynamic> metadata;
      try {
        final decoded = jsonDecode(task.metaData);
        if (decoded is! Map) continue;
        metadata = Map<String, dynamic>.from(decoded);
      } catch (_) {
        continue;
      }
      if (metadata['ownerHash'] != ownerHash) continue;
      final materialId = metadata['materialId']?.toString() ?? '';
      if (materialId.isEmpty || transfer.statusNotifier.value.isFinalState) continue;
      if (!_transferListeners.containsKey(transfer.taskId)) {
        void updateProgress() {
          final progress = transfer.progressNotifier.value;
          if (progress != null && progress >= 0) {
            MaterialDownloadRuntime.instance.update(materialId, progress: progress);
          }
        }
        void updateStatus() {
          if (transfer.statusNotifier.value.isFinalState) {
            transfer.progressNotifier.removeListener(updateProgress);
            transfer.statusNotifier.removeListener(updateStatus);
            _transferListeners.remove(transfer.taskId);
          }
        }
        transfer.progressNotifier.addListener(updateProgress);
        transfer.statusNotifier.addListener(updateStatus);
        _transferListeners[transfer.taskId] = [updateProgress, updateStatus];
      }
      if (!MaterialDownloadRuntime.instance.isActive(materialId)) {
        MaterialDownloadRuntime.instance.start(
          materialId: materialId,
          title: metadata['title']?.toString() ?? task.displayName,
          ownerKey: ownerKey,
          progress: (transfer.progressNotifier.value ?? 0.0).clamp(0.0, 1.0).toDouble(),
          totalBytes: int.tryParse(metadata['expectedBytes']?.toString() ?? ''),
        );
      }
      MaterialDownloadRuntime.instance.update(
        materialId,
        progress: (transfer.progressNotifier.value ?? 0.0).clamp(0.0, 1.0).toDouble(),
      );
      if (transfer.statusNotifier.value == TaskStatus.paused &&
          !MaterialDownloadRuntime.instance.isPaused(materialId)) {
        await MaterialDownloadRuntime.instance.togglePause(materialId);
      }
    }
  }

  Future<void> reconcileCompletedForOwner(String ownerKey) async {
    await initialize();
    final ownerHash = _hash(ownerKey);
    final records = await FileDownloader().database.allRecords(group: _group);
    final store = DownloadedMaterialsStore();
    for (final record in records) {
      if (record.status != TaskStatus.complete) continue;
      final task = record.task;
      Map<String, dynamic> metadata;
      try {
        final decoded = jsonDecode(task.metaData);
        if (decoded is! Map) continue;
        metadata = Map<String, dynamic>.from(decoded);
      } catch (_) {
        continue;
      }
      if (metadata['ownerHash'] != ownerHash) continue;
      final materialId = metadata['materialId']?.toString() ?? '';
      if (materialId.isEmpty || MaterialDownloadRuntime.instance.isActive(materialId)) continue;
      final sourceModifiedAt = metadata['sourceModifiedAt']?.toString();
      final existing = await store.findByMaterialId(ownerKey: ownerKey, materialId: materialId);
      if (existing != null && existing.sourceModifiedAt == sourceModifiedAt) continue;
      final transfer = FileDownloader().transfers.forId(record.taskId);
      if (transfer == null) continue;
      try {
        final file = await transfer.file;
        if (!await store.isValidPdfFile(file)) continue;
        final expectedBytes = int.tryParse(metadata['expectedBytes']?.toString() ?? '');
        final actualBytes = await file.length();
        if (expectedBytes != null && expectedBytes > 0 && expectedBytes != actualBytes) continue;
        await store.saveCompletedFile(
          ownerKey: ownerKey,
          materialId: materialId,
          title: metadata['title']?.toString() ?? task.displayName,
          temporaryFile: file,
          sourceModifiedAt: sourceModifiedAt,
          sourceSizeBytes: expectedBytes,
        );
      } catch (error) {
        debugPrint('Could not reconcile completed material transfer ${record.taskId}: $error');
      }
    }
  }

  Future<bool> finalizeCompletedTask({
    required MaterialDownloadNotificationTap tap,
    required String ownerKey,
  }) async {
    if (tap.notificationType != NotificationType.complete ||
        ownerHashFor(ownerKey) != tap.ownerHash ||
        MaterialDownloadRuntime.instance.isActive(tap.materialId)) {
      return false;
    }
    await initialize();
    final store = DownloadedMaterialsStore();
    final existing = await store.findByMaterialId(ownerKey: ownerKey, materialId: tap.materialId);
    if (existing != null && existing.sourceModifiedAt == tap.sourceModifiedAt) return true;
    final transfer = FileDownloader().transfers.forId(tap.taskId);
    if (transfer == null) return false;
    final file = await transfer.file;
    if (!await store.isValidPdfFile(file)) return false;
    final length = await file.length();
    if (tap.expectedBytes != null && tap.expectedBytes! > 0 && length != tap.expectedBytes) return false;
    await store.saveCompletedFile(
      ownerKey: ownerKey,
      materialId: tap.materialId,
      title: tap.title,
      temporaryFile: file,
      sourceModifiedAt: tap.sourceModifiedAt,
      sourceSizeBytes: tap.expectedBytes,
    );
    return true;
  }

  Future<File> download({
    required String url,
    required String accessToken,
    required String ownerKey,
    required String materialId,
    required String title,
    required bool requiresWifi,
    String? sourceModifiedAt,
    int? expectedBytes,
    void Function(double progress)? onProgress,
  }) async {
    await initialize();
    final ownerHash = _hash(ownerKey);
    final materialHash = _hash(materialId);
    final versionHash = _hash('${sourceModifiedAt ?? ''}:${expectedBytes ?? 0}');
    await reconcileCompletedForOwner(ownerKey);
    final taskPrefix = 'union_mat_${ownerHash}_${materialHash}_$versionHash';
    final existingCandidates = FileDownloader().transfers.notifier.value.where((candidate) {
      if (!candidate.taskId.startsWith('${taskPrefix}_') || candidate.statusNotifier.value.isFinalState) return false;
      try {
        final data = jsonDecode(candidate.task.metaData);
        return data is Map && data['ownerHash'] == ownerHash &&
            data['materialId'] == materialId && data['sourceModifiedAt'] == sourceModifiedAt;
      } catch (_) {
        return false;
      }
    }).toList(growable: false);
    final existingTransfer = existingCandidates.isEmpty ? null : existingCandidates.first;

    // Probe the upstream validator once. The same If-Range value is then sent
    // on native resume requests, preventing bytes from different revisions
    // being concatenated into one PDF. Without a validator, resume is disabled.
    String? resumeValidator;
    var supportsByteRanges = false;
    final probeClient = http.Client();
    try {
      final probe = http.Request('GET', Uri.parse(url))
        ..headers['Authorization'] = 'Bearer $accessToken'
        ..headers['Accept'] = 'application/pdf'
        ..headers['Range'] = 'bytes=0-0';
      final response = await probeClient.send(probe).timeout(const Duration(seconds: 25));
      final contentRange = response.headers['content-range'] ?? '';
      supportsByteRanges = response.statusCode == 206 &&
          RegExp(r'^bytes 0-0/\d+$', caseSensitive: false).hasMatch(contentRange.trim());
      resumeValidator = response.headers['etag'];
      if (resumeValidator != null && resumeValidator.trimLeft().startsWith('W/')) {
        resumeValidator = null;
      }
      if (resumeValidator == null || resumeValidator.isEmpty) {
        resumeValidator = response.headers['last-modified'];
      }
      if (response.statusCode == 206) {
        await response.stream.drain().timeout(const Duration(seconds: 25));
      } else {
        await response.stream.listen((_) {}).cancel();
      }
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw HttpException('تعذر التحقق من ملف المادة (${response.statusCode}).');
      }
    } finally {
      probeClient.close();
    }
    final canSafelyResume = supportsByteRanges && responseValidatorSupported(resumeValidator);
    final attemptId = DateTime.now().microsecondsSinceEpoch.toString();
    final task = DownloadTask(
      taskId: '${taskPrefix}_$attemptId',
      url: url,
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Accept': 'application/pdf',
        if (canSafelyResume) 'If-Range': resumeValidator!,
      },
      filename: '$materialHash-$attemptId.pdf.part',
      directory: 'union_materials/$ownerHash',
      baseDirectory: BaseDirectory.applicationSupport,
      group: _group,
      updates: Updates.statusAndProgress,
      retries: 3,
      allowPause: canSafelyResume,
      requiresWiFi: requiresWifi,
      displayName: title,
      metaData: jsonEncode({
        'ownerHash': ownerHash,
        'materialId': materialId,
        'title': title,
        'sourceModifiedAt': sourceModifiedAt,
        'expectedBytes': expectedBytes,
      }),
      transferHints: canSafelyResume ? const {TransferHint.largeFile} : const {},
    );
    final transfer = existingTransfer ?? await FileDownloader().transfers.getOrStart(task);
    void reportProgress() {
      final value = transfer.progressNotifier.value;
      if (value != null && value >= 0) {
        onProgress?.call(value.clamp(0.0, 1.0).toDouble());
      }
    }
    transfer.progressNotifier.addListener(reportProgress);
    try {
      reportProgress();
      final result = await transfer.result;
      if (result.status != TaskStatus.complete) {
        throw FileSystemException('تعذّر إكمال تنزيل المادة (${result.status}).');
      }
    } finally {
      transfer.progressNotifier.removeListener(reportProgress);
    }
    final file = await transfer.file;
    if (!await file.exists() || await file.length() < 8) {
      throw const FileSystemException('ملف التنزيل غير مكتمل.');
    }
    return file;
  }

  Future<bool> setPaused({required String ownerKey, required String materialId, required bool paused}) async {
    await initialize();
    final taskId = 'union_mat_${_hash(ownerKey)}_${_hash(materialId)}';
    final matches = FileDownloader().transfers.notifier.value
        .where((transfer) => transfer.taskId.startsWith(taskId));
    var changed = false;
    for (final transfer in matches) {
      if (paused) {
        changed = await transfer.pause() || changed;
      } else {
        changed = await transfer.resume() || changed;
      }
    }
    return changed;
  }
}

class MaterialDownloadNotificationTap {
  const MaterialDownloadNotificationTap({
    required this.ownerHash,
    required this.materialId,
    required this.taskId,
    required this.notificationType,
    required this.title,
    this.sourceModifiedAt,
    this.expectedBytes,
  });
  final String ownerHash;
  final String materialId;
  final String taskId;
  final NotificationType notificationType;
  final String title;
  final String? sourceModifiedAt;
  final int? expectedBytes;
}
