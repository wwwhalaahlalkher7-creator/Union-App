import 'dart:async';

import 'package:material_ui/material_ui.dart';

enum AppFeedbackType { success, info, warning, error, progress }

/// A consistent, directional feedback surface placed near the upper edge of
/// the reading area instead of the bottom navigation/keyboard region.
class AppFeedback {
  AppFeedback._();

  static OverlayEntry? _activeEntry;

  /// Stable semantic colors shared by every theme and selected accent color.
  static ({Color background, Color foreground, IconData? icon}) colorsFor(
    AppFeedbackType type,
  ) => switch (type) {
        AppFeedbackType.success => (
            background: const Color(0xFFE6F4EA),
            foreground: const Color(0xFF137333),
            icon: Icons.check_circle_outline_rounded,
          ),
        AppFeedbackType.info => (
            background: const Color(0xFFE8F0FE),
            foreground: const Color(0xFF174EA6),
            icon: Icons.info_outline_rounded,
          ),
        AppFeedbackType.warning => (
            background: const Color(0xFFFFF4E5),
            foreground: const Color(0xFF8A4B08),
            icon: Icons.warning_amber_rounded,
          ),
        AppFeedbackType.error => (
            background: const Color(0xFFFCE8E6),
            foreground: const Color(0xFFB3261E),
            icon: Icons.error_outline_rounded,
          ),
        AppFeedbackType.progress => (
            background: const Color(0xFFE8EAED),
            foreground: const Color(0xFF3C4043),
            icon: null,
          ),
      };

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

    final palette = colorsFor(type);

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) => _AppFeedbackToast(
        message: text,
        background: palette.background,
        foreground: palette.foreground,
        icon: palette.icon,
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

  static OverlayEntry? showBadge(BuildContext context, {required String message, required IconData icon}) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null || message.trim().isEmpty) return null;
    _removeActive();
    final scheme = Theme.of(context).colorScheme;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _AppFeedbackToast(
        message: message,
        background: scheme.primaryContainer,
        foreground: scheme.onPrimaryContainer,
        icon: icon,
        duration: const Duration(seconds: 4),
        onDismiss: () { if (identical(_activeEntry, entry)) _removeActive(); },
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
  Duration _remaining = Duration.zero;
  DateTime? _timerStartedAt;
  bool? _keyboardWasVisible;
  double _dismissDrag = 0;

  @override
  void initState() {
    super.initState();
    _remaining = widget.duration;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (_keyboardWasVisible == keyboardVisible) return;
    _keyboardWasVisible = keyboardVisible;
    if (keyboardVisible) {
      _pauseTimer();
    } else {
      _resumeTimer();
    }
  }

  void _pauseTimer() {
    _timer?.cancel();
    _timer = null;
    final started = _timerStartedAt;
    if (started != null) {
      final elapsed = DateTime.now().difference(started);
      _remaining = _remaining - elapsed;
      if (_remaining.isNegative) _remaining = Duration.zero;
    }
    _timerStartedAt = null;
  }

  void _resumeTimer() {
    if (_remaining <= Duration.zero || _timer != null) {
      if (_remaining <= Duration.zero) _dismiss();
      return;
    }
    _timerStartedAt = DateTime.now();
    _timer = Timer(_remaining, _dismiss);
  }

  Future<void> _dismiss() async {
    _timer?.cancel();
    _timer = null;
    if (!mounted) return;
    await _controller.reverse();
    if (mounted) widget.onDismiss();
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details, bool rtl) {
    // The toast exits in the reverse direction of its entrance: RTL to the
    // right, LTR to the left. Ignore movement in the opposite direction.
    final delta = details.primaryDelta ?? 0;
    final towardEntrance = rtl ? delta > 0 : delta < 0;
    if (!towardEntrance) return;
    setState(() => _dismissDrag = (_dismissDrag + delta).clamp(0, 180));
  }

  void _onHorizontalDragEnd(DragEndDetails details, bool rtl) {
    final velocity = details.primaryVelocity ?? 0;
    final towardEntrance = rtl ? velocity > 0 : velocity < 0;
    if (_dismissDrag >= 48 || (towardEntrance && velocity.abs() >= 420)) {
      _dismiss();
    } else {
      setState(() => _dismissDrag = 0);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return const SizedBox.shrink();
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final height = MediaQuery.sizeOf(context).height;
    return PositionedDirectional(
      start: 12,
      top: height * .24,
      child: SafeArea(
        child: Material(
          color: Colors.transparent,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (details) => _onHorizontalDragUpdate(details, rtl),
            onHorizontalDragEnd: (details) => _onHorizontalDragEnd(details, rtl),
            child: Transform.translate(
              offset: Offset(rtl ? _dismissDrag : -_dismissDrag, 0),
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
        ),
      ),
    );
  }
}
