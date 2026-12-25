import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/features/eino/eino_advanced_engineering_lab.dart';

void main() {
  testWidgets('advanced engineering lab exposes all five learning tools', (tester) async {
    await tester.view.setSize(const Size(900, 1000));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: EinoAdvancedEngineeringLab())));
    expect(find.text('جمالون مثلثي متماثل، حمل رأسي عند القمة، مسند مفصلي وآخر متحرك.'), findsOneWidget);
    for (final label in ['الدوائر', 'التفاضل', 'الحركة', 'الكمرات']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.textContaining('مختبر إينو الهندسي المتقدم'), findsOneWidget);
    }
    await tester.tap(find.text('الكمرات'));
    await tester.pumpAndSettle();
    expect(find.textContaining('أقصى عزم عند المنتصف:'), findsOneWidget);
    await tester.view.resetSize();
  });
}
