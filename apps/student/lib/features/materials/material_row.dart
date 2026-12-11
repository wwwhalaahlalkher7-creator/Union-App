part of 'materials_screen.dart';

class _MaterialRow extends StatelessWidget {
  const _MaterialRow({
    required this.material,
    this.updateAvailable = false,
    required this.progressFuture,
    this.showProgress = true,
    this.downloadTooltip = 'Download sheet',
    required this.onTap,
    required this.onDownload,
    required this.onView,
    required this.downloadPhase,
    required this.downloadProgress,
    this.downloadPaused = false,
    this.onProgressTap,
    required this.onSuccessAnimationComplete,
  });

  final MaterialItem material;
  final bool updateAvailable;
  final Future<ProgressSnapshot>? progressFuture;
  final bool showProgress;
  final String downloadTooltip;
  final VoidCallback onTap;
  final VoidCallback onDownload;
  final VoidCallback onView;
  final DownloadActionPhase downloadPhase;
  final double? downloadProgress;
  final bool downloadPaused;
  final VoidCallback? onProgressTap;
  final VoidCallback onSuccessAnimationComplete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;

    return FutureBuilder<ProgressSnapshot>(
      future: progressFuture,
      builder: (context, snapshot) {
        MaterialProgress? progress;
        for (final item in snapshot.data?.items ?? const <MaterialProgress>[]) {
          if (item.materialId == material.id) {
            progress = item;
            break;
          }
        }
        final percent = (progress?.percent ?? 0).clamp(0, 100).toInt();
        // Only the backend's one-time completion XP award marks a material complete.
        final completed = progress?.completed == true;

        return InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(Icons.open_in_new_rounded, size: 15, color: cs.onSurfaceVariant),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            material.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.start,
                            style: const TextStyle(fontSize: 10.8, fontWeight: FontWeight.w700),
                          ),
                          if (material.size != null && material.size! > 0) ...[
                            const SizedBox(height: 2),
                            Text(
                              _formatFileSize(material.size!),
                              textAlign: TextAlign.start,
                              style: TextStyle(fontSize: 9, color: cs.onSurfaceVariant),
                            ),
                          ],
                          if (material.modifiedAt != null && material.modifiedAt!.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              l10n.t('materialSourceLastUpdated', {'date': _formatMaterialDate(material.modifiedAt!)}),
                              textAlign: TextAlign.start,
                              style: TextStyle(fontSize: 9, color: cs.onSurfaceVariant),
                            ),
                          ],
                          if (updateAvailable) ...[
                            const SizedBox(height: 3),
                            Text(
                              l10n.t('materialUpdateAvailable'),
                              textAlign: TextAlign.start,
                              style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: cs.tertiary),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 2),
                    AnimatedDownloadButton(
                      key: ValueKey('download-action-${material.id}'),
                      phase: downloadPhase,
                      progress: downloadProgress,
                      downloadLabel: l10n.t('downloadAction'),
                      viewLabel: l10n.t('viewAction'),
                      successLabel: l10n.t('downloadComplete'),
                      retryLabel: l10n.t('retryDownload'),
                      tooltip: downloadTooltip,
                      onDownload: onDownload,
                      onView: onView,
                      onSuccessAnimationComplete: onSuccessAnimationComplete,
                    ),
                  ],
                ),
                if (showProgress) ...[
                const SizedBox(height: 7),
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: onProgressTap,
                        child: Tooltip(
                          message: downloadPaused ? 'استئناف التنزيل' : 'إيقاف التنزيل مؤقتًا',
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: percent / 100),
                              duration: const Duration(milliseconds: 420),
                              curve: Curves.easeOutCubic,
                              builder: (context, value, _) => LinearProgressIndicator(
                                value: downloadProgress ?? value,
                                minHeight: 7,
                                backgroundColor: cs.surfaceContainerHighest,
                                color: downloadPaused ? cs.tertiary : cs.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (onProgressTap != null) ...[
                      const SizedBox(width: 6),
                      Icon(downloadPaused ? Icons.play_circle_outline_rounded : Icons.pause_circle_outline_rounded, size: 17, color: cs.primary),
                    ],
                    const SizedBox(width: 8),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: percent.toDouble()),
                      duration: const Duration(milliseconds: 520),
                      curve: Curves.easeOutCubic,
                      builder: (context, value, _) => Text(
                        completed ? l10n.t('completed') : '${l10n.t('progress')}: ${value.round()}%',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: completed ? cs.primary : cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

String _formatFileSize(int bytes) {
  if (bytes <= 0) return '';
  const units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var index = 0;
  while (value >= 1024 && index < units.length - 1) {
    value /= 1024;
    index++;
  }
  final decimals = index == 0 ? 0 : (value >= 10 ? 1 : 2);
  return '${value.toStringAsFixed(decimals)} ${units[index]}';
}



String _formatMaterialDate(String value) {
  final date = DateTime.tryParse(value);
  if (date == null) return value;
  final local = date.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '${local.year}/$month/$day';
}
