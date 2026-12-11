import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:leo_association/shared/widgets/app_feedback.dart';
import 'package:leo_association/shared/widgets/list_skeleton.dart';
import 'package:leo_association/shared/widgets/responsive_content.dart';
import 'package:leo_association/features/onboarding/guided_tour_overlay.dart';

void main() {
  test('guided tour covers the navigation, key services and Eino', () {
    expect(guidedTourSteps, hasLength(11));
    expect(guidedTourSteps.map((step) => step.targetKey).toSet(), hasLength(11));
  });

  testWidgets('app feedback uses the custom overlay toast with the requested message', (tester) async {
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

    AppFeedback.show(
      pageContext,
      message: 'تم الحفظ',
      type: AppFeedbackType.success,
    );
    await tester.pump();

    expect(find.text('تم الحفظ'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('تم الحفظ'),
        matching: find.byType(Overlay),
      ),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('content skeleton keeps its card structure and remains renderable', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [ContentCardSkeleton(count: 2)],
          ),
        ),
      ),
    );

    expect(find.byType(ContentCardSkeleton), findsOneWidget);
    expect(find.byType(ShimmerBox), findsNWidgets(12));
    expect(tester.takeException(), isNull);
  });
}
