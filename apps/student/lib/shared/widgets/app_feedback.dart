import 'dart:async';

import 'package:material_ui/material_ui.dart';

enum AppFeedbackType { success, info, warning, error, progress }

/// A consistent, directional feedback surface placed near the upper edge of
/// the reading area instead of the bottom navigation/keyboard region.
class AppFeedback {
  AppFeedback._();

  static OverlayEntry? _activeEntry;

  static OverlayEntry? show(
    BuildContext context, {
    required String message,
    AppFeedbackType type = AppFeedbackType.info,
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
    bool replaceCurrent = true,
  }) {
    final text = message.trim();
    if (text.isEmpty) return null;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return null;
    if (replaceCurrent) _removeActive();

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

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) => _AppFeedbackToast(
        message: text,
        background: background,
        foreground: foreground,
        icon: icon,
        duration: duration ?? _defaultDuration(type),
        actionLabel: actionLabel,
        onAction: onAction,
        onDismiss: () {
          if (identical(_activeEntry, entry)) _removeActive();
        },
      ),
    );
    _activeEntry = entry;
    overlay.insert(entry);
    return entry;
  }

  static OverlayEntry? progress(BuildContext context, {required String message}) => show(
        context,
        message: message,
        type: AppFeedbackType.progress,
        duration: const Duration(hours: 1),
      );

  static void hide(BuildContext context) => _removeActive();

  static void _removeActive() {
    final entry = _activeEntry;
    _activeEntry = null;
    if (entry == null) return;
    entry.remove();
    entry.dispose();
  }

  static Duration _defaultDuration(AppFeedbackType type) => switch (type) {
        AppFeedbackType.success => const Duration(seconds: 3),
        AppFeedbackType.info => const Duration(seconds: 3),
        AppFeedbackType.warning => const Duration(seconds: 4),
        AppFeedbackType.error => const Duration(seconds: 5),
        AppFeedbackType.progress => const Duration(hours: 1),
      };
}

class _AppFeedbackToast extends StatefulWidget {
  const _AppFeedbackToast({
    required this.message,
    required this.background,
    required this.foreground,
    required this.icon,
    required this.duration,
    required this.onDismiss,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final Color background;
  final Color foreground;
  final IconData? icon;
  final Duration duration;
  final VoidCallback onDismiss;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  State<_AppFeedbackToast> createState() => _AppFeedbackToastState();
}

class _AppFeedbackToastState extends State<_AppFeedbackToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    reverseDuration: const Duration(milliseconds: 260),
  )..forward();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, () async {
      if (!mounted) return;
      await _controller.reverse();
      if (mounted) widget.onDismiss();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final height = MediaQuery.sizeOf(context).height;
    return PositionedDirectional(
      start: 12,
      top: height * .24,
      child: SafeArea(
        child: Material(
          color: Colors.transparent,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(rtl ? 1.15 : -1.15, 0),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic)),
            child: FadeTransition(
              opacity: CurvedAnimation(parent: _controller, curve: Curves.easeOut),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .84),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.background,
                    borderRadius: BorderRadius.circular(17),
                    border: Border.all(color: widget.foreground.withValues(alpha: .10)),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: .16), blurRadius: 20, offset: const Offset(0, 7)),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(13, 11, 14, 11),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.icon == null)
                          SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2, color: widget.foreground))
                        else
                          Icon(widget.icon, color: widget.foreground, size: 21),
                        const SizedBox(width: 9),
                        Flexible(
                          child: Text(
                            widget.message,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: widget.foreground, fontWeight: FontWeight.w700, height: 1.3),
                          ),
                        ),
                        if (widget.actionLabel != null && widget.onAction != null) ...[
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () {
                              widget.onAction?.call();
                              _timer?.cancel();
                              _controller.reverse().then((_) { if (mounted) widget.onDismiss(); });
                            },
                            child: Text(widget.actionLabel!, style: TextStyle(color: widget.foreground)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
