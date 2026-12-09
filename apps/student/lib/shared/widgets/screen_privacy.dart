import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Prevents Android screenshots/recording while a sensitive route is visible.
///
/// The reference count allows sensitive routes to be stacked safely (for
/// example, opening password recovery from account settings). Other platforms
/// deliberately remain unchanged.
class ScreenPrivacy extends StatefulWidget {
  const ScreenPrivacy({required this.child, super.key});

  final Widget child;

  @override
  State<ScreenPrivacy> createState() => _ScreenPrivacyState();
}

class _ScreenPrivacyState extends State<ScreenPrivacy> {
  static const MethodChannel _channel = MethodChannel('app.trinex/privacy');
  static int _activeLeases = 0;
  static Future<void> _channelQueue = Future<void>.value();

  static Future<void> _enqueuePrivacyState(bool blocked) {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return Future<void>.value();
    }

    _channelQueue = _channelQueue.then((_) async {
      try {
        await _channel.invokeMethod<void>(
          'setCaptureBlocked',
          <String, Object>{'blocked': blocked},
        );
      } on MissingPluginException {
        // A missing native handler must never prevent access to the screen.
      } on PlatformException {
        // Screenshot protection is best-effort and Android-only.
      }
    });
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
    unawaited(_acquire());
  }

  @override
  void dispose() {
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
