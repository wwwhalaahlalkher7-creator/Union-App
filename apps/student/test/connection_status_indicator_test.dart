import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/core/localization/app_localizations.dart';
import 'package:leo_association/core/network/offline_state.dart';
import 'package:leo_association/shared/widgets/offline_banner.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => OfflineState.instance.markOnline());

  Future<void> pumpIndicator(WidgetTester tester, ThemeData theme) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const Scaffold(
          body: Row(
            mainAxisSize: MainAxisSize.min,
            children: [ConnectionStatusIndicator(maxWidth: 130)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('uses the same dark palette under light and dark app themes', (tester) async {
    for (final theme in [ThemeData.light(), ThemeData.dark()]) {
      await pumpIndicator(tester, theme);
      final indicator = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer).first);
      final decoration = indicator.decoration! as BoxDecoration;
      expect(decoration.color, const Color(0xFF202124));
      expect(find.byKey(const ValueKey('connection-collapsed')), findsOneWidget);
    }
  });

  testWidgets('a second tap collapses the expanded connection status', (tester) async {
    await pumpIndicator(tester, ThemeData.light());

    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('connection-expanded')), findsOneWidget);

    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('connection-collapsed')), findsOneWidget);
  });
}
