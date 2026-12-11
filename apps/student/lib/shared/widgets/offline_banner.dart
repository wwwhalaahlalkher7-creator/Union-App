import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/network/offline_state.dart';

/// Dark-palette connection status indicator, placed next to the notification bell.
class ConnectionStatusIndicator extends StatelessWidget {
  const ConnectionStatusIndicator({super.key, required this.maxWidth});

  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: OfflineState.instance.isOffline,
      builder: (context, offline, _) => _ConnectionIndicator(
        offline: offline,
        maxWidth: maxWidth,
      ),
    );
  }
}

class _ConnectionIndicator extends StatefulWidget {
  const _ConnectionIndicator({required this.offline, required this.maxWidth});
  final bool offline;
  final double maxWidth;

  @override
  State<_ConnectionIndicator> createState() => _ConnectionIndicatorState();
}

class _ConnectionIndicatorState extends State<_ConnectionIndicator>
    with SingleTickerProviderStateMixin {
  static const _surface = Color(0xFF202124);
  static const _foreground = Color(0xFFE8EAED);
  static const _online = Color(0xFF8AB4F8);
  static const _offline = Color(0xFFF2B8B5);

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  Timer? _messageTimer;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _pulse.value = 1;
  }

  @override
  void didUpdateWidget(covariant _ConnectionIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.offline != widget.offline) _showStatus();
  }

  void _showStatus() {
    _messageTimer?.cancel();
    _pulse.forward(from: 0);
    setState(() => _expanded = true);
    _messageTimer = Timer(const Duration(seconds: 5), _collapse);
  }

  void _collapse() {
    _messageTimer?.cancel();
    _messageTimer = null;
    if (!mounted) return;
    setState(() => _expanded = false);
  }

  void _handleTap() {
    if (_expanded) {
      _collapse();
    } else {
      _showStatus();
    }
  }

  @override
  void dispose() {
    _messageTimer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final label = l10n.t(widget.offline ? 'offline' : 'connected');
    final iconColor = widget.offline ? _offline : _online;
    final labelPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
      ),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout(maxWidth: MediaQuery.sizeOf(context).width * .36);
    // Expand into the flexible space reported by the header rather than
    // covering the notification button or the student's avatar.
    final canExpand = widget.maxWidth >= 60;
    final expandedWidth = canExpand
        ? (labelPainter.width + 44).clamp(60.0, widget.maxWidth).toDouble()
        : 34.0;
    labelPainter.dispose();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      button: true,
      label: label,
      hint: l10n.t('checkConnection'),
      liveRegion: true,
      child: Tooltip(
        message: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: _handleTap,
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) {
                final pulseValue = Curves.easeOut.transform(_pulse.value);
                final scale = 1 + (0.08 * (1 - pulseValue));
                return Transform.scale(scale: scale, child: child);
              },
              child: AnimatedContainer(
                duration: Duration(milliseconds: reduceMotion ? 360 : 220),
                curve: Curves.easeInOutCubic,
                width: _expanded && canExpand ? expandedWidth : 34,
                height: 34,
                padding: EdgeInsets.symmetric(horizontal: _expanded && canExpand ? 8 : 0),
                decoration: BoxDecoration(
                  color: _surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: iconColor.withValues(alpha: .42)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .20),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: AnimatedSwitcher(
                  duration: Duration(milliseconds: reduceMotion ? 180 : 140),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: _expanded && canExpand
                      ? Directionality(
                          textDirection: TextDirection.rtl,
                          child: Row(
                            key: const ValueKey('connection-expanded'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                widget.offline ? Icons.wifi_off_rounded : Icons.wifi_rounded,
                                size: 17,
                                color: iconColor,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Directionality(
                                  textDirection: Directionality.of(context),
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: _foreground,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : Center(
                          key: const ValueKey('connection-collapsed'),
                          child: Icon(
                            widget.offline ? Icons.wifi_off_rounded : Icons.wifi_rounded,
                            size: 18,
                            color: iconColor,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
