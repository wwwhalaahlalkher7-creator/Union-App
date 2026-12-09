import 'package:material_ui/material_ui.dart';

enum AdminFeedbackType { success, info, warning, error, progress }

/// Consistent feedback for administrative mutations and background work.
/// Inline form validation remains next to the field that needs correction.
class AdminFeedback {
  AdminFeedback._();

  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? show(
    BuildContext context, {
    required String message,
    AdminFeedbackType type = AdminFeedbackType.info,
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
    bool replaceCurrent = true,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final text = message.trim();
    if (messenger == null || text.isEmpty) return null;

    final colors = Theme.of(context).colorScheme;
    final (background, foreground, icon) = switch (type) {
      AdminFeedbackType.success => (
          colors.tertiaryContainer,
          colors.onTertiaryContainer,
          Icons.check_circle_outline_rounded,
        ),
      AdminFeedbackType.info => (
          colors.inverseSurface,
          colors.onInverseSurface,
          Icons.info_outline_rounded,
        ),
      AdminFeedbackType.warning => (
          colors.secondaryContainer,
          colors.onSecondaryContainer,
          Icons.warning_amber_rounded,
        ),
      AdminFeedbackType.error => (
          colors.errorContainer,
          colors.onErrorContainer,
          Icons.error_outline_rounded,
        ),
      AdminFeedbackType.progress => (
          colors.surfaceContainerHighest,
          colors.onSurface,
          null,
        ),
    };

    if (replaceCurrent) messenger.hideCurrentSnackBar();
    return messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: background,
        duration: duration ?? _defaultDuration(type),
        content: Row(
          children: [
            if (type == AdminFeedbackType.progress) ...[
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: foreground,
                ),
              ),
              const SizedBox(width: 10),
            ] else if (icon != null) ...[
              Icon(icon, color: foreground, size: 20),
              const SizedBox(width: 9),
            ],
            Expanded(
              child: Text(text, style: TextStyle(color: foreground)),
            ),
          ],
        ),
        action: actionLabel == null || onAction == null
            ? null
            : SnackBarAction(
                label: actionLabel,
                textColor: foreground,
                onPressed: onAction,
              ),
      ),
    );
  }

  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? progress(
    BuildContext context, {
    required String message,
  }) => show(
        context,
        message: message,
        type: AdminFeedbackType.progress,
        duration: const Duration(hours: 1),
      );

  static void hide(BuildContext context) {
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  }

  static Duration _defaultDuration(AdminFeedbackType type) => switch (type) {
        AdminFeedbackType.success => const Duration(seconds: 3),
        AdminFeedbackType.info => const Duration(seconds: 3),
        AdminFeedbackType.warning => const Duration(seconds: 4),
        AdminFeedbackType.error => const Duration(seconds: 5),
        AdminFeedbackType.progress => const Duration(hours: 1),
      };
}
