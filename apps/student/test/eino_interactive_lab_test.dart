import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/features/eino/eino_interactive_lab.dart';

void main() {
  testWidgets('interactive lab exposes graph, circuit and truss simulations', (tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: EinoInteractiveLab())));
    expect(find.text('الدالة التربيعية:  y = ax² + bx + c'), findsOneWidget);

    await tester.tap(find.text('الدوائر'));
    await tester.pumpAndSettle();
    expect(find.text('محاكاة مقاومتين مع مصدر جهد مثالي 12V'), findsOneWidget);
    expect(find.textContaining('المقاومة المكافئة:'), findsOneWidget);

    await tester.tap(find.text('الجمالون'));
    await tester.pumpAndSettle();
    expect(find.textContaining('جمالون مثلثي تعليمي'), findsOneWidget);
    expect(find.textContaining('رد الفعل عند A:'), findsOneWidget);
    
  });
}
