import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:trinex_admin/src/utils/content_image_compression.dart';

void main() {
  Uint8List samplePng() {
    final source = img.Image(width: 64, height: 48);
    img.fill(source, color: img.ColorRgb8(40, 120, 180));
    return Uint8List.fromList(img.encodePng(source));
  }

  test('Dart fallback returns a decodable JPEG for a valid image', () {
    final output = compressContentImageBytes(samplePng());
    expect(output, isNotNull);
    expect(output!.length, lessThanOrEqualTo(AdminContentImageCompressor.hardMaxBytes));
    final decoded = img.decodeImage(output);
    expect(decoded, isNotNull);
    expect(decoded!.width, 64);
    expect(decoded.height, 48);
    expect(output.take(3).toList(), [0xff, 0xd8, 0xff]);
  });

  test('Dart fallback returns null for invalid bytes', () {
    expect(compressContentImageBytes(Uint8List.fromList([1, 2, 3, 4])), isNull);
  });

  test('Dart fallback safely rejects truncated image signatures', () {
    // The image package previously threw RangeError while probing this
    // truncated GIF instead of returning null.
    expect(
      compressContentImageBytes(
        Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]),
      ),
      isNull,
    );
  });

  test('Dart fallback keeps the longest image edge at or below 2400px', () {
    final source = img.Image(width: 2401, height: 4);
    final output = compressContentImageBytes(Uint8List.fromList(img.encodePng(source)));
    expect(output, isNotNull);
    final decoded = img.decodeImage(output!);
    expect(decoded, isNotNull);
    expect(decoded!.width, 2400);
    expect(decoded.height, 4);
  });

  test('Android mode accepts the first native JPEG within the preferred limit', () async {
    final qualities = <int>[];
    final jpeg = Uint8List.fromList(img.encodeJpg(img.Image(width: 32, height: 24)));
    final output = await AdminContentImageCompressor.compress(
      samplePng(),
      useNative: true,
      nativeCompressor: (input, quality) async {
        qualities.add(quality);
        return jpeg;
      },
    );
    expect(qualities, [92]);
    expect(img.decodeImage(output), isNotNull);
  });

  test('Android mode retries lower quality when native output exceeds 2MB', () async {
    final qualities = <int>[];
    final jpeg = Uint8List.fromList(img.encodeJpg(img.Image(width: 32, height: 24)));
    final output = await AdminContentImageCompressor.compress(
      samplePng(),
      useNative: true,
      nativeCompressor: (input, quality) async {
        qualities.add(quality);
        return quality == 92 ? Uint8List(AdminContentImageCompressor.preferredMaxBytes + 1) : jpeg;
      },
    );
    expect(qualities, [92, 89]);
    expect(img.decodeImage(output), isNotNull);
  });

  test('Windows mode bypasses native compression and uses the Dart fallback', () async {
    var nativeCalled = false;
    final output = await AdminContentImageCompressor.compress(
      samplePng(),
      useNative: false,
      nativeCompressor: (input, quality) async {
        nativeCalled = true;
        return Uint8List(0);
      },
    );
    expect(nativeCalled, isFalse);
    expect(img.decodeImage(output), isNotNull);
  });

  test('native plugin failure falls back to the Dart codec', () async {
    final output = await AdminContentImageCompressor.compress(
      samplePng(),
      useNative: true,
      nativeCompressor: (input, quality) async => throw UnsupportedError('native codec unavailable'),
    );
    expect(img.decodeImage(output), isNotNull);
  });

  test('invalid bytes fail clearly when both paths cannot decode the image', () async {
    await expectLater(
      AdminContentImageCompressor.compress(
        Uint8List.fromList([1, 2, 3]),
        useNative: false,
      ),
      throwsA(isA<FormatException>()),
    );
  });
}
