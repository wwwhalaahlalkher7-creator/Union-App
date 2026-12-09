import 'dart:async';

import 'package:flutter/services.dart';

/// Small, intentional haptic vocabulary used only for meaningful actions.
/// The operating system/device can suppress these signals according to its
/// accessibility and haptic-feedback settings.
class AppHaptics {
  AppHaptics._();

  static void selection() => unawaited(HapticFeedback.selectionClick());

  static void light() => unawaited(HapticFeedback.lightImpact());

  static void success() => unawaited(HapticFeedback.mediumImpact());
}
