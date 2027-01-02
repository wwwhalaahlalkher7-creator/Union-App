part of 'content_detail_screen.dart';

class _DetailHeroCover extends StatelessWidget {
  const _DetailHeroCover({
    required this.imageUrl,
    required this.type,
    required this.contentId,
    required this.label,
    required this.icon,
  });

  final String? imageUrl;
  final String type;
  final String contentId;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim();
    if (url == null || url.isEmpty) {
      return SizedBox.expand(child: _Fallback(label: label, icon: icon));
    }

    final cover = Material(
      color: Theme.of(context).colorScheme.surface,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AppNetworkImage(
            url,
            fit: BoxFit.contain,
            maxCacheWidth: 1920,
            placeholderBuilder: (_) => SizedBox.expand(child: _Fallback(label: label, icon: icon)),
            errorBuilder: (_) => SizedBox.expand(child: _Fallback(label: label, icon: icon)),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Theme.of(context).colorScheme.scrim.withValues(alpha: .20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return MediaQuery.of(context).disableAnimations
        ? cover
        : Hero(tag: contentMediaHeroTag(type, contentId), child: cover);
  }
}

class _Gallery extends StatelessWidget {
  const _Gallery({required this.images});
  final List<String> images;

  @override
  Widget build(BuildContext context) {
    if (images.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 12, 0),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 7,
          mainAxisSpacing: 7,
        ),
        itemCount: images.length,
        itemBuilder: (context, index) => ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: AppNetworkImage(
              images[index],
              fit: BoxFit.contain,
              placeholderBuilder: (_) => Container(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                child: const Icon(Icons.image_outlined),
              ),
              errorBuilder: (_) => Container(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                child: const Icon(Icons.broken_image_outlined),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback({required this.label, required this.icon});
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: 190,
      color: cs.surfaceContainerHigh,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: cs.primary),
            if (label.isNotEmpty) ...[
              const SizedBox(height: 7),
              Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: cs.primary)),
            ],
          ],
        ),
      ),
    );
  }
}

