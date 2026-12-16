import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Prevents Android screenshots/recording only while the supplied condition is
/// active. Password screens enable it when a password is explicitly revealed.
/// Independent leases keep nested sensitive routes from releasing protection
/// while another sensitive route is still visible.
class ScreenPrivacy extends StatefulWidget {
  const ScreenPrivacy({required this.child, this.enabled = true, super.key});

  final Widget child;
  final bool enabled;

  @visibleForTesting
  static set debugIsAndroidOverride(bool? value) {
    _ScreenPrivacyState.debugIsAndroidOverride = value;
  }

  @visibleForTesting
  static Future<void> debugWaitForPendingOperations() =>
      _ScreenPrivacyState.debugWaitForPendingOperations();

  @visibleForTesting
  static Future<void> debugResetForTesting() =>
      _ScreenPrivacyState.debugResetForTesting();

  @override
  State<ScreenPrivacy> createState() => _ScreenPrivacyState();
}

class _ScreenPrivacyState extends State<ScreenPrivacy> {
  static const MethodChannel _channel = MethodChannel('app.trinex/privacy');
  static final Set<Object> _activeLeases = <Object>{};
  static Future<void> _channelQueue = Future<void>.value();
  static bool? _lastRequestedBlocked;

  // Tests use this override instead of mutating Flutter's global
  // debugDefaultTargetPlatformOverride, which violates widget-test invariants.
  @visibleForTesting
  static bool? debugIsAndroidOverride;

  @visibleForTesting
  static Future<void> debugWaitForPendingOperations() => _channelQueue;

  @visibleForTesting
  static Future<void> debugResetForTesting() async {
    await _channelQueue;
    _activeLeases.clear();
    _lastRequestedBlocked = null;
    _channelQueue = Future<void>.value();
    debugIsAndroidOverride = null;
  }

  static bool get _isAndroid =>
      debugIsAndroidOverride ?? defaultTargetPlatform == TargetPlatform.android;

  final Object _leaseToken = Object();
  bool _holdingLease = false;

  static Future<void> _enqueuePrivacyState(bool blocked) {
    if (!_isAndroid) {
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

    // Keep native transitions ordered, while recovering from any failed
    // previous operation so a failed request cannot block future requests.
    _channelQueue = _channelQueue.then<void>(
      (_) => sendState(),
      onError: (Object _, StackTrace __) => sendState(),
    );
    return _channelQueue;
  }

  static Future<void> _synchronizeNativeState() {
    // Do not cache a requested state on platforms where there is no native
    // implementation. This also keeps tests and platform transitions from
    // suppressing the first real Android update.
    if (!_isAndroid) return _channelQueue;

    final blocked = _activeLeases.isNotEmpty;
    if (_lastRequestedBlocked == blocked) {
      return _channelQueue;
    }

    // Record the desired state before queueing. Additional overlapping leases
    // must not issue duplicate calls; only transitions between zero and one
    // active leases change the Android window flag.
    _lastRequestedBlocked = blocked;
    return _enqueuePrivacyState(blocked);
  }

  void _syncLease(bool shouldHold) {
    if (shouldHold == _holdingLease) return;

    _holdingLease = shouldHold;
    if (shouldHold) {
      _activeLeases.add(_leaseToken);
    } else {
      _activeLeases.remove(_leaseToken);
    }
    unawaited(_synchronizeNativeState());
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
