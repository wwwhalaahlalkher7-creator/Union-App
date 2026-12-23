import 'package:material_ui/material_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// The single shimmer style used by every skeleton in the app.
ShimmerEffect trinexShimmer(BuildContext context, {Duration? duration}) {
  final colors = Theme.of(context).colorScheme;
  final base = colors.surfaceContainerHighest;
  return ShimmerEffect(
    baseColor: base,
    highlightColor: Color.alphaBlend(colors.surface.withValues(alpha: .65), base),
    duration: duration ??
        Duration(
          milliseconds: MediaQuery.of(context).disableAnimations ? 2800 : 1400,
        ),
  );
}

/// Turns real widgets, filled with placeholder data, into a shimmer skeleton.
class TrinexSkeleton extends StatelessWidget {
  const TrinexSkeleton({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Skeletonizer(
        effect: trinexShimmer(context),
        child: child,
      );
}
