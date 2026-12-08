import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/data/models/material_item.dart';
import 'package:leo_association/data/repositories/downloaded_materials_store.dart';

void main() {
  group('material download metadata', () {
    test('material model reads source size and modification timestamp', () {
      final material = MaterialItem.fromJson({
        'id': 'material-1',
        'title': 'Chapter 1',
        'mime_type': 'application/pdf',
        'size_bytes': 2048,
        'modified_at': '2026-12-07T10:30:00Z',
      });

      expect(material.size, 2048);
      expect(material.modifiedAt, '2026-12-07T10:30:00Z');
    });

    test('download record preserves source and local file metadata', () {
      const original = DownloadedMaterial(
        materialId: 'material-1',
        title: 'Chapter 1',
        filePath: '/documents/TRINEX/student/material-1.pdf',
        publicFileName: 'Chapter_1_material-1.pdf',
        downloadedAt: '2026-12-07T10:31:00Z',
        sourceModifiedAt: '2026-12-07T10:30:00Z',
        sourceSizeBytes: 2048,
        fileSizeBytes: 2048,
      );

      final restored = DownloadedMaterial.fromJson(original.toJson());
      expect(restored.materialId, original.materialId);
      expect(restored.sourceModifiedAt, original.sourceModifiedAt);
      expect(restored.sourceSizeBytes, 2048);
      expect(restored.fileSizeBytes, 2048);
    });

    test('PDF integrity check requires header and EOF marker', () async {
      final store = DownloadedMaterialsStore();
      final directory = await Directory.systemTemp.createTemp('trinex-pdf-integrity-');
      try {
        final valid = File('${directory.path}/valid.pdf');
        await valid.writeAsBytes([
          ...utf8.encode('%PDF-1.7\n'),
          ...utf8.encode('minimal test document\n'),
          ...utf8.encode('%%EOF'),
        ]);
        expect(await store.isValidPdfFile(valid), isTrue);

        final incomplete = File('${directory.path}/incomplete.pdf');
        await incomplete.writeAsBytes(utf8.encode('%PDF-1.7\npartial body'));
        expect(await store.isValidPdfFile(incomplete), isFalse);
        expect(await store.isResumablePartial(incomplete), isTrue);
      } finally {
        await directory.delete(recursive: true);
      }
    });

    test('legacy download metadata remains readable', () {
      final restored = DownloadedMaterial.fromJson({
        'materialId': 'old-material',
        'title': 'Legacy PDF',
        'filePath': '/documents/legacy.pdf',
        'publicFileName': 'legacy.pdf',
        'downloadedAt': '2026-10-01T12:00:00Z',
      });

      expect(restored.materialId, 'old-material');
      expect(restored.sourceModifiedAt, isNull);
      expect(restored.sourceSizeBytes, isNull);
      expect(restored.fileSizeBytes, isNull);
    });
  });
}
