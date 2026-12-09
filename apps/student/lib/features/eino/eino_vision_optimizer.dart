import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';

class EinoVisionImageOptimizationResult {
  const EinoVisionImageOptimizationResult({
    required this.bytes,
    required this.contentType,
    required this.originalBytes,
    required this.optimized,
    this.width,
    this.height,
  });

  final Uint8List bytes;
  final String contentType;
  final int originalBytes;
  final bool optimized;
  final int? width;
  final int? height;

  int get savedBytes => originalBytes - bytes.length;
  double get savedRatio => originalBytes == 0 ? 0 : savedBytes / originalBytes;
}

/// Best-effort, adaptive image optimization for Eino Vision.
///
/// Android performs JPEG/large-PNG work in a background native thread. Other
/// platforms, unsupported formats, high-detail mode and all failures preserve
/// the original bytes. No third-party package or server contract is required.
class EinoVisionOptimizer {
  EinoVisionOptimizer._();

  static const MethodChannel _channel = MethodChannel('app.trinex/eino_image');
  static const int _nativeThreshold = 1024 * 1024;
  static const int _isolateBase64Threshold = 512 * 1024;

  static Future<EinoVisionImageOptimizationResult> optimize({
    required Uint8List original,
    required String contentType,
    required bool highDetail,
  }) async {
    final unchanged = EinoVisionImageOptimizationResult(
      bytes: original,
      contentType: contentType,
      originalBytes: original.length,
      optimized: false,
    );
    if (highDetail || !Platform.isAndroid || original.length < _nativeThreshold) {
      return unchanged;
    }

    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'optimize',
        <String, Object>{'bytes': original, 'contentType': contentType},
      );
      final value = result?['bytes'];
      final output = value is Uint8List
          ? value
          : value is List<int>
              ? Uint8List.fromList(value)
              : null;
      final outputType = result?['contentType']?.toString();
      if (output == null || output.isEmpty || output.length >= original.length || outputType == null) {
        return unchanged;
      }
      return EinoVisionImageOptimizationResult(
        bytes: output,
        contentType: outputType,
        originalBytes: original.length,
        optimized: true,
        width: int.tryParse('${result?['width']}'),
        height: int.tryParse('${result?['height']}'),
      );
    } catch (_) {
      // Native compression is an optimization only. A missing channel, decode
      // error or device limitation must never prevent sending the original.
      return unchanged;
    }
  }

  static Future<String> toDataUrl({
    required Uint8List bytes,
    required String contentType,
  }) async {
    final String encoded;
    if (bytes.length < _isolateBase64Threshold) {
      encoded = base64Encode(bytes);
    } else {
      final transferable = TransferableTypedData.fromList([bytes]);
      encoded = await Isolate.run<String>(
        () => _base64FromTransferable(transferable),
      );
    }
    return 'data:$contentType;base64,$encoded';
  }
}

String _base64FromTransferable(TransferableTypedData value) =>
    base64Encode(value.materialize().asUint8List());
