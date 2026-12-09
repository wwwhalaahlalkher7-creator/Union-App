import 'package:material_ui/material_ui.dart';

enum AppFeedbackType { success, info, warning, error, progress }

/// A single, theme-aware surface for brief app feedback.
///
/// Form validation stays inline; use this for completed actions, recoverable
/// failures and long-running operations whose progress is not already visible.
class AppFeedback {
  AppFeedback._();

  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? show(
    BuildContext context, {
    required String message,
    AppFeedbackType type = AppFeedbackType.info,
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
      AppFeedbackType.success => (
          colors.tertiaryContainer,
          colors.onTertiaryContainer,
          Icons.check_circle_outline_rounded,
        ),
      AppFeedbackType.info => (
          colors.inverseSurface,
          colors.onInverseSurface,
          Icons.info_outline_rounded,
        ),
      AppFeedbackType.warning => (
          colors.secondaryContainer,
          colors.onSecondaryContainer,
          Icons.warning_amber_rounded,
        ),
      AppFeedbackType.error => (
          colors.errorContainer,
          colors.onErrorContainer,
          Icons.error_outline_rounded,
        ),
      AppFeedbackType.progress => (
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
            if (type == AppFeedbackType.progress) ...[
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
              child: Text(
                text,
                style: TextStyle(color: foreground),
              ),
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
        type: AppFeedbackType.progress,
        duration: const Duration(hours: 1),
      );

  static void hide(BuildContext context) {
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  }

  static Duration _defaultDuration(AppFeedbackType type) => switch (type) {
        AppFeedbackType.success => const Duration(seconds: 3),
        AppFeedbackType.info => const Duration(seconds: 3),
        AppFeedbackType.warning => const Duration(seconds: 4),
        AppFeedbackType.error => const Duration(seconds: 5),
        AppFeedbackType.progress => const Duration(hours: 1),
      };
}
