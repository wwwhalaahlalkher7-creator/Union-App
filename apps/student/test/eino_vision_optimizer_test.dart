import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/features/eino/eino_vision_optimizer.dart';

void main() {
  group('EinoVisionOptimizer', () {
    test('high-detail mode always keeps the exact original bytes', () async {
      final original = Uint8List.fromList(List<int>.generate(32, (index) => index));
      final result = await EinoVisionOptimizer.optimize(
        original: original,
        contentType: 'image/jpeg',
        highDetail: true,
      );

      expect(result.optimized, isFalse);
      expect(result.bytes, orderedEquals(original));
      expect(result.contentType, 'image/jpeg');
      expect(result.savedBytes, 0);
    });

    test('non-Android platforms preserve the original image', () async {
      final original = Uint8List.fromList(List<int>.generate(64, (index) => index));
      final result = await EinoVisionOptimizer.optimize(
        original: original,
        contentType: 'image/png',
        highDetail: false,
      );

      expect(result.optimized, isFalse);
      expect(result.bytes, orderedEquals(original));
    });

    test('encodes large image payloads without changing the data URL contents', () async {
      final data = Uint8List.fromList(List<int>.generate(600 * 1024, (index) => index % 251));
      final result = await EinoVisionOptimizer.toDataUrl(
        bytes: data,
        contentType: 'image/jpeg',
      );

      expect(result, startsWith('data:image/jpeg;base64,'));
      expect(base64Decode(result.substring('data:image/jpeg;base64,'.length)), orderedEquals(data));
    });

    test('creates a valid data URL from the supplied bytes and content type', () async {
      final data = Uint8List.fromList([1, 2, 3, 4]);
      final result = await EinoVisionOptimizer.toDataUrl(
        bytes: data,
        contentType: 'image/png',
      );

      expect(result, 'data:image/png;base64,AQIDBA==');
    });
  });
}
