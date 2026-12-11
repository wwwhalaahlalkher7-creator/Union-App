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

  test('feedback palette stays fixed for all semantic message types', () {
    expect(AppFeedback.colorsFor(AppFeedbackType.success).background, const Color(0xFFE6F4EA));
    expect(AppFeedback.colorsFor(AppFeedbackType.success).foreground, const Color(0xFF137333));
    expect(AppFeedback.colorsFor(AppFeedbackType.info).background, const Color(0xFFE8F0FE));
    expect(AppFeedback.colorsFor(AppFeedbackType.info).foreground, const Color(0xFF174EA6));
    expect(AppFeedback.colorsFor(AppFeedbackType.warning).background, const Color(0xFFFFF4E5));
    expect(AppFeedback.colorsFor(AppFeedbackType.warning).foreground, const Color(0xFF8A4B08));
    expect(AppFeedback.colorsFor(AppFeedbackType.error).background, const Color(0xFFFCE8E6));
    expect(AppFeedback.colorsFor(AppFeedbackType.error).foreground, const Color(0xFFB3261E));
    expect(AppFeedback.colorsFor(AppFeedbackType.progress).background, const Color(0xFFE8EAED));
    expect(AppFeedback.colorsFor(AppFeedbackType.progress).foreground, const Color(0xFF3C4043));
    expect(AppFeedback.colorsFor(AppFeedbackType.progress).icon, isNull);
  });

  testWidgets('content skeleton keeps its card structure and remains renderable', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [const ContentCardSkeleton(count: 2)],
          ),
        ),
      ),
    );

    expect(find.byType(ContentCardSkeleton), findsOneWidget);
    expect(find.byType(ShimmerBox), findsNWidgets(12));
    expect(tester.takeException(), isNull);
  });
}
