import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:leo_association/core/localization/app_localizations.dart';
import 'package:leo_association/core/storage/app_preferences.dart';
import 'package:leo_association/features/onboarding/guided_tour_overlay.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  test('first authenticated login schedules one device-scoped tour', () async {
    final preferences = AppPreferences();
    await preferences.init();

    expect(preferences.guidedTourPending, isFalse);
    expect(preferences.guidedTourCompleted, isFalse);
    await preferences.scheduleFirstAuthenticatedGuidedTour();
    expect(preferences.guidedTourPending, isTrue);

    // Repeating the schedule call for a different account does not create a
    // second tour because the state belongs to this installation, not a user.
    await preferences.scheduleFirstAuthenticatedGuidedTour();
    expect(preferences.guidedTourPending, isTrue);

    await preferences.completeGuidedTour();
    expect(preferences.guidedTourPending, isFalse);
    expect(preferences.guidedTourCompleted, isTrue);

    await preferences.scheduleFirstAuthenticatedGuidedTour();
    expect(preferences.guidedTourPending, isFalse);
  });

  test('manual tour replay can schedule a tour after the first one completed', () async {
    final preferences = AppPreferences();
    await preferences.init();
    await preferences.completeGuidedTour();
    await preferences.setGuidedTourPending(true);
    expect(preferences.guidedTourPending, isTrue);
  });

  testWidgets('guided tour spotlights the real home navigation anchor', (tester) async {
    var tapped = false;
    var skipped = false;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Stack(
        fit: StackFit.expand,
        children: [
          Align(
            alignment: Alignment.center,
            child: SizedBox(
              key: guidedTourHomeNavKey,
              width: 72,
              height: 48,
              child: const ColoredBox(color: Colors.blue),
            ),
          ),
          GuidedTourOverlay(
            stepIndex: 0,
            onTargetTap: () => tapped = true,
            onSkip: () => skipped = true,
          ),
        ],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(GuidedTourOverlay), findsOneWidget);
    expect(guidedTourHomeNavKey.currentContext, isNotNull);
    await tester.tapAt(tester.getRect(find.byKey(guidedTourHomeNavKey)).center);
    await tester.pump();
    expect(tapped, isTrue);
    expect(skipped, isFalse);
  });
}
