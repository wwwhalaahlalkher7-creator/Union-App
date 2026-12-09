import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:material_ui/material_ui.dart';

class AdminImageCacheManager extends CacheManager {
  static const maxCacheObjects = 50;
  static const cacheStalePeriod = Duration(days: 7);
  static final AdminImageCacheManager instance = AdminImageCacheManager._();

  AdminImageCacheManager._()
      : super(
          Config(
            'trinexAdminImages',
            stalePeriod: cacheStalePeriod,
            maxNrOfCacheObjects: maxCacheObjects,
          ),
        );
}

/// Cached previews for content images in the administration app.
class AdminNetworkImage extends StatelessWidget {
  const AdminNetworkImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.placeholder,
    this.errorWidget,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? placeholder;
  final Widget? errorWidget;

  @override
  Widget build(BuildContext context) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return errorWidget ?? const SizedBox.shrink();
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final widthForCache = width == null || !width!.isFinite
        ? null
        : (width! * dpr).round().clamp(1, 2048).toInt();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return CachedNetworkImage(
      imageUrl: trimmed,
      cacheManager: AdminImageCacheManager.instance,
      width: width,
      height: height,
      fit: fit,
      memCacheWidth: widthForCache,
      maxWidthDiskCache: widthForCache,
      fadeInDuration: reduceMotion ? Duration.zero : const Duration(milliseconds: 100),
      fadeOutDuration: reduceMotion ? Duration.zero : const Duration(milliseconds: 70),
      placeholder: (_, __) => placeholder ?? const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      errorWidget: (_, __, ___) => errorWidget ?? const Icon(Icons.broken_image_outlined),
    );
  }
}
