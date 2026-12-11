import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DownloadedMaterial {
  const DownloadedMaterial({
    required this.materialId,
    required this.title,
    required this.filePath,
    required this.publicFileName,
    required this.downloadedAt,
    this.sourceModifiedAt,
    this.sourceSizeBytes,
    this.fileSizeBytes,
  });

  final String materialId;
  final String title;
  final String filePath;
  final String publicFileName;
  final String downloadedAt;
  final String? sourceModifiedAt;
  final int? sourceSizeBytes;
  final int? fileSizeBytes;

  File get file => File(filePath);

  Map<String, dynamic> toJson() => {
        'materialId': materialId,
        'title': title,
        'filePath': filePath,
        'publicFileName': publicFileName,
        'downloadedAt': downloadedAt,
        'sourceModifiedAt': sourceModifiedAt,
        'sourceSizeBytes': sourceSizeBytes,
        'fileSizeBytes': fileSizeBytes,
      };

  factory DownloadedMaterial.fromJson(Map<String, dynamic> json) => DownloadedMaterial(
        materialId: '${json['materialId'] ?? ''}',
        title: '${json['title'] ?? 'ملف دراسي'}',
        filePath: '${json['filePath'] ?? ''}',
        publicFileName: '${json['publicFileName'] ?? ''}',
        downloadedAt: '${json['downloadedAt'] ?? ''}',
        sourceModifiedAt: json['sourceModifiedAt']?.toString(),
        sourceSizeBytes: _nullableInt(json['sourceSizeBytes']),
        fileSizeBytes: _nullableInt(json['fileSizeBytes']),
      );
}

int? _nullableInt(dynamic value) {
  if (value == null) return null;
  return int.tryParse(value.toString());
}

class SaveMaterialResult {
  const SaveMaterialResult({required this.item, required this.savedToPublicDownloads});
  final DownloadedMaterial item;
  final bool savedToPublicDownloads;
}

/// Preferences and platform checks that control how material downloads behave.
class DownloadPreferences {
  static const _wifiOnlyKey = 'trinex_download_wifi_only_v1';
  static const _exportPublicKey = 'trinex_download_export_public_v1';
  static const MethodChannel _channel = MethodChannel('app.trinex/downloads');

  static Future<bool> get wifiOnly async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_wifiOnlyKey) ?? false;
  }

  static Future<void> setWifiOnly(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_wifiOnlyKey, value);
  }

  static Future<bool> get exportToPublicDownloads async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_exportPublicKey) ?? false;
  }

  static Future<void> setExportToPublicDownloads(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_exportPublicKey, value);
  }

  /// Only Android currently exposes a reliable unmetered Wi-Fi check in this app.
  static Future<bool> isWifiConnected() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isWifiConnected') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

/// Stores one app-private PDF per account. Partial downloads remain in a
/// separate `.part` file and are never exposed as completed/offline documents.
class DownloadedMaterialsStore {
  static const _metadataKey = 'trinex_downloaded_materials_v1';
  static const MethodChannel _channel = MethodChannel('app.trinex/downloads');

  String _safeOwner(String ownerKey) {
    final safe = ownerKey.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return safe.isEmpty ? 'guest' : safe;
  }

  String _safeMaterialId(String materialId) {
    final safe = materialId.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    if (safe.isEmpty) throw const FileSystemException('معرّف الملف غير صالح.');
    return safe;
  }

  String _keyForOwner(String ownerKey) => '${_metadataKey}_${_safeOwner(ownerKey)}';

