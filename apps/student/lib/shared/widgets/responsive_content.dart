import 'package:material_ui/material_ui.dart';

import 'package:skeletonizer/skeletonizer.dart';

import '../../core/theme/design_tokens.dart';
import 'trinex_skeleton.dart';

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

class ShimmerBox extends StatelessWidget {
  const ShimmerBox({
    required this.width,
    required this.height,
    this.radius = DesignTokens.radius14,
    this.duration,
    super.key,
  });

  final double width;
  final double height;
  final double radius;
  final Duration? duration;

  @override
  Widget build(BuildContext context) => Skeletonizer.zone(
        effect: trinexShimmer(context, duration: duration),
        child: Bone(
          width: width,
          height: height,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}
