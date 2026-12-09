import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trinex_admin/src/design_system/app_feedback.dart';
import 'package:trinex_admin/src/design_system/admin_skeletons.dart';

void main() {
  testWidgets('admin feedback renders the unified success message', (tester) async {
    late BuildContext pageContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            pageContext = context;
            return const Scaffold(body: SizedBox.expand());
          },
        ),
      ),
    );

    AdminFeedback.show(
      pageContext,
      message: 'تم تحديث السجل',
      type: AdminFeedbackType.success,
    );
    await tester.pump();

    expect(find.text('تم تحديث السجل'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin list skeleton is safe in a scrollable page', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: const [AdminListSkeleton(count: 3)]),
        ),
      ),
    );

    expect(find.byType(AdminListSkeleton), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
