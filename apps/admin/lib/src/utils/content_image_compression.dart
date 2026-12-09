import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image/image.dart' as img;

typedef NativeJpegCompressor = Future<Uint8List> Function(
  Uint8List input,
  int quality,
);

/// Pure-Dart JPEG compression used on Windows and as the Android fallback.
/// This top-level function remains isolate-safe for Flutter's compute().
Uint8List? compressContentImageBytes(Uint8List input) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(input);
  } on FormatException {
    return null;
  } on ArgumentError {
    // Some image decoders (including GIF) throw RangeError for truncated
    // input instead of returning null. Treat that as an invalid image.
    return null;
  } on StateError {
    return null;
  }
  if (decoded == null) return null;

  var image = decoded;
  const maxDimension = 2400;
  if (image.width > maxDimension || image.height > maxDimension) {
    image = img.copyResize(
      image,
      width: image.width >= image.height ? maxDimension : null,
      height: image.height > image.width ? maxDimension : null,
      interpolation: img.Interpolation.average,
    );
  }

  for (final quality in <int>[92, 89, 86, 82, 78]) {
    final output = Uint8List.fromList(img.encodeJpg(image, quality: quality));
    if (output.length <= 2 * 1024 * 1024) return output;
  }

  final output = Uint8List.fromList(img.encodeJpg(image, quality: 75));
  if (output.length > 3 * 1024 * 1024) {
    throw const FormatException('تعذر ضغط الصورة إلى الحجم المسموح.');
  }
  return output;
}

/// Selects native compression on Android and retains the cross-platform Dart
/// path elsewhere. Native work is intentionally awaited on the UI isolate:
/// platform channels must not be invoked from compute() worker isolates.
abstract final class AdminContentImageCompressor {
  static const maxDimension = 2400;
  static const preferredMaxBytes = 2 * 1024 * 1024;
  static const hardMaxBytes = 3 * 1024 * 1024;
  static const qualities = <int>[92, 89, 86, 82, 78, 75];

  static Future<Uint8List> compress(
    Uint8List input, {
    required bool useNative,
    NativeJpegCompressor? nativeCompressor,
  }) async {
    if (input.isEmpty) throw const FormatException('الصورة فارغة.');

    if (useNative && nativeCompressor != null) {
      Uint8List? acceptableNativeResult;
      try {
        for (final quality in qualities) {
          final output = await nativeCompressor(input, quality);
          if (output.isEmpty) continue;
          if (output.length <= preferredMaxBytes) return output;
          if (output.length <= hardMaxBytes) acceptableNativeResult = output;
        }
      } on Object {
        // A plugin/platform failure must not block content upload. Fall back
        // to the existing Dart codec below.
      }
      if (acceptableNativeResult != null) return acceptableNativeResult;
    }

    final fallback = await compute<Uint8List, Uint8List?>(
      compressContentImageBytes,
      input,
    );
    if (fallback == null) {
      throw const FormatException('تعذر قراءة الصورة المختارة.');
    }
    if (fallback.length > hardMaxBytes) {
      throw const FormatException('تعذر ضغط الصورة إلى الحجم المسموح.');
    }
    return fallback;
  }

  static Future<Uint8List> compressForCurrentPlatform(
    Uint8List input,
  ) {
    final useNative = defaultTargetPlatform == TargetPlatform.android;
    return compress(
      input,
      useNative: useNative,
      nativeCompressor: useNative
          ? (bytes, quality) => FlutterImageCompress.compressWithList(
                bytes,
                minWidth: maxDimension,
                minHeight: maxDimension,
                quality: quality,
                format: CompressFormat.jpeg,
                keepExif: false,
                autoCorrectionAngle: true,
              )
          : null,
    );
  }
}
