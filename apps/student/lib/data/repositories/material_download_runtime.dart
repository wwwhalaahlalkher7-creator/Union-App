import 'dart:async';

import 'package:flutter/foundation.dart';

class MaterialDownloadTask {
  MaterialDownloadTask({
    required this.materialId,
    required this.title,
    required this.ownerKey,
    this.progress,
    this.totalBytes,
  });

  final String materialId;
  final String title;
  final String ownerKey;
  double? progress;
  int? totalBytes;
  bool isPaused = false;
  Completer<void>? _resume;

  Future<void> waitUntilResumed() async {
    while (isPaused) {
      _resume ??= Completer<void>();
      await _resume!.future;
    }
  }

  void togglePause() {
    isPaused = !isPaused;
    if (!isPaused) {
      final pending = _resume;
      _resume = null;
      if (pending != null && !pending.isCompleted) pending.complete();
    } else {
      _resume = Completer<void>();
    }
  }
}

/// Process-wide state for transfers that must survive navigation between pages.
/// It deliberately does not persist running tasks across a terminated process.
class MaterialDownloadRuntime extends ChangeNotifier {
  MaterialDownloadRuntime._();
  static final MaterialDownloadRuntime instance = MaterialDownloadRuntime._();

  final Map<String, MaterialDownloadTask> _tasks = {};
  List<MaterialDownloadTask> tasksForOwner(String ownerKey) =>
      _tasks.values.where((task) => task.ownerKey == ownerKey).toList(growable: false);
  MaterialDownloadTask? task(String materialId) => _tasks[materialId];
  bool isActive(String materialId) => _tasks.containsKey(materialId);
  bool isPaused(String materialId) => _tasks[materialId]?.isPaused ?? false;

  void start({required String materialId, required String title, required String ownerKey, double? progress, int? totalBytes}) {
    _tasks[materialId] = MaterialDownloadTask(
      materialId: materialId,
      title: title,
      ownerKey: ownerKey,
      progress: progress,
      totalBytes: totalBytes,
    );
    notifyListeners();
  }

  void update(String materialId, {double? progress, int? totalBytes}) {
    final task = _tasks[materialId];
    if (task == null) return;
    if (progress != null) task.progress = progress.clamp(0.0, 1.0).toDouble();
    if (totalBytes != null && totalBytes > 0) task.totalBytes = totalBytes;
    notifyListeners();
  }

  Future<void> togglePause(String materialId) async {
    final task = _tasks[materialId];
    if (task == null) return;
    task.togglePause();
    notifyListeners();
  }

  Future<void> waitUntilResumed(String materialId) async {
    await _tasks[materialId]?.waitUntilResumed();
  }

  void finish(String materialId) {
    final task = _tasks.remove(materialId);
    if (task != null) {
      // Release any stream currently waiting for resume.
      if (task.isPaused) task.togglePause();
      notifyListeners();
    }
  }
}
