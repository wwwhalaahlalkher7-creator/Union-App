import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../core/localization/app_localizations.dart';

/// Lets the student choose the square source area before the image is resized
/// and encoded as WebP. Only the resulting bytes are uploaded; the source is
/// never copied into a public device directory.
class ProfileAvatarCropDialog extends StatefulWidget {
  const ProfileAvatarCropDialog({super.key, required this.sourceBytes});

  final Uint8List sourceBytes;

  static Future<Uint8List?> show(BuildContext context, Uint8List bytes) {
    return showDialog<Uint8List>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ProfileAvatarCropDialog(sourceBytes: bytes),
    );
  }

  @override
  State<ProfileAvatarCropDialog> createState() => _ProfileAvatarCropDialogState();
}

class _ProfileAvatarCropDialogState extends State<ProfileAvatarCropDialog> {
  double _zoom = 1;
  double _horizontal = 0;
  double _vertical = 0;
  bool _processing = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(l10n.t('profileCropTitle'), textAlign: TextAlign.center),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipOval(
              child: SizedBox(
                width: 252,
                height: 252,
                child: Transform.scale(
                  scale: _zoom,
                  alignment: Alignment(_horizontal, _vertical),
                  child: Image.memory(
                    widget.sourceBytes,
                    fit: BoxFit.cover,
                    alignment: Alignment(_horizontal, _vertical),
                    gaplessPlayback: true,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            _CropSlider(
              label: l10n.t('profileCropZoom'),
              value: _zoom,
              min: 1,
              max: 2.4,
              divisions: 28,
              onChanged: (value) => setState(() => _zoom = value),
            ),
            _CropSlider(
              label: l10n.t('profileCropHorizontal'),
              value: _horizontal,
              min: -1,
              max: 1,
              divisions: 40,
              onChanged: (value) => setState(() => _horizontal = value),
            ),
            _CropSlider(
              label: l10n.t('profileCropVertical'),
              value: _vertical,
              min: -1,
              max: 1,
              divisions: 40,
              onChanged: (value) => setState(() => _vertical = value),
            ),
            Text(
              l10n.t('profileAvatarCropHint'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _processing ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.t('cancel')),
        ),
        FilledButton.icon(
          onPressed: _processing ? null : _createWebp,
          icon: _processing
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.check_rounded),
          label: Text(_processing ? l10n.t('profileProcessingImage') : l10n.t('profileUsePhoto')),
        ),
      ],
    );
  }

  Future<void> _createWebp() async {
    setState(() => _processing = true);
    try {
      final decoded = img.decodeImage(widget.sourceBytes);
      if (decoded == null) throw const FormatException('Unsupported image.');
      final oriented = img.bakeOrientation(decoded);
      final side = oriented.width < oriented.height ? oriented.width : oriented.height;
      final cropSide = (side / _zoom).round().clamp(1, side).toInt();
      final maxX = oriented.width - cropSide;
      final maxY = oriented.height - cropSide;
      final left = (((_horizontal + 1) / 2) * maxX).round().clamp(0, maxX).toInt();
      final top = (((_vertical + 1) / 2) * maxY).round().clamp(0, maxY).toInt();
      final cropped = img.copyCrop(
        oriented,
        x: left,
        y: top,
        width: cropSide,
        height: cropSide,
      );
      final resized = img.copyResize(
        cropped,
        width: 512,
        height: 512,
        interpolation: img.Interpolation.average,
      );
      final jpeg = Uint8List.fromList(img.encodeJpg(resized, quality: 94));
      var webp = await FlutterImageCompress.compressWithList(
        jpeg,
        minWidth: 512,
        minHeight: 512,
        quality: 86,
        format: CompressFormat.webp,
        keepExif: false,
        autoCorrectionAngle: false,
      );
      if (webp.isEmpty || !_isWebp(webp)) {
        throw const FormatException('WebP encoding failed.');
      }
      if (webp.length > 512 * 1024) {
        webp = await FlutterImageCompress.compressWithList(
          jpeg,
          minWidth: 512,
          minHeight: 512,
          quality: 76,
          format: CompressFormat.webp,
          keepExif: false,
          autoCorrectionAngle: false,
        );
      }
      if (webp.isEmpty || webp.length > 512 * 1024 || !_isWebp(webp)) {
        throw const FormatException('Compressed image exceeds the profile limit.');
      }
      if (!mounted) return;
      Navigator.of(context).pop(Uint8List.fromList(webp));
    } catch (_) {
      if (!mounted) return;
      setState(() => _processing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).t('profileImageProcessFailed'))),
      );
    }
  }

  bool _isWebp(List<int> bytes) =>
      bytes.length >= 12 &&
      String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
      String.fromCharCodes(bytes.skip(8).take(4)) == 'WEBP';
}

class _CropSlider extends StatelessWidget {
  const _CropSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
        Slider(value: value, min: min, max: max, divisions: divisions, onChanged: onChanged),
      ],
    );
  }
}
