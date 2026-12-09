import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:trinex_admin/src/navigation_visibility_policy.dart';

void main() {
  test('hides compact navigation when scrolling down beyond the threshold', () {
    expect(
      shouldHideCompactNavigation(
        direction: ScrollDirection.reverse,
        pixels: 80,
        keyboardVisible: false,
        compactLayout: true,
      ),
      isTrue,
    );
  });

  test('keeps navigation visible near the top, on upward scroll, or with keyboard', () {
    for (final input in <({ScrollDirection direction, double pixels, bool keyboardVisible, bool compactLayout})>[
      (direction: ScrollDirection.reverse, pixels: 20, keyboardVisible: false, compactLayout: true),
      (direction: ScrollDirection.forward, pixels: 80, keyboardVisible: false, compactLayout: true),
      (direction: ScrollDirection.reverse, pixels: 80, keyboardVisible: true, compactLayout: true),
      (direction: ScrollDirection.reverse, pixels: 80, keyboardVisible: false, compactLayout: false),
    ]) {
      expect(
        shouldHideCompactNavigation(
          direction: input.direction,
          pixels: input.pixels,
          keyboardVisible: input.keyboardVisible,
          compactLayout: input.compactLayout,
        ),
        isFalse,
      );
    }
  });
}
