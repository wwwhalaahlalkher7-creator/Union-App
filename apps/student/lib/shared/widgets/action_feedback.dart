import 'package:material_ui/material_ui.dart';

import 'app_haptics.dart';

enum ActionFeedbackType { like, unlike, comment, reply, success }

/// Haptic-only feedback. Visual feedback belongs to the control that changed.
class ActionFeedback {
  ActionFeedback._();

  static void show(BuildContext context, {required ActionFeedbackType type, Duration duration = const Duration(milliseconds: 850)}) {
    switch (type) {
      case ActionFeedbackType.like:
      case ActionFeedbackType.success:
        AppHaptics.light();
        break;
      case ActionFeedbackType.unlike:
        AppHaptics.selection();
        break;
      case ActionFeedbackType.comment:
      case ActionFeedbackType.reply:
        // Comments and replies intentionally have no extra animation/haptic.
        break;
    }
  }
}
