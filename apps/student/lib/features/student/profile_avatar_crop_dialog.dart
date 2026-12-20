import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../core/localization/app_localizations.dart';

/// Lets the student zoom with two fingers and reposition the image by dragging
/// it inside a circular preview. Only the final optimized WebP bytes are kept.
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
  static const double _viewportSize = 252;
  static const double _minimumScale = 1;
  static const double _maximumScale = 5;

  late final img.Image _oriented;
  late final Uint8List _previewBytes;
  late final double _baseScale;
  late final double _baseWidth;
  late final double _baseHeight;
  double _scale = 1;
  Offset _offset = Offset.zero;
  double _gestureStartScale = 1;
  Offset _gestureStartOffset = Offset.zero;
  Offset _gestureStartFocal = Offset.zero;
  bool _processing = false;
  bool _initializationFailed = false;

  @override
  void initState() {
    super.initState();
    try {
      final decoded = img.decodeImage(widget.sourceBytes);
      if (decoded == null) throw const FormatException('Unsupported image.');
      _oriented = img.bakeOrientation(decoded);
      final shortestSide = _oriented.width < _oriented.height
          ? _oriented.width
          : _oriented.height;
      _baseScale = _viewportSize / shortestSide;
      _baseWidth = _oriented.width * _baseScale;
      _baseHeight = _oriented.height * _baseScale;
      _previewBytes = Uint8List.fromList(img.encodeJpg(_oriented, quality: 92));
    } catch (_) {
      _initializationFailed = true;
      _oriented = img.Image(width: 1, height: 1);
      _baseScale = 1;
      _baseWidth = _viewportSize;
      _baseHeight = _viewportSize;
      _previewBytes = Uint8List(0);
    }
  }

  void _startGesture(ScaleStartDetails details) {
    _gestureStartScale = _scale;
    _gestureStartOffset = _offset;
    _gestureStartFocal = details.localFocalPoint;
  }

  void _updateGesture(ScaleUpdateDetails details) {
    if (_initializationFailed || _processing) return;
    final nextScale = (_gestureStartScale * details.scale)
        .clamp(_minimumScale, _maximumScale)
        .toDouble();
    final center = const Offset(_viewportSize / 2, _viewportSize / 2);
    final startRelative = _gestureStartFocal - center;
    final currentRelative = details.localFocalPoint - center;
    final ratio = nextScale / _gestureStartScale;
    final nextOffset = currentRelative - (startRelative - _gestureStartOffset) * ratio;
    setState(() {
      _scale = nextScale;
      _offset = _clampOffset(nextOffset, nextScale);
    });
  }

  Offset _clampOffset(Offset offset, double scale) {
    final scaledWidth = _baseWidth * scale;
    final scaledHeight = _baseHeight * scale;
    final maxX = ((scaledWidth - _viewportSize) / 2).clamp(0, double.infinity).toDouble();
    final maxY = ((scaledHeight - _viewportSize) / 2).clamp(0, double.infinity).toDouble();
    return Offset(offset.dx.clamp(-maxX, maxX).toDouble(), offset.dy.clamp(-maxY, maxY).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(l10n.t('profileCropTitle'), textAlign: TextAlign.center),
      content: _initializationFailed
          ? Text(l10n.t('profileImageProcessFailed'), textAlign: TextAlign.center)
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: _startGesture,
                  onScaleUpdate: _updateGesture,
                  child: ClipOval(
                    child: SizedBox(
                      width: _viewportSize,
                      height: _viewportSize,
                      child: ColoredBox(
                        color: colors.surfaceContainerHighest,
                        child: Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.hardEdge,
                          children: [
                            Transform.translate(
                              offset: _offset,
                              child: Transform.scale(
                                scale: _scale,
                                child: OverflowBox(
                                  alignment: Alignment.center,
                                  minWidth: _baseWidth,
                                  maxWidth: _baseWidth,
                                  minHeight: _baseHeight,
                                  maxHeight: _baseHeight,
                                  child: SizedBox(
                                    width: _baseWidth,
                                    height: _baseHeight,
                                    child: Image.memory(
                                      _previewBytes,
                                      fit: BoxFit.fill,
                                      gaplessPlayback: true,
                                      filterQuality: FilterQuality.high,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.pinch_rounded, size: 18, color: colors.primary),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        l10n.t('profileAvatarCropHint'),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ],
            ),
      actions: [
        TextButton(
          onPressed: _processing ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.t('cancel')),
        ),
        FilledButton.icon(
          onPressed: _processing || _initializationFailed ? null : _createWebp,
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
      final shortestSide = _oriented.width < _oriented.height
          ? _oriented.width
          : _oriented.height;
      final cropSide = (shortestSide / _scale).round().clamp(1, shortestSide).toInt();
      final screenToSource = _baseScale * _scale;
      final centerX = _oriented.width / 2 - (_offset.dx / screenToSource);
      final centerY = _oriented.height / 2 - (_offset.dy / screenToSource);
      final maxLeft = _oriented.width - cropSide;
      final maxTop = _oriented.height - cropSide;
      final left = (centerX - cropSide / 2).round().clamp(0, maxLeft).toInt();
      final top = (centerY - cropSide / 2).round().clamp(0, maxTop).toInt();
      final cropped = img.copyCrop(
        _oriented,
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
