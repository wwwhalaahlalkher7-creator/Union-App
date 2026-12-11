import 'package:material_ui/material_ui.dart';

/// A compact pulse attached to the actual like control (never a screen overlay).
class LikeActionIcon extends StatefulWidget {
  const LikeActionIcon({
    required this.isLiked,
    required this.onPressed,
    this.size = 18,
    this.color,
    this.tooltip,
    super.key,
  });

  final bool isLiked;
  final VoidCallback? onPressed;
  final double size;
  final Color? color;
  final String? tooltip;

  @override
  State<LikeActionIcon> createState() => _LikeActionIconState();
}

class _LikeActionIconState extends State<LikeActionIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 330),
  );
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween<double>(begin: 1.0, end: 1.28).chain(CurveTween(curve: Curves.easeOutBack)), weight: 48),
    TweenSequenceItem(tween: Tween<double>(begin: 1.28, end: 1.0).chain(CurveTween(curve: Curves.easeOutCubic)), weight: 52),
  ]).animate(_controller);

  @override
  void didUpdateWidget(covariant LikeActionIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isLiked && widget.isLiked && !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: widget.tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: widget.onPressed,
      icon: ScaleTransition(
        scale: _scale,
        child: Icon(
          widget.isLiked ? Icons.thumb_up_rounded : Icons.thumb_up_alt_outlined,
          size: widget.size,
          color: widget.color,
        ),
      ),
    );
  }
}
