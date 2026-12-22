import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// A short, one-shot entrance used for key dashboard sections.
/// It never loops, uses only opacity/translation, and respects Android/iOS
/// reduced-motion accessibility settings.
class LightweightEntry extends StatefulWidget {
  const LightweightEntry({
    required this.child,
    this.order = 0,
    this.duration = const Duration(milliseconds: 340),
    super.key,
  });

  final Widget child;
  final int order;
  final Duration duration;

  @override
  State<LightweightEntry> createState() => _LightweightEntryState();
}

class _LightweightEntryState extends State<LightweightEntry>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  Timer? _delay;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion) {
      _delay?.cancel();
      _started = true;
      _controller.value = 1;
      return;
    }
    if (_started) return;
    _started = true;

    final delay = Duration(milliseconds: widget.order.clamp(0, 5).toInt() * 48);
    if (delay == Duration.zero) {
      _controller.forward();
    } else {
      _delay = Timer(delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void didUpdateWidget(covariant LightweightEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _curve.value,
        child: Transform.translate(
          offset: Offset(0, 10 * (1 - _curve.value)),
          child: child,
        ),
      ),
    );
  }
}
