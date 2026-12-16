import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/shared/widgets/screen_privacy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('keeps Android capture blocked until the last sensitive route exits', (tester) async {
    const channel = MethodChannel('app.trinex/privacy');
    final calls = <bool>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setCaptureBlocked') {
        calls.add(call.arguments['blocked'] as bool);
        return true;
      }
      return null;
    });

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

    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('only blocks screenshots while explicitly enabled', (tester) async {
    const channel = MethodChannel('app.trinex/privacy');
    final calls = <bool>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setCaptureBlocked') {
        calls.add(call.arguments['blocked'] as bool);
        return true;
      }
      return null;
    });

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

    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
}