  Future<Directory> _directory(String ownerKey) async {
    final root = await getApplicationDocumentsDirectory();
    final directory = Directory('${root.path}/TRINEX/${_safeOwner(ownerKey)}');
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  Future<File> partialFile({required String ownerKey, required String materialId}) async {
    final directory = await _directory(ownerKey);
    return File('${directory.path}/${_safeMaterialId(materialId)}.pdf.part');
  }

  Future<File> partialMetadataFile({required String ownerKey, required String materialId}) async {
    final partial = await partialFile(ownerKey: ownerKey, materialId: materialId);
    return File('${partial.path}.json');
  }

  Future<Map<String, dynamic>?> readPartialMetadata({
    required String ownerKey,
    required String materialId,
  }) async {
    try {
      final file = await partialMetadataFile(ownerKey: ownerKey, materialId: materialId);
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> writePartialMetadata({
    required String ownerKey,
    required String materialId,
    required Map<String, dynamic> metadata,
  }) async {
    final file = await partialMetadataFile(ownerKey: ownerKey, materialId: materialId);
    await file.writeAsString(jsonEncode(metadata), flush: true);
  }

  Future<void> clearPartialMetadata({required String ownerKey, required String materialId}) async {
    final file = await partialMetadataFile(ownerKey: ownerKey, materialId: materialId);
    if (await file.exists()) await file.delete();
  }

  Future<List<DownloadedMaterial>> list({required String ownerKey}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyForOwner(ownerKey));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final candidates = decoded
          .whereType<Map>()
          .map((item) => DownloadedMaterial.fromJson(Map<String, dynamic>.from(item)))
          .where((item) => item.materialId.isNotEmpty && item.filePath.isNotEmpty);
      final validItems = <DownloadedMaterial>[];
      for (final item in candidates) {
        if (!await isValidPdfFile(item.file)) continue;
        final knownFileSize = item.fileSizeBytes ?? await item.file.length();
        validItems.add(item.fileSizeBytes == knownFileSize
            ? item
            : DownloadedMaterial(
                materialId: item.materialId,
                title: item.title,
                filePath: item.filePath,
                publicFileName: item.publicFileName,
                downloadedAt: item.downloadedAt,
                sourceModifiedAt: item.sourceModifiedAt,
                sourceSizeBytes: item.sourceSizeBytes,
                fileSizeBytes: knownFileSize,
              ));
      }
      return validItems;
    } catch (_) {
      return const [];
    }
  }

  /// Checks both the PDF header and its end marker, not only its extension.
  Future<bool> isValidPdfFile(File file) async {
    try {
      if (!await file.exists()) return false;
      final length = await file.length();
      if (length < 12) return false;
      final header = await _readPrefix(file, 1024);
      if (!_hasPdfHeader(header)) return false;
      final tailStart = length > 4096 ? length - 4096 : 0;
      final tail = await file.openRead(tailStart, length).fold<List<int>>(
        <int>[],
        (collected, chunk) => collected..addAll(chunk),
      );
      return _containsEofMarker(tail);
    } on FileSystemException {
      return false;
    }
  }

  /// A partial file only needs a valid header; it does not yet have an EOF marker.
  Future<bool> isResumablePartial(File file) async {
    try {
      if (!await file.exists() || await file.length() < 5) return false;
      return _hasPdfHeader(await _readPrefix(file, 1024));
    } on FileSystemException {
      return false;
    }
  }

  Future<Uint8List> _readPrefix(File file, int maxBytes) async {
    final prefix = await file.openRead(0, maxBytes).fold<List<int>>(
      <int>[],
      (collected, chunk) => collected..addAll(chunk),
    );
    return Uint8List.fromList(prefix);
  }

  Future<DownloadedMaterial?> findByMaterialId({
    required String ownerKey,
    required String materialId,
  }) async {
    for (final item in await list(ownerKey: ownerKey)) {
      if (item.materialId != materialId) continue;
      if (await isValidPdfFile(item.file)) return item;
    }
    return null;
  }

  Future<SaveMaterialResult> saveCompletedFile({
    required String ownerKey,
    required String materialId,
    required String title,
    required File temporaryFile,
    String? sourceModifiedAt,
    int? sourceSizeBytes,
    bool exportToPublicDownloads = false,
  }) async {
    if (!await isValidPdfFile(temporaryFile)) {
      throw const FileSystemException('الملف المستلم غير مكتمل أو ليس ملف PDF صالحًا.');
    }

    final fileSizeBytes = await temporaryFile.length();
    final directory = await _directory(ownerKey);
    final safeId = _safeMaterialId(materialId);
    final file = File('${directory.path}/$safeId.pdf');
    final backup = File('${directory.path}/$safeId.pdf.old');

    // Keep the previous good copy recoverable until the new file is in place.
    if (await backup.exists()) await backup.delete();
    final hadPrevious = await file.exists();
    if (hadPrevious) await file.rename(backup.path);
    try {
      await temporaryFile.rename(file.path);
    } catch (_) {
      if (hadPrevious && await backup.exists() && !await file.exists()) {
        await backup.rename(file.path);
      }
      rethrow;
    }
    // Cleanup failure must not make a successfully installed PDF look failed.
    if (await backup.exists()) {
      try {
        await backup.delete();
      } on FileSystemException {
        // The new verified copy is already in place; a stale backup can be
        // cleaned up on a later maintenance pass.
      }
    }

    final safeTitle = title
        .replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001f]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final publicName = '${safeTitle.isEmpty ? 'material' : safeTitle}_$safeId.pdf';

    var savedToPublicDownloads = false;
    if (exportToPublicDownloads && !kIsWeb && Platform.isAndroid) {
      try {
        savedToPublicDownloads = await _channel.invokeMethod<bool>('savePdfFromFile', {
              'filename': publicName,
              'sourcePath': file.path,
            }) ??
            false;
      } on PlatformException {
        savedToPublicDownloads = false;
      } on MissingPluginException {
        savedToPublicDownloads = false;
      }
    }

    await clearPartialMetadata(ownerKey: ownerKey, materialId: materialId);

    final item = DownloadedMaterial(
      materialId: materialId,
      title: title,
      filePath: file.path,
      publicFileName: publicName,
      downloadedAt: DateTime.now().toIso8601String(),
      sourceModifiedAt: sourceModifiedAt,
      sourceSizeBytes: sourceSizeBytes,
      fileSizeBytes: fileSizeBytes,
    );
    final prefs = await SharedPreferences.getInstance();
    final existing = await list(ownerKey: ownerKey);
    final next = [item, ...existing.where((saved) => saved.materialId != materialId)];
    await prefs.setString(_keyForOwner(ownerKey), jsonEncode(next.map((saved) => saved.toJson()).toList()));
    return SaveMaterialResult(item: item, savedToPublicDownloads: savedToPublicDownloads);
  }

