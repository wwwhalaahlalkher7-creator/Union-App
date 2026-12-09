import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trinex_admin/src/shared/admin_network_image.dart';

void main() {
  test('admin image cache has an explicit short-lived bound', () {
    expect(AdminImageCacheManager.maxCacheObjects, 50);
    expect(AdminImageCacheManager.cacheStalePeriod, const Duration(days: 7));
  });

  testWidgets('empty preview URL shows a safe placeholder without network access', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminNetworkImage(
            url: '',
            errorWidget: const Icon(Icons.broken_image_outlined),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
  });
}
