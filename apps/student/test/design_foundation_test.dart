import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/core/localization/app_localizations.dart';
import 'package:leo_association/shared/widgets/app_section.dart';
import 'package:leo_association/shared/widgets/app_state_view.dart';
import 'package:leo_association/shared/widgets/responsive_content.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('responsive content leaves compact side padding', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final contentKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ResponsiveContent(
            child: SizedBox.expand(key: contentKey),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(contentKey)).width, 296);
  });

  testWidgets('responsive content caps wide reading width', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final contentKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ResponsiveContent(
            child: SizedBox.expand(key: contentKey),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(contentKey)).width, 872);
  });

  testWidgets('section header and action adapt on compact widths', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: AppSection(
              title: 'عنوان طويل للقسم',
              subtitle: 'وصف توضيحي للقسم',
              action: OutlinedButton(
                onPressed: () {},
                child: const Text('إجراء'),
              ),
              child: const Text('المحتوى'),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('المحتوى'), findsOneWidget);
  });

  testWidgets('shared state remains safe inside a scrollable list', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: const [
              AppStateView.empty(
                icon: Icons.inbox_outlined,
                message: 'لا توجد عناصر',
                compact: true,
              ),
            ],
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('لا توجد عناصر'), findsOneWidget);
  });

  testWidgets('shared error state exposes a retry action', (tester) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: AppStateView.error(
            icon: Icons.wifi_off_outlined,
            message: 'تعذر الاتصال',
            retry: () => retried = true,
          ),
        ),
      ),
    );
    // Localization delegates load asynchronously; wait for the Arabic retry
    // label to be available before asserting on the error state.
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('تعذر الاتصال'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    expect(retried, isTrue);
  });
}
