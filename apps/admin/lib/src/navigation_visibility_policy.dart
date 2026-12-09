import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

/// Hides the compact administration navigation only when the user is moving
/// deeper into a long page, away from the top and without the keyboard open.
bool shouldHideCompactNavigation({
  required ScrollDirection direction,
  required double pixels,
  required bool keyboardVisible,
  required bool compactLayout,
}) {
  return compactLayout &&
      !keyboardVisible &&
      direction == ScrollDirection.reverse &&
      pixels > 48;
}
