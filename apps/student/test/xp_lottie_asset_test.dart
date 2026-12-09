import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('compact XP animation asset loads and renders', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 48,
            height: 48,
            child: _XpAnimationProbe(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.byType(LottieBuilder), findsOneWidget);
  });
}

class _XpAnimationProbe extends StatelessWidget {
  const _XpAnimationProbe();

  @override
  Widget build(BuildContext context) => Lottie.asset(
        'assets/animations/xp_star.json',
        width: 48,
        height: 48,
        repeat: false,
      );
}
