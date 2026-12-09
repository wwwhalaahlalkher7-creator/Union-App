import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import '../../core/di/app_dependencies.dart';
import '../../core/localization/app_localizations.dart';
import '../../data/repositories/downloaded_materials_store.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/list_skeleton.dart';
import '../../shared/widgets/app_feedback.dart';
import 'materials_screen.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  final DownloadedMaterialsStore _store = DownloadedMaterialsStore();
  List<DownloadedMaterial> _items = const [];
  bool _loading = true;
  bool _wifiOnly = false;
  bool _exportPublic = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final profile = await AppDependencies.instance.authStorage.profile;
    final ownerKey = (profile?['studentId'] ?? profile?['studentNumber'] ?? 'guest').toString();
    final values = await Future.wait([
      _store.list(ownerKey: ownerKey),
      DownloadPreferences.wifiOnly,
      DownloadPreferences.exportToPublicDownloads,
    ]);
    if (!mounted) return;
    setState(() {
      _items = values[0] as List<DownloadedMaterial>;
      _wifiOnly = values[1] as bool;
      _exportPublic = values[2] as bool;
      _loading = false;
    });
  }

  Future<void> _setWifiOnly(bool value) async {
    await DownloadPreferences.setWifiOnly(value);
    if (!mounted) return;
    setState(() => _wifiOnly = value);
  }

  Future<void> _setExportPublic(bool value) async {
    await DownloadPreferences.setExportToPublicDownloads(value);
    if (!mounted) return;
    setState(() => _exportPublic = value);
  }

  String _formatDate(String value, AppLocalizations l10n) {
    final date = DateTime.tryParse(value);
    if (date == null) return l10n.t('downloadUnknownValue');
    final local = date.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '${local.year}/$month/$day';
  }

  String _formatBytes(int? bytes, AppLocalizations l10n) {
    if (bytes == null || bytes <= 0) return l10n.t('downloadUnknownValue');
    const units = ['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
  }

  Future<void> _open(DownloadedMaterial item) async {
    final l10n = AppLocalizations.of(context);
    final file = item.file;
    if (!await _store.isValidPdfFile(file)) {
      if (mounted) {
        AppFeedback.show(
          context,
          message: l10n.t('downloadFileMissing'),
          type: AppFeedbackType.warning,
        );
      }
      await _load();
      return;
    }
    if (!mounted) return;
    final token = (await AppDependencies.instance.authStorage.accessToken) ?? '';
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PdfMaterialViewerScreen(
        title: item.title,
        materialId: item.materialId,
        url: null,
        accessToken: token,
        localFile: file,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final canCheckWifi = !kIsWeb && Platform.isAndroid;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 30),
        children: [
          Text(l10n.t('downloadsTitle'), textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          Text(l10n.t('downloadsIntro'),
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _wifiOnly,
                  onChanged: _loading || !canCheckWifi ? null : _setWifiOnly,
                  title: Text(l10n.t('downloadWifiOnly'), textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    canCheckWifi
                        ? l10n.t('downloadWifiOnlySubtitle')
                        : l10n.t('downloadWifiUnavailable'),
                    textAlign: TextAlign.end,
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _exportPublic,
                  onChanged: _loading ? null : _setExportPublic,
                  title: Text(l10n.t('downloadExportPublic'), textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    l10n.t('downloadExportPublicSubtitle'),
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_loading)
            const MaterialRowSkeleton(count: 3)
          else if (_items.isEmpty)
            AppCard(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.download_for_offline_outlined, size: 36),
              const SizedBox(height: 8),
              Text(l10n.t('downloadsEmpty'), textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(l10n.t('downloadsEmptyHint'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
            ]))
          else
            for (final item in _items)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: AppCard(
                  onTap: () => _open(item),
                  child: Row(children: [
                    const Icon(Icons.picture_as_pdf_outlined, size: 28),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(
                        '${_formatBytes(item.fileSizeBytes, l10n)} • ${l10n.t('downloadedAt', {'date': _formatDate(item.downloadedAt, l10n)})}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                      if (item.sourceModifiedAt != null && item.sourceModifiedAt!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          l10n.t('downloadSourceUpdated', {'date': _formatDate(item.sourceModifiedAt!, l10n)}),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ])),
                    const SizedBox(width: 8),
                    const Icon(Icons.open_in_new_rounded),
                  ]),
                ),
              ),
        ],
      ),
    );
  }
}
