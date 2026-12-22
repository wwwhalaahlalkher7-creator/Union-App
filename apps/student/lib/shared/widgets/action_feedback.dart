import 'package:material_ui/material_ui.dart';

import 'app_haptics.dart';
import 'app_sounds.dart';

enum ActionFeedbackType { like, unlike, comment, reply, success }

/// Haptic and sound feedback. Visual feedback belongs to the control that changed.
class ActionFeedback {
  ActionFeedback._();

  static void show(BuildContext context, {required ActionFeedbackType type, Duration duration = const Duration(milliseconds: 850)}) {
    switch (type) {
      case ActionFeedbackType.like:
        AppHaptics.light();
        break;
      case ActionFeedbackType.success:
        AppHaptics.light();
        AppSounds.success();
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
