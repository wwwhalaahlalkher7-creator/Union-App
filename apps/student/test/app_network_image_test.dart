import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/shared/widgets/app_network_image.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('student image disk cache stays bounded', () {
    expect(TrinexImageCacheManager.maxCacheObjects, 80);
    expect(TrinexImageCacheManager.cacheStalePeriod, const Duration(days: 7));
  });

  testWidgets('shows the supplied loading placeholder before the image resolves', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 220,
            height: 100,
            child: AppNetworkImage(
              'https://example.invalid/public-image.jpg',
              placeholderBuilder: (_) => const ColoredBox(
                color: Colors.amber,
                child: Center(child: Icon(Icons.image_outlined)),
              ),
              errorBuilder: (_) => const Icon(Icons.broken_image_outlined),
            ),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
  });

  testWidgets('empty image URL uses the error fallback without network access', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppNetworkImage(
            '',
            errorBuilder: _emptyImageFallback,
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
  });
}

Widget _emptyImageFallback(BuildContext context) =>
    const Icon(Icons.broken_image_outlined);
