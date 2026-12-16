import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/shared/widgets/app_network_image.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('remote images use Flutter network image loading without a file-cache widget', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 120,
            height: 80,
            child: AppNetworkImage('https://example.invalid/avatar.webp'),
          ),
        ),
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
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
