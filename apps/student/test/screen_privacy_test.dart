import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/shared/widgets/screen_privacy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.trinex/privacy');

  void installCaptureMock(List<bool> calls) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setCaptureBlocked') {
        calls.add(call.arguments['blocked'] as bool);
        return true;
      }
      return null;
    });
  }

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
    'keeps Android capture blocked until the last sensitive scope exits',
    (tester) async {
    final calls = <bool>[];
    installCaptureMock(calls);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: ScreenPrivacy(
          child: ScreenPrivacy(child: Text('Private content')),
        ),
      ),
    );
    await tester.pump();
    await tester.idle();
    expect(calls, <bool>[true]);

    // Releasing the nested scope must not clear the flag while the outer
    // sensitive scope is still mounted.
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: ScreenPrivacy(child: Text('Still private')),
      ),
    );
    await tester.pump();
    await tester.idle();
    expect(calls, <bool>[true]);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Text('Public content'),
      ),
    );
    await tester.pump();
    await tester.idle();
    expect(calls, <bool>[true, false]);
  });

  testWidgets(
    'only blocks screenshots while explicitly enabled',
    (tester) async {
    final calls = <bool>[];
    installCaptureMock(calls);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: ScreenPrivacy(
          enabled: false,
          child: Text('Password is hidden'),
        ),
      ),
    );
    await tester.pump();
    await tester.idle();
    expect(calls, isEmpty);

    // Keep the same ScreenPrivacy State mounted while toggling the reveal
    // condition, matching how the password visibility control rebuilds it.
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: ScreenPrivacy(
          enabled: true,
          child: Text('Password is visible'),
        ),
      ),
    );
    await tester.pump();
    await tester.idle();
    expect(calls, <bool>[true]);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: ScreenPrivacy(
          enabled: false,
          child: Text('Password is hidden again'),
        ),
      ),
    );
    await tester.pump();
    await tester.idle();
    expect(calls, <bool>[true, false]);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Text('Public content'),
      ),
    );
    await tester.pump();
    await tester.idle();
  });
}
