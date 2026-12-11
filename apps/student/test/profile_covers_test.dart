import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:leo_association/features/student/profile_covers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('profile cover identifiers are unique and stable', () {
    final ids = ProfileCovers.options.map((cover) => cover.id).toList();
    expect(ids, hasLength(8));
    expect(ids.toSet(), hasLength(ids.length));
    expect(ids, containsAll([
      'blueprint',
      'emerald',
      'sunset',
      'violet',
      'sand',
      'ocean',
      'graphite',
      'olive',
    ]));
    expect(ProfileCovers.byId('unknown').id, 'blueprint');
  });

  test('every profile cover is bundled with the application', () async {
    for (final cover in ProfileCovers.options) {
      final data = await rootBundle.load(cover.asset);
      expect(data.lengthInBytes, greaterThan(100));
    }
  });
}
