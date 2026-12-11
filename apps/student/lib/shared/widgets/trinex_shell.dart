import 'dart:async';
import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data' show ByteData;
import 'dart:ui' show ImageByteFormat;

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;

import '../../core/localization/app_localizations.dart';
import '../../core/theme/design_tokens.dart';
import '../../features/eino/eino_face.dart';
import '../../features/eino/eino_orb.dart' show EinoMotionSession;
import 'eino_navigation_scope.dart';
import 'eino_route_transition.dart';
import '../../core/di/app_dependencies.dart';
import '../../core/storage/app_preferences.dart';
import '../utils/navigation_visibility_policy.dart';
import '../../features/onboarding/guided_tour_overlay.dart';
import '../../core/notifications/push_notification_service.dart';
import 'offline_banner.dart';
import '../../data/models/notification_item.dart';

class TrinexShell extends StatefulWidget {
  const TrinexShell({
    required this.location,
    required this.child,
    super.key,
  });

  final String location;
  final Widget child;

  @override
  State<TrinexShell> createState() => _TrinexShellState();
}

class _TrinexShellState extends State<TrinexShell>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  )..repeat();
  final GlobalKey _einoButtonKey = GlobalKey();
  final GlobalKey _screenCaptureKey = GlobalKey();
  bool _einoTransitionRunning = false;
  bool _einoRouteActive = false;
  bool _reduceMotion = false;
  double _einoMotionBoost = 0;
  Timer? _einoMotionTimer;
  Timer? _einoAutoHideTimer;
  Timer? _pulseIdleTimer;

  bool _einoVisible = false;
  int _unreadNotifications = 0;
  StreamSubscription<void>? _notificationSubscription;
  StreamSubscription<AccelerometerEvent>? _shakeSubscription;
  DateTime _lastShakeAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _feedbackOpening = false;
  int? _guidedTourStep;
  bool _guidedTourActionRunning = false;
  bool _guidedTourCheckRunning = false;
  bool _guidedTourCheckRequested = false;
  double _navigationHideProgress = 0;
  static const double _navigationHeight = 86;
  int _shakePeakCount = 0;
  DateTime _lastShakePeakAt = DateTime.fromMillisecondsSinceEpoch(0);
  double _gravityX = 0, _gravityY = 0, _gravityZ = 0;
  bool _gravityInitialized = false;
  double _edgeDragDistance = 0;
  double _edgeDragVerticalDistance = 0;

  bool get _readingMode =>
      widget.location == '/media/detail' ||
      widget.location.startsWith('/materials/subject/') ||
      EinoImmersiveSurfaces.activeCount.value > 0;

  bool get _einoRouteDisallowsFloating =>
      widget.location.startsWith('/student') ||
      widget.location.startsWith('/eino');

  bool get _hideFloatingEino =>
      _einoRouteDisallowsFloating || _readingMode;

  void _schedulePulseIdle() {
    _pulseIdleTimer?.cancel();
    // Reduced-motion devices keep the assistant's subtle life-like presence,
    // but with a slower cycle instead of removing motion altogether.
    _pulse.duration = _reduceMotion
        ? const Duration(seconds: 7)
        : const Duration(seconds: 3);
    _pulse.repeat();
    if (_reduceMotion) return;
    _pulseIdleTimer = Timer(const Duration(seconds: 30), () {
      if (mounted) _pulse.stop(canceled: false);
    });
  }

  Rect? _measureSourceRect({
    required RenderObject? overlayObject,
    RenderObject? sourceObject,
  }) {
    if (sourceObject is! RenderBox ||
        overlayObject is! RenderBox ||
        !sourceObject.attached ||
        !overlayObject.attached ||
        !sourceObject.hasSize ||
        !overlayObject.hasSize) {
      return null;
    }
    final globalOrigin = sourceObject.localToGlobal(Offset.zero);
    final localOrigin = overlayObject.globalToLocal(globalOrigin);
    final rect = localOrigin & sourceObject.size;
    if (rect.width <= 0 || rect.height <= 0) return null;
    return rect;
  }

  Size? _rootOverlaySize(RenderObject? overlayObject) {
    if (overlayObject is! RenderBox ||
        !overlayObject.attached ||
        !overlayObject.hasSize) {
      return null;
    }
    return overlayObject.size;
  }

  String _einoSourceForCurrentPage() {
    final path = widget.location;
    if (path.startsWith('/materials') || path.startsWith('/downloads')) {
      return 'materials';
    }
    if (path.startsWith('/schedule')) return 'schedule';
    if (path.startsWith('/progress')) return 'progress';
    if (path.startsWith('/xp')) return 'xp';
    if (path.startsWith('/student')) return 'student';
    return 'home';
  }

  void _playEinoMotion({required bool returning}) {
    if (!mounted) return;
    _einoMotionTimer?.cancel();
    setState(() => _einoMotionBoost = _reduceMotion
        ? 0.18
        : (returning ? 1.0 : 0.86));
    _einoMotionTimer = Timer(
      Duration(milliseconds: _reduceMotion ? 620 : (returning ? 1450 : 1150)),
      () {
        if (!mounted) return;
        setState(() => _einoMotionBoost = 0);
      },
    );
  }

  void _playPendingEinoReturn() {
    // The chat page can finish its reverse transition after the shell's
    // location has already changed. Only restore the launcher off the chat route.
    if (!mounted || widget.location.startsWith('/eino')) return;
    if (!EinoMotionSession.consumeReturnAnimation()) return;
    _playEinoMotion(returning: true);
  }

  void _handleImmersiveSurfaceChange() {
    if (!mounted) return;
    final shouldHide = EinoImmersiveSurfaces.activeCount.value > 0;
    if (shouldHide && _einoVisible) {
      _einoAutoHideTimer?.cancel();
      setState(() => _einoVisible = false);
    } else if (!shouldHide && !_hideFloatingEino &&
        MediaQuery.viewInsetsOf(context).bottom == 0) {
      setState(() => _einoVisible = true);
    }
  }

  void _hideEinoFromEdge() {
    _einoAutoHideTimer?.cancel();
    _einoAutoHideTimer = null;
    if (!mounted || !_readingMode || !_einoVisible || _einoRouteActive) return;
    setState(() => _einoVisible = false);
  }

  void _restoreEinoFromEdge() {
    if (!mounted || !_readingMode || _einoRouteDisallowsFloating || _einoRouteActive) return;
    _einoAutoHideTimer?.cancel();
    setState(() => _einoVisible = true);
    _schedulePulseIdle();
    // Keep the reading canvas clear unless the student is actively using Eino.
    // A restored orb stays available for eight seconds, then slides back to
    // its edge handle. Tapping anywhere outside it hides it immediately.
    _einoAutoHideTimer = Timer(const Duration(seconds: 8), _hideEinoFromEdge);
  }

  void _handleEinoTapOutside(PointerDownEvent event) {
    if (_readingMode && _einoVisible && !_einoRouteActive &&
        !_einoTransitionRunning) {
      _hideEinoFromEdge();
    }
  }

  void _handleEinoMotionSessionChange() {
    if (!mounted || widget.location.startsWith('/eino')) return;
    _playPendingEinoReturn();
  }

  Future<void> _openEinoWithTransition({
    BuildContext? sourceContext,
    String? source,
  }) async {
    if (_einoTransitionRunning || !mounted) return;
    final router = GoRouter.of(context);
    final hasExplicitSource = sourceContext != null;
    final sourceRenderObject = sourceContext != null && sourceContext.mounted
        ? sourceContext.findRenderObject()
        : _einoButtonKey.currentContext?.findRenderObject();
    RenderObject? overlayRenderObject;
    try {
      overlayRenderObject =
          Overlay.of(context, rootOverlay: true).context.findRenderObject();
    } catch (_) {
      // The transition falls back to a centered reveal if no root overlay exists.
    }
    _einoTransitionRunning = true;
    _einoAutoHideTimer?.cancel();
    _pulseIdleTimer?.cancel();
    _pulse.stop(canceled: false);

    // Let Eino visibly wake on tap before the chat session suspends its idle loop.
    if (!_reduceMotion) {
      _playEinoMotion(returning: false);
      EinoMotionSession.markChatWaking();
      await Future<void>.delayed(const Duration(milliseconds: 180));
    }
    if (!mounted) {
      _einoTransitionRunning = false;
      return;
    }
    EinoMotionSession.markChatOpened();

    final wasVisible = _einoVisible;
    var routeOpened = false;
    try {
      // RenderObjects are captured before the async gap. They may detach
      // during the wake animation, so both helpers verify attachment first.
      final sourceRect = _measureSourceRect(
        overlayObject: overlayRenderObject,
        sourceObject: sourceRenderObject,
      );
      final overlaySize = _rootOverlaySize(overlayRenderObject);

      final transitionOrigin = overlaySize == null
          ? null
          : sourceRect?.center ?? overlaySize.center(Offset.zero);
      final sourceName = source ?? _einoSourceForCurrentPage();
      final exitAnimation = _reduceMotion
          ? null
          : EinoRouteTransitionSignal.prepareForExit();
      if (mounted) {
        setState(() {
          _einoRouteActive = true;
          // Keep the floating face under the reveal when it is the launch
          // anchor. A home-card launch hides the unrelated floating face.
          _einoVisible = !hasExplicitSource && wasVisible;
        });
      }

      await router.push<void>(
        '/eino?from=$sourceName&animated=${_reduceMotion ? 0 : 1}',
        extra: transitionOrigin == null
            ? null
            : <String, double>{
                'x': transitionOrigin.dx,
                'y': transitionOrigin.dy,
              },
      );
      routeOpened = true;
      if (exitAnimation != null) {
        await exitAnimation.timeout(
          const Duration(seconds: 2),
          onTimeout: EinoRouteTransitionSignal.completeExit,
        );
      }
    } catch (error, stackTrace) {
      EinoMotionSession.markChatClosed(cueReturn: false);
      debugPrint('Eino route transition failed: $error\n$stackTrace');
    } finally {
      if (mounted) {
        setState(() {
          _einoRouteActive = false;
          _einoVisible = wasVisible && !_hideFloatingEino;
        });
        _schedulePulseIdle();
      }
      _einoTransitionRunning = false;
      if (!routeOpened) EinoRouteTransitionSignal.completeExit();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (keyboardVisible && _navigationHideProgress != 0) {
      _navigationHideProgress = 0;
    }
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    _schedulePulseIdle();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    EinoMotionSession.changes.addListener(_handleEinoMotionSessionChange);
    EinoImmersiveSurfaces.activeCount.addListener(_handleImmersiveSurfaceChange);
    guidedTourReplaySignal.addListener(_handleGuidedTourReplayRequest);
    _startShakeDetection();
    _notificationSubscription = PushNotificationService.instance.notificationArrived.listen((_) => _handleNotificationArrived());
    _einoVisible = !_readingMode && !_hideFloatingEino;
    FocusManager.instance.addListener(_handleFocusChange);
    _refreshUnreadNotifications();
    _schedulePulseIdle();
    _checkPendingGuidedTour();
  }

  void _handleGuidedTourReplayRequest() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_checkPendingGuidedTour());
    });
  }

  Future<void> _checkPendingGuidedTour() async {
    if (_guidedTourCheckRunning || _guidedTourStep != null) {
      _guidedTourCheckRequested = true;
      return;
    }
    _guidedTourCheckRunning = true;
    _guidedTourCheckRequested = false;
    try {
      final authStorage = AppDependencies.instance.authStorage;
      final profile = await authStorage.profile;
      final studentNumber = ((profile?['studentNumber'] ?? await authStorage.studentNumber) ?? '').toString().trim();
      if (studentNumber.isEmpty) return; // Guests never see the guided tour.
      final preferences = AppPreferences();
      await preferences.init();
      if (!preferences.guidedTourPending) return;

      // Wait for the real home content to render before placing the spotlight.
      var targetReady = false;
      for (var attempt = 0; attempt < 100; attempt++) {
        if (!mounted) return;
        final targetContext = guidedTourHomeNavKey.currentContext;
        final targetObject = targetContext?.findRenderObject();
        if (targetObject is RenderBox && targetObject.hasSize) {
          targetReady = true;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      if (!mounted) return;
      if (widget.location != '/home' || !targetReady) {
        _guidedTourCheckRequested = widget.location != '/home' || !targetReady;
        return;
      }
      setState(() => _guidedTourStep = 0);
    } catch (error, stackTrace) {
      debugPrint('Could not initialize guided tour: $error\n$stackTrace');
    } finally {
      _guidedTourCheckRunning = false;
      if (mounted && _guidedTourCheckRequested && widget.location == '/home' && _guidedTourStep == null) {
        _guidedTourCheckRequested = false;
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) unawaited(_checkPendingGuidedTour()); });
      }
    }
  }

  Future<void> _onGuidedTourTargetTap() async {
    if (_guidedTourActionRunning || _guidedTourStep == null || !mounted) return;
    _guidedTourActionRunning = true;
    final step = _guidedTourStep!;
    try {
      switch (step) {
        case 0:
          // The highlighted destination is the real Home navigation item.
          context.go('/home');
          setState(() => _guidedTourStep = 1);
          break;
        case 1:
          // Perform the same action as the highlighted schedule card.
          context.push('/schedule');
          setState(() => _guidedTourStep = 2);
          break;
        case 2:
          context.go('/materials');
          setState(() => _guidedTourStep = 3);
          break;
        case 3:
          context.go('/media');
          setState(() => _guidedTourStep = 4);
          break;
        case 4:
          context.go('/more');
          setState(() => _guidedTourStep = 5);
          break;
        case 5:
        case 6:
        case 7:
        case 8:
        case 9:
          // These five steps spotlight service entry points on the More page.
          // The student can explore them later without forcing route changes.
          setState(() => _guidedTourStep = step + 1);
          break;
        case 10:
          await _completeGuidedTour();
          if (mounted) await _openEinoWithTransition();
          break;
      }
    } finally {
      _guidedTourActionRunning = false;
    }
  }

  Future<void> _skipGuidedTour() async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.t('guidedTourSkipTitle')),
        content: Text(l10n.t('guidedTourSkipMessage')),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(l10n.t('guidedTourKeepGoing'))),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text(l10n.t('guidedTourConfirmSkip'))),
        ],
      ),
    );
    if (confirmed == true) await _completeGuidedTour();
  }

  Future<void> _completeGuidedTour() async {
    try {
      final studentNumber = (await AppDependencies.instance.authStorage.studentNumber)?.trim() ?? '';
      if (studentNumber.isNotEmpty) {
        final preferences = AppPreferences();
        await preferences.init();
        await preferences.completeGuidedTour();
      }
    } catch (error, stackTrace) {
      // Never block app access if local preference storage is unavailable.
      debugPrint('Could not persist guided-tour completion: $error\n$stackTrace');
    } finally {
      if (mounted) setState(() => _guidedTourStep = null);
    }
  }

  @override
  void didUpdateWidget(covariant TrinexShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location.startsWith('/eino') && !widget.location.startsWith('/eino')) {
      _playPendingEinoReturn();
    }
    if (oldWidget.location != widget.location) {
      _navigationHideProgress = 0;
      _einoAutoHideTimer?.cancel();
    }
    if (oldWidget.location != widget.location && widget.location == '/home' && _guidedTourStep == null) {
      // Registration may finish while the shell already exists; always retry
      // after the home route has completed its first layout.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_checkPendingGuidedTour());
      });
    }
    if ((oldWidget.location.startsWith('/notifications') && !widget.location.startsWith('/notifications')) ||
        (oldWidget.location.startsWith('/login') && widget.location.startsWith('/home'))) {
      _refreshUnreadNotifications();
    }
    if (oldWidget.location != widget.location && _readingMode) {
      _einoVisible = false;
    } else if (oldWidget.location != widget.location && !_readingMode) {
      _einoVisible = !_hideFloatingEino;
    }
  }

  void _handleFocusChange() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    final isEditing =
        focusContext?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (!mounted) return;
    if (isEditing && _einoVisible) {
      setState(() => _einoVisible = false);
    } else if (!isEditing && !_einoVisible && !_readingMode && !_hideFloatingEino) {
      setState(() => _einoVisible = true);
    }
  }

  void _handleNotificationArrived() {
    if (!mounted) return;
    setState(() => _unreadNotifications += 1);
  }

  Future<void> _refreshUnreadNotifications() async {
    try {
      final items = await AppDependencies.instance.notifications.list();
      if (!mounted) return;
      setState(() => _unreadNotifications = items.where((NotificationItem item) => !item.isRead).length);
    } catch (_) {
      // Signed-out visitors see no badge; failures do not trigger repeated requests.
      if (mounted) setState(() => _unreadNotifications = 0);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startShakeDetection();
      if (!_einoTransitionRunning) _schedulePulseIdle();
    } else {
      _stopShakeDetection();
      _pulseIdleTimer?.cancel();
      _pulse.stop(canceled: false);
    }
  }

  void _startShakeDetection() {
    if (_shakeSubscription != null) return;
    _shakeSubscription = accelerometerEventStream(
      samplingPeriod: const Duration(milliseconds: 90),
    ).listen(
      _handleAccelerometerEvent,
      onError: (_) => _stopShakeDetection(),
      cancelOnError: true,
    );
  }

  void _stopShakeDetection() {
    final subscription = _shakeSubscription;
    _shakeSubscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
  }

  void _handleAccelerometerEvent(AccelerometerEvent event) {
    if (!mounted || _feedbackOpening) return;
    if (!_gravityInitialized) {
      _gravityX = event.x;
      _gravityY = event.y;
      _gravityZ = event.z;
      _gravityInitialized = true;
      return;
    }
    // Remove the slowly changing gravity vector first; raw accelerometer
    // magnitude misses useful shakes depending on device orientation.
    const gravitySmoothing = 0.82;
    _gravityX = gravitySmoothing * _gravityX + (1 - gravitySmoothing) * event.x;
    _gravityY = gravitySmoothing * _gravityY + (1 - gravitySmoothing) * event.y;
    _gravityZ = gravitySmoothing * _gravityZ + (1 - gravitySmoothing) * event.z;
    final linearMagnitude = math.sqrt(
      math.pow(event.x - _gravityX, 2) +
      math.pow(event.y - _gravityY, 2) +
      math.pow(event.z - _gravityZ, 2),
    );
    // Require two clearly intentional acceleration peaks; small hand motion,
    // desk bumps and a single tap do not open the report composer.
    if (linearMagnitude < 10.8) return;
    final now = DateTime.now();
    if (now.difference(_lastShakeAt) < const Duration(seconds: 3)) return;
    if (now.difference(_lastShakePeakAt) > const Duration(milliseconds: 900)) {
      _shakePeakCount = 0;
    }
    if (now.difference(_lastShakePeakAt) < const Duration(milliseconds: 110)) {
      return;
    }
    _lastShakePeakAt = now;
    _shakePeakCount++;
    if (_shakePeakCount < 2) return;
    _shakePeakCount = 0;
    _lastShakeAt = now;
    _feedbackOpening = true;
    unawaited(_openFeedbackFromShake());
  }

  Future<String?> _captureCurrentScreen() async {
    try {
      await WidgetsBinding.instance.endOfFrame;
      final object = _screenCaptureKey.currentContext?.findRenderObject();
      if (object is! RenderRepaintBoundary || !object.attached || !object.hasSize) {
        return null;
      }
      // Flutter's ui.Image encoder supports PNG (not JPEG). Render at a
      // reduced pixel ratio and retry smaller sizes to stay below the report
      // attachment budget while keeping the relevant UI readable.
      ByteData? encoded;
      for (final pixelRatio in const <double>[0.72, 0.58, 0.46, 0.36]) {
        final image = await object.toImage(pixelRatio: pixelRatio);
        try {
          encoded = await image.toByteData(format: ImageByteFormat.png);
        } finally {
          image.dispose();
        }
        if (encoded != null && encoded.lengthInBytes <= 850 * 1024) break;
      }
      if (encoded == null || encoded.lengthInBytes > 850 * 1024) return null;
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/trinex-feedback-${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(encoded.buffer.asUint8List(), flush: true);
      return file.path;
    } catch (error, stackTrace) {
      debugPrint('Could not capture shake feedback screenshot: $error\n$stackTrace');
      return null;
    }
  }

  Future<void> _openFeedbackFromShake() async {
    try {
      final screenshotPath = await _captureCurrentScreen();
      if (!mounted) return;
      await context.push<void>(
        '/feedback',
        extra: <String, Object?>{
          'openedByShake': true,
          'initialCategory': 'bug',
          'attachmentPath': ?screenshotPath,
        },
      );
    } catch (error, stackTrace) {
      debugPrint('Could not open shake feedback form: $error\n$stackTrace');
    } finally {
      _feedbackOpening = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    EinoMotionSession.changes.removeListener(_handleEinoMotionSessionChange);
    EinoImmersiveSurfaces.activeCount.removeListener(_handleImmersiveSurfaceChange);
    guidedTourReplaySignal.removeListener(_handleGuidedTourReplayRequest);
    _einoMotionTimer?.cancel();
    _einoAutoHideTimer?.cancel();
    _stopShakeDetection();
    _notificationSubscription?.cancel();
    FocusManager.instance.removeListener(_handleFocusChange);
    _pulseIdleTimer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical ||
        notification is! ScrollUpdateNotification ||
        !supportsAutoHideNavigation(widget.location)) {
      return false;
    }

    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (keyboardVisible) return false;
    final delta = notification.scrollDelta ?? 0;
    if (delta > 0 && notification.metrics.pixels <= 0) return false;
    final next = navigationHideProgressAfterScroll(
      currentProgress: _navigationHideProgress,
      scrollDelta: delta,
      location: widget.location,
      keyboardVisible: keyboardVisible,
      distanceToHide: _navigationHeight,
    );
    if ((next - _navigationHideProgress).abs() > 0.0001 && mounted) {
      setState(() => _navigationHideProgress = next);
    }
    return false;
  }

  int get index {
    if (widget.location.startsWith('/more')) return 0;
    if (widget.location.startsWith('/media')) return 1;
    if (widget.location.startsWith('/materials')) return 2;
    if (widget.location.startsWith('/home')) return 3;
    return -1;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            key: _screenCaptureKey,
            child: SafeArea(
            bottom: false,
            child: Column(
          children: [
            _TopHeader(unreadNotifications: _unreadNotifications),
            Expanded(
              child: Stack(
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final maxWidth = constraints.maxWidth >= DesignTokens.wideWidth
                          ? DesignTokens.shellMaxWidth
                          : constraints.maxWidth;
                      return Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: maxWidth),
                          child: NotificationListener<ScrollNotification>(
                            onNotification: _handleScrollNotification,
                            child: EinoNavigationScope(
                              onOpen: ({
                                BuildContext? sourceContext,
                                required String source,
                              }) =>
                                  _openEinoWithTransition(
                                sourceContext: sourceContext,
                                source: source,
                              ),
                              child: widget.child,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  AnimatedPositionedDirectional(
                    duration: const Duration(milliseconds: 380),
                    curve: Curves.easeInOutCubic,
                    end: _einoVisible ? 16 : -88,
                    bottom: 18,
                    child: KeyedSubtree(
                      key: guidedTourEinoKey,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeInOut,
                        opacity: _einoVisible && !_einoRouteActive ? 1 : 0,
                        child: IgnorePointer(
                          ignoring: !_einoVisible || _einoRouteActive,
                          child: TapRegion(
                            onTapOutside: _handleEinoTapOutside,
                            child: SizedBox(
                              // Keep a real RenderBox anchor for the page reveal.
                              key: _einoButtonKey,
                              width: 76,
                              height: 76,
                              child: EinoFloatingButton(
                                animation: _pulse,
                                motionBoost: _einoMotionBoost,
                                onTap: _openEinoWithTransition,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // In focused reading screens, Eino leaves the canvas but
                  // leaves a slim handle exactly at the edge where its orb
                  // normally rests. The wider gesture target tolerates Android
                  // edge-navigation gestures without requiring a precise swipe.
                  if (_readingMode && !_einoVisible)
                    PositionedDirectional(
                      // Keep a small inset so Android's system edge-back
                      // gesture has priority while the handle stays reachable.
                      end: 12,
                      bottom: 18,
                      width: 58,
                      height: 86,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _restoreEinoFromEdge,
                        onPanStart: (_) {
                          _edgeDragDistance = 0;
                          _edgeDragVerticalDistance = 0;
                        },
                        onPanUpdate: (details) {
                          _edgeDragDistance += details.delta.dx;
                          _edgeDragVerticalDistance += details.delta.dy;
                        },
                        onPanEnd: (_) {
                          final rtl = Directionality.of(context) == TextDirection.rtl;
                          final movedInward = rtl ? _edgeDragDistance > 20 : _edgeDragDistance < -20;
                          final mostlyHorizontal = _edgeDragDistance.abs() > _edgeDragVerticalDistance.abs() * .72;
                          _edgeDragDistance = 0;
                          _edgeDragVerticalDistance = 0;
                          if (movedInward && mostlyHorizontal && mounted) {
                            _restoreEinoFromEdge();
                          }
                        },
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 340),
                            curve: Curves.easeOutCubic,
                            width: 13,
                            height: 76,
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.primary.withValues(alpha: .70),
                              borderRadius: BorderRadius.circular(13),
                              boxShadow: [
                                BoxShadow(
                                  color: Theme.of(context).colorScheme.primary.withValues(alpha: .18),
                                  blurRadius: 10,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: _navigationHeight * (1 - _navigationHideProgress),
              child: ClipRect(
                child: Stack(
                  children: [
                    PositionedDirectional(
                      start: 0,
                      end: 0,
                      bottom: -_navigationHideProgress * _navigationHeight,
                      child: IgnorePointer(
                        ignoring: _navigationHideProgress >= 0.98,
                        child: Opacity(
                          opacity: 1 - _navigationHideProgress,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _MainNav(selected: index),
                              const SizedBox(height: 4),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
            ),
          ),
          ),
          if (_guidedTourStep != null)
            Positioned.fill(
              child: GuidedTourOverlay(
                stepIndex: _guidedTourStep!,
                onTargetTap: _onGuidedTourTargetTap,
                onSkip: _skipGuidedTour,
              ),
            ),
        ],
      ),
    );
  }
}

class _TopHeader extends StatelessWidget {
  const _TopHeader({required this.unreadNotifications});

  final int unreadNotifications;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      height: 68,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: .96),
        border: Border(
          bottom: BorderSide(color: context.colors.outlineVariant.withValues(alpha: .62)),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final compact = box.maxWidth < DesignTokens.compactWidth;
          final button = compact ? 44.0 : 52.0;
          final avatar = compact ? 38.0 : 46.0;
          final logo = compact ? 44.0 : 52.0;
          final brandWidth = compact ? 74.0 : 82.0;
          final indicatorMaxWidth = (box.maxWidth - logo - 9 - brandWidth - button - avatar - 6)
              .clamp(34.0, 136.0)
              .toDouble();
          final primary = context.colors.primary;

          // The header is intentionally LTR so its physical layout stays
          // consistent in the Arabic UI:
          // left  -> TRINEX + app icon (app icon opens Settings)
          // right -> notifications + connection status + profile
          return Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                // Left side: tappable application icon + brand name.
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(DesignTokens.radius12),
                    onTap: () => context.push('/settings'),
                    child: Tooltip(
                      message: l10n.t('settings'),
                      child: Container(
                        width: logo,
                        height: logo,
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: primary,
                          borderRadius: BorderRadius.circular(DesignTokens.radius14),
                          boxShadow: [
                            BoxShadow(
                              color: primary.withValues(alpha: .18),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Image.asset(
                          'assets/icons/trinex_icon.png',
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Text(
                  'TRINEX',
                  style: TextStyle(
                    fontSize: compact ? 18 : 20,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .3,
                  ),
                ),
                const Spacer(),
                // Right side: notifications + profile.
                _HeaderIcon(
                  icon: Icons.notifications_none_rounded,
                  size: button,
                  tooltip: l10n.t('notifications'),
                  badgeCount: unreadNotifications,
                  onTap: () => context.push('/notifications'),
                ),
                const SizedBox(width: 2),
                ConnectionStatusIndicator(maxWidth: indicatorMaxWidth),
                const SizedBox(width: 4),
                _Avatar(
                  size: avatar,
                  onTap: () => context.go('/student'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MainNav extends StatelessWidget {
  const _MainNav({required this.selected});

  final int selected;

  static const items = [
    ('navMore', Icons.grid_view_rounded, '/more'),
    ('navMedia', Icons.campaign_outlined, '/media'),
    ('navMaterials', Icons.menu_book_outlined, '/materials'),
    ('navHome', Icons.home_outlined, '/home'),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(DesignTokens.radius20),
          border: Border.all(color: context.colors.outlineVariant.withValues(alpha: .72)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? .16 : .06),
              blurRadius: 18,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: NavigationBar(
          selectedIndex: selected < 0 ? 0 : selected.clamp(0, items.length - 1),
          height: 68,
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          indicatorColor: context.colors.primaryContainer,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (i) => context.go(items[i].$3),
          destinations: [
            for (final item in items)
              NavigationDestination(
                icon: KeyedSubtree(
                  key: item.$3 == '/materials'
                      ? guidedTourMaterialsKey
                      : item.$3 == '/media'
                          ? guidedTourMediaKey
                          : item.$3 == '/more'
                              ? guidedTourMoreKey
                              : item.$3 == '/home'
                                  ? guidedTourHomeNavKey
                                  : null,
                  child: Icon(item.$2),
                ),
                selectedIcon: Icon(item.$2),
                label: l10n.t(item.$1),
              ),
          ],
        ),
      ),
    );
  }
}

class _HeaderIcon extends StatelessWidget {
  const _HeaderIcon({
    required this.icon,
    required this.tooltip,
    this.onTap,
    this.size = 48,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(DesignTokens.radius12),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(clipBehavior: Clip.none, children: [
              Center(child: Icon(icon, color: context.colors.onSurface, size: 29)),
              if (badgeCount > 0)
                Positioned(
                  top: 3,
                  left: 2,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                    child: Text(badgeCount > 99 ? '99+' : '$badgeCount', textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800)),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({this.size = 50, this.onTap});

  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Tooltip(
      message: l10n.t('profile'),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(size),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: context.colors.surfaceContainerHigh,
            border: Border.all(
              color: context.colors.outlineVariant,
              width: 1.2,
            ),
          ),
          child: Icon(
            Icons.account_circle_rounded,
            color: context.colors.primary,
            size: size * .84,
          ),
        ),
      ),
    );
  }
}

class EinoFloatingButton extends StatelessWidget {
  const EinoFloatingButton({
    required this.animation,
    required this.onTap,
    this.motionBoost = 0,
    super.key,
  });

  final Animation<double> animation;
  final VoidCallback onTap;
  final double motionBoost;

  @override
  Widget build(BuildContext context) {
    final primary = context.colors.primary;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final glow =
            .12 + (.10 * (0.5 + 0.5 * (animation.value * 2 - 1).abs()));
        return Semantics(
          button: true,
          label: 'Eino',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              splashColor: primary.withValues(alpha: .12),
              highlightColor: primary.withValues(alpha: .06),
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: primary.withValues(alpha: glow),
                      blurRadius: 12,
                    ),
                  ],
                ),
                child: EinoFace(
                  size: 76,
                  mood: motionBoost > 0.05 ? EinoMood.happy : EinoMood.calm,
                  motionBoost: motionBoost,
                  suspendWhileChatOpen: true,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
