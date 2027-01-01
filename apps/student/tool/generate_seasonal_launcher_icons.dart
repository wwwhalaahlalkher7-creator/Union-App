import 'dart:io';

import 'package:image/image.dart' as img;

/// Creates Android resources required by dynamic_app_icon_flutter_plus.
/// Only the five 1024px master icons are kept in source control; density
/// variants are generated immediately before Android builds.
const _densities = <String, int>{
  'mdpi': 48,
  'hdpi': 72,
  'xhdpi': 96,
  'xxhdpi': 144,
  'xxxhdpi': 192,
};
const _occasions = <String>[
  'independence',
  'ramadan',
  'eid_fitr',
  'eid_adha',
];

Future<void> main() async {
  final root = Directory.current;
  final sourceDir = Directory('${root.path}/tool/icon_sources/seasonal');
  final resDir = Directory('${root.path}/android/app/src/main/res');

  for (final occasion in _occasions) {
    final masterFile = File('${sourceDir.path}/$occasion.png');
    if (!await masterFile.exists()) {
      throw StateError('Missing seasonal master icon: ${masterFile.path}');
    }
    final master = img.decodePng(await masterFile.readAsBytes());
    if (master == null || master.width != 1024 || master.height != 1024) {
      throw StateError('$occasion.png must be a valid 1024x1024 PNG.');
    }

    for (final entry in _densities.entries) {
      final density = entry.key;
      final legacySize = entry.value;
      await _writePng(
        master,
        '${resDir.path}/mipmap-$density/ic_launcher_$occasion.png',
        legacySize,
      );
    }
  }
  stdout.writeln('Generated 20 seasonal legacy launcher PNGs (4 occasions × 5 densities).');
}

Future<void> _writePng(img.Image source, String path, int size) async {
  final resized = img.copyResize(
    source,
    width: size,
    height: size,
    interpolation: img.Interpolation.average,
  );
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(img.encodePng(resized, level: 9), flush: true);
}
