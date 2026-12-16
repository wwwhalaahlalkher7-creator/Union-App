import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Prevents Android screenshots/recording only while the supplied condition is
/// active. Password screens enable it when a password is explicitly revealed.
/// The reference count allows multiple sensitive fields/routes to overlap.
class ScreenPrivacy extends StatefulWidget {
  const ScreenPrivacy({required this.child, this.enabled = true, super.key});

  final Widget child;
  final bool enabled;

  @override
  State<ScreenPrivacy> createState() => _ScreenPrivacyState();
}

class _ScreenPrivacyState extends State<ScreenPrivacy> {
  static const MethodChannel _channel = MethodChannel('app.trinex/privacy');
  static int _activeLeases = 0;
  static Future<void> _channelQueue = Future<void>.value();

  bool _holdingLease = false;

  static Future<void> _enqueuePrivacyState(bool blocked) {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return Future<void>.value();
    }

    Future<void> sendState() async {
      try {
        await _channel.invokeMethod<void>(
          'setCaptureBlocked',
          <String, Object>{'blocked': blocked},
        );
      } on MissingPluginException {
        // A missing native handler must never prevent access to the screen.
      } on PlatformException {
        // Screenshot protection is best-effort and Android-only.
      } catch (_) {
        // A platform-channel failure must not poison later state updates.
      }
    }

    // Recover from an earlier failed channel operation before sending the
    // newest state. Otherwise one failed Future could silently block every
    // subsequent enable/disable request in this process.
    _channelQueue = _channelQueue.then<void>(
      (_) => sendState(),
      onError: (Object _, StackTrace __) => sendState(),
    );
    return _channelQueue;
  }

  static Future<void> _acquire() {
    final wasInactive = _activeLeases == 0;
    _activeLeases += 1;
    return wasInactive ? _enqueuePrivacyState(true) : Future<void>.value();
  }

  static Future<void> _release() {
    if (_activeLeases == 0) return Future<void>.value();
    _activeLeases -= 1;
    return _activeLeases == 0
        ? _enqueuePrivacyState(false)
        : Future<void>.value();
  }

  @override
  void initState() {
    super.initState();
    _syncLease(widget.enabled);
  }

  @override
  void didUpdateWidget(covariant ScreenPrivacy oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      _syncLease(widget.enabled);
    }
  }

  void _syncLease(bool shouldHold) {
    if (shouldHold && !_holdingLease) {
      _holdingLease = true;
      unawaited(_acquire());
    } else if (!shouldHold && _holdingLease) {
      _holdingLease = false;
      unawaited(_release());
    }
  }

  @override
  void dispose() {
    if (_holdingLease) {
      _holdingLease = false;
      unawaited(_release());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
