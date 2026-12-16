import 'package:material_ui/material_ui.dart';

/// Network images use Flutter's decoded in-memory image cache only. This avoids
/// leaving downloaded image files in the app's persistent or temporary storage.
class AppNetworkImage extends StatelessWidget {
  const AppNetworkImage(
    this.url, {
    super.key,
    this.fit = BoxFit.cover,
    this.filterQuality = FilterQuality.low,
    this.maxCacheWidth = 2560,
    this.placeholderBuilder,
    this.errorBuilder,
    this.gaplessPlayback = true,
  });

  final String url;
  final BoxFit fit;
  final FilterQuality filterQuality;
  final int maxCacheWidth;
  final WidgetBuilder? placeholderBuilder;
  final WidgetBuilder? errorBuilder;
  final bool gaplessPlayback;

  Widget _fallback(BuildContext context, WidgetBuilder? builder) {
    if (builder != null) return builder(context);
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.surfaceContainerHigh,
      child: Center(
        child: Icon(Icons.image_outlined, color: colors.onSurfaceVariant, size: 28),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trimmedUrl = url.trim();
    if (trimmedUrl.isEmpty) return _fallback(context, errorBuilder);

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.hasBoundedWidth && constraints.maxWidth > 0
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final decodeWidth = (availableWidth * dpr)
            .round()
            .clamp(1, maxCacheWidth)
            .toInt();
        return Image.network(
          trimmedUrl,
          fit: fit,
          cacheWidth: decodeWidth,
          filterQuality: filterQuality,
          gaplessPlayback: gaplessPlayback,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) return child;
            return _fallback(context, placeholderBuilder);
          },
          errorBuilder: (context, error, stackTrace) =>
              _fallback(context, errorBuilder ?? placeholderBuilder),
        );
      },
    );
  }
}
