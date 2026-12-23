import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../features/eino/eino_face.dart';

/// Pull-to-refresh where Eino replaces the default spinner.
///
/// Gesture handling and the moment [onRefresh] fires are still Flutter's own,
/// so the animation never delays the request.
class TrinexRefresh extends StatefulWidget {
  const TrinexRefresh({required this.onRefresh, required this.child, super.key});

  final RefreshCallback onRefresh;
  final Widget child;

  @override
  State<TrinexRefresh> createState() => _TrinexRefreshState();
}

class _TrinexRefreshState extends State<TrinexRefresh> {
  static const double _fullPull = 90;
  static const double _size = 56;

  RefreshIndicatorStatus? _status;
  double _pull = 0;
  Timer? _hideTimer;

  bool get _dragging =>
      _status == RefreshIndicatorStatus.drag ||
      _status == RefreshIndicatorStatus.armed;

  void _onStatus(RefreshIndicatorStatus? status) {
    if (!mounted) return;
    _hideTimer?.cancel();
    setState(() {
      _status = status == RefreshIndicatorStatus.canceled ? null : status;
      if (_status == null) _pull = 0;
    });
    if (status == RefreshIndicatorStatus.done) {
      _hideTimer = Timer(const Duration(milliseconds: 450), () {
        if (!mounted) return;
        setState(() {
          _status = null;
          _pull = 0;
        });
      });
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    var next = _pull;
    if (notification is ScrollStartNotification) {
      next = 0;
    } else if (notification is OverscrollNotification &&
        notification.overscroll < 0) {
      next -= notification.overscroll; // Android
    } else if (notification is ScrollUpdateNotification) {
      final pixels = notification.metrics.pixels;
      if (pixels < 0) {
        next = -pixels; // iOS bounce
      } else {
        next -= notification.scrollDelta ?? 0;
      }
    }
    next = next.clamp(0.0, _fullPull).toDouble();
    if (next != _pull) {
      if (_dragging) {
        setState(() => _pull = next);
      } else {
        _pull = next;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final visible = _status != null;
    final progress = _dragging ? _pull / _fullPull : 1.0;
    final mood = switch (_status) {
      RefreshIndicatorStatus.armed => EinoMood.surprised,
      RefreshIndicatorStatus.snap ||
      RefreshIndicatorStatus.refresh => EinoMood.thinking,
      RefreshIndicatorStatus.done => EinoMood.success,
      _ => EinoMood.curious,
    };

    return Stack(
      fit: StackFit.passthrough,
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: RefreshIndicator.noSpinner(
            onRefresh: widget.onRefresh,
            onStatusChange: _onStatus,
            child: widget.child,
          ),
        ),
        if (visible)
          Positioned(
            top: -_size + (_size + 12) * progress,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: Opacity(
                  opacity: progress.clamp(0.0, 1.0).toDouble(),
                  child: EinoFace(size: _size, mood: mood),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
