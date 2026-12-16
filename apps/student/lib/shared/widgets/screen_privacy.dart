import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Prevents Android screenshots and screen recording only while a sensitive
/// condition is active (for example, while a password is revealed).
///
/// Each mounted instance owns one lease. The native secure flag is enabled
/// when the first lease is acquired and cleared only after the last lease is
/// released, so overlapping sensitive screens cannot unlock each other.
class ScreenPrivacy extends StatefulWidget {
  const ScreenPrivacy({required this.child, this.enabled = false, super.key});

  final Widget child;
  final bool enabled;

  @override
  State<ScreenPrivacy> createState() => _ScreenPrivacyState();
}

class _ScreenPrivacyState extends State<ScreenPrivacy> {
  static const MethodChannel _channel = MethodChannel('app.trinex/privacy');
  static final Set<Object> _activeLeases = <Object>{};
  static Future<void> _nativeQueue = Future<void>.value();

  final Object _leaseToken = Object();
  bool _holdingLease = false;

  static void _queueNativeState(bool blocked) {
    if (defaultTargetPlatform != TargetPlatform.android) return;

    // Native transitions must remain ordered. Catch errors inside the queued
    // operation so one failed channel call cannot prevent later transitions.
    _nativeQueue = _nativeQueue.then<void>((_) async {
      try {
        await _channel.invokeMethod<bool>(
          'setCaptureBlocked',
          <String, Object>{'blocked': blocked},
        );
      } on MissingPluginException {
        // Protection is best-effort if the native handler is unavailable.
      } on PlatformException {
        // Never block access to the screen because protection failed.
      } catch (_) {
        // Keep the queue usable after an unexpected channel failure.
      }
    });
  }

  static void _acquireLease(Object token) {
    final wasUnprotected = _activeLeases.isEmpty;
    if (!_activeLeases.add(token)) return;
    if (wasUnprotected) _queueNativeState(true);
  }

  static void _releaseLease(Object token) {
    if (!_activeLeases.remove(token)) return;
    if (_activeLeases.isEmpty) _queueNativeState(false);
  }

  void _syncLease(bool shouldHold) {
    if (shouldHold == _holdingLease) return;

    _holdingLease = shouldHold;
    if (shouldHold) {
      _acquireLease(_leaseToken);
    } else {
      _releaseLease(_leaseToken);
    }
  }

  @override
  void initState() {
    super.initState();
    _syncLease(widget.enabled);
  }

  @override
  void didUpdateWidget(covariant ScreenPrivacy oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncLease(widget.enabled);
  }

  @override
  void dispose() {
    _syncLease(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
