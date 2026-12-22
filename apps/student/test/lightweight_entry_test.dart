import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:leo_association/shared/widgets/lightweight_entry.dart';

void main() {
  testWidgets('reduced-motion preference skips dashboard entrance animation', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const Scaffold(
            body: LightweightEntry(
              order: 4,
              child: Text('Dashboard content'),
            ),
          ),
        ),
      ),
    );

    final opacity = tester.widget<Opacity>(find.byType(Opacity).first);
    expect(opacity.opacity, 1);
    expect(find.text('Dashboard content'), findsOneWidget);
  });

  testWidgets('entrance animation settles without a repeating ticker', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LightweightEntry(child: Text('Dashboard content')),
        ),
      ),
    );

    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    final opacity = tester.widget<Opacity>(find.byType(Opacity).first);
    expect(opacity.opacity, 1);
  });
}
