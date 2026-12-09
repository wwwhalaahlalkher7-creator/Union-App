import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:material_ui/material_ui.dart';

/// One bounded, short-lived disk cache shared by the student's network images.
/// The limits intentionally avoid turning image caching into unbounded storage.
class TrinexImageCacheManager extends CacheManager {
  static const maxCacheObjects = 80;
  static const cacheStalePeriod = Duration(days: 7);
  static final TrinexImageCacheManager instance = TrinexImageCacheManager._();

  TrinexImageCacheManager._()
      : super(
          Config(
            'trinexStudentImages',
            stalePeriod: cacheStalePeriod,
            maxNrOfCacheObjects: maxCacheObjects,
          ),
        );
}

/// A reusable network image that shares disk cache and bounds decoded memory.
/// Web uses Image.network because cached_network_image documents that its web
/// implementation does not provide the package-managed persistent cache.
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
        final reduceMotion = MediaQuery.disableAnimationsOf(context);

        if (kIsWeb) {
          return Image.network(
            trimmedUrl,
            fit: fit,
            cacheWidth: decodeWidth,
            filterQuality: filterQuality,
              loadingBuilder: (context, child, progress) => progress == null
                ? child
                : _fallback(context, placeholderBuilder),
            errorBuilder: (context, error, stackTrace) =>
                _fallback(context, errorBuilder ?? placeholderBuilder),
          );
        }

        return CachedNetworkImage(
          imageUrl: trimmedUrl,
          cacheManager: TrinexImageCacheManager.instance,
          fit: fit,
          filterQuality: filterQuality,
          memCacheWidth: decodeWidth,
          maxWidthDiskCache: decodeWidth,
          fadeInDuration: reduceMotion ? Duration.zero : const Duration(milliseconds: 120),
          fadeOutDuration: reduceMotion ? Duration.zero : const Duration(milliseconds: 80),
          fadeInCurve: Curves.easeOut,
          placeholder: (context, url) => _fallback(context, placeholderBuilder),
          errorWidget: (context, url, error) =>
              _fallback(context, errorBuilder ?? placeholderBuilder),
        );
      },
    );
  }
}
