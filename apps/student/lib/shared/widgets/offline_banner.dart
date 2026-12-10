import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/network/offline_state.dart';

/// Compact top-center indicator. Tapping it reveals the localized status beside
/// the icon, then collapses it without changing the page layout.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        PositionedDirectional(
          top: MediaQuery.paddingOf(context).top + 7,
          start: 0,
          end: 0,
          height: 44,
          child: Center(
            child: ValueListenableBuilder<bool>(
              valueListenable: OfflineState.instance.isOffline,
              builder: (context, offline, _) => _ConnectionIndicator(offline: offline),
            ),
          ),
        ),
      ],
    );
  }
}

class _ConnectionIndicator extends StatefulWidget {
  const _ConnectionIndicator({required this.offline});
  final bool offline;

  @override
  State<_ConnectionIndicator> createState() => _ConnectionIndicatorState();
}

class _ConnectionIndicatorState extends State<_ConnectionIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  Timer? _messageTimer;
  Timer? _shrinkTimer;
  bool _expanded = false;
  bool _enlarged = false;

  @override
  void didUpdateWidget(covariant _ConnectionIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.offline != widget.offline && mounted) {
      _revealStatus();
    }
  }

  void _revealStatus() {
    _messageTimer?.cancel();
    _shrinkTimer?.cancel();
    _pulse.forward(from: 0);
    setState(() {
      _enlarged = true;
      _expanded = true;
    });
    _messageTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() => _expanded = false);
      _shrinkTimer = Timer(const Duration(milliseconds: 500), () {
        if (mounted) setState(() => _enlarged = false);
      });
    });
  }

  @override
  void dispose() {
    _messageTimer?.cancel();
    _shrinkTimer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final label = l10n.t(widget.offline ? 'offline' : 'connected');
    final iconColor = widget.offline ? colors.error : colors.primary;
    final enlarged = _enlarged ? 38.0 : 30.0;
    final labelPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
      ),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout(maxWidth: MediaQuery.sizeOf(context).width - 110);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final messageWidth = (labelPainter.width + 19)
        .clamp(44.0, screenWidth - enlarged - 24)
        .toDouble();
    labelPainter.dispose();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      label: label,
      liveRegion: true,
      child: Tooltip(
        message: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(30),
            onTap: _revealStatus,
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) {
                final pulseValue = Curves.easeOut.transform(_pulse.value);
                final scale = 1 + (0.10 * (1 - pulseValue));
                return Transform.scale(scale: scale, child: child);
              },
              child: AnimatedContainer(
                duration: Duration(milliseconds: reduceMotion ? 560 : 390),
                curve: Curves.easeInOutCubic,
                height: enlarged,
                width: _expanded ? messageWidth + enlarged - 2 : enlarged,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: colors.surface.withValues(alpha: .96),
                  borderRadius: BorderRadius.circular(enlarged),
                  border: Border.all(color: iconColor.withValues(alpha: .22)),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .10), blurRadius: 12, offset: const Offset(0, 3))],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(widget.offline ? Icons.wifi_off_rounded : Icons.wifi_rounded, size: 17, color: iconColor),
                    const SizedBox(width: 7),
                    Flexible(
                      child: AnimatedSwitcher(
                        duration: Duration(milliseconds: reduceMotion ? 240 : 180),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(begin: const Offset(.08, 0), end: Offset.zero).animate(animation),
                            child: child,
                          ),
                        ),
                        child: _expanded
                            ? Text(label, key: const ValueKey('connection-label'), maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: colors.onSurface))
                            : const SizedBox(key: ValueKey('connection-empty'), width: 0),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
