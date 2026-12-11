import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';

/// Centers page content and keeps reading widths comfortable on large screens
/// while preserving useful horizontal space on compact devices.
class ResponsiveContent extends StatelessWidget {
  const ResponsiveContent({
    required this.child,
    this.padding,
    this.maxWidth = DesignTokens.maxContentWidth,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : maxWidth;
        final resolvedPadding = padding ?? EdgeInsets.symmetric(
          horizontal: DesignTokens.pageHorizontalPadding(availableWidth),
        );

        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Padding(
              padding: resolvedPadding,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class ShimmerBox extends StatefulWidget {
  const ShimmerBox({
    required this.width,
    required this.height,
    this.radius = DesignTokens.radius14,
    this.duration = const Duration(milliseconds: 1350),
    super.key,
  });

  final double width;
  final double height;
  final double radius;
  final Duration duration;

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant ShimmerBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) _syncAnimation();
  }

  void _syncAnimation() {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    _controller.duration = reduceMotion ? Duration(milliseconds: widget.duration.inMilliseconds * 2) : widget.duration;
    final shouldAnimate = TickerMode.valuesOf(context).enabled;
    if (shouldAnimate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldAnimate && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment(-1.2 + _controller.value * 2.4, 0),
          end: Alignment(-.2 + _controller.value * 2.4, 0),
          colors: [base, base.withValues(alpha: reduceMotion ? .22 : .42), base],
        ).createShader(bounds),
        child: Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: base,
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        ),
      ),
    );
  }
}