  bool _hasPdfHeader(Uint8List bytes) {
    if (bytes.length < 5) return false;
    final limit = bytes.length < 1024 ? bytes.length : 1024;
    for (var i = 0; i <= limit - 5; i++) {
      if (bytes[i] == 0x25 &&
          bytes[i + 1] == 0x50 &&
          bytes[i + 2] == 0x44 &&
          bytes[i + 3] == 0x46 &&
          bytes[i + 4] == 0x2D) {
        return true;
      }
    }
    return false;
  }

  Future<bool> exportToPublicDownloads(DownloadedMaterial item) async {
    if (kIsWeb || !Platform.isAndroid || !await isValidPdfFile(item.file)) return false;
    try {
      return await _channel.invokeMethod<bool>('savePdfFromFile', {
            'filename': item.publicFileName,
            'sourcePath': item.filePath,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> deleteDownloadedFile({required String ownerKey, required String materialId}) async {
    final items = await list(ownerKey: ownerKey);
    DownloadedMaterial? target;
    for (final item in items) {
      if (item.materialId == materialId) { target = item; break; }
    }
    if (target != null) {
      try {
        if (await target.file.exists()) await target.file.delete();
      } on FileSystemException {
        // Continue removing the stale metadata entry.
      }
    }
    final prefs = await SharedPreferences.getInstance();
    final remaining = items.where((item) => item.materialId != materialId).toList(growable: false);
    await prefs.setString(_keyForOwner(ownerKey), jsonEncode(remaining.map((item) => item.toJson()).toList()));
  }

  bool _containsEofMarker(List<int> bytes) {
    const marker = <int>[0x25, 0x25, 0x45, 0x4F, 0x46]; // %%EOF
    if (bytes.length < marker.length) return false;
    for (var i = bytes.length - marker.length; i >= 0; i--) {
      var match = true;
      for (var j = 0; j < marker.length; j++) {
        if (bytes[i + j] != marker[j]) {
          match = false;
          break;
        }
      }
      if (match) return true;
    }
    return false;
  }
}
