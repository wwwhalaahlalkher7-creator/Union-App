import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data' show ByteData, Uint8List;
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_version.dart';
import '../core/app_icons/seasonal_app_icon_service.dart';
import '../core/analytics/usage_analytics.dart';
import '../core/di/app_dependencies.dart';
import '../core/localization/app_localizations.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/design_tokens.dart';
import '../core/storage/app_preferences.dart';
import '../core/update/update_service.dart';
import '../core/update/update_info.dart';
import '../core/startup_preloader.dart';
import '../core/notifications/push_notification_service.dart';
import '../data/repositories/material_background_download_service.dart';
import 'router.dart';

class TrinexApp extends StatefulWidget {
  const TrinexApp({
    super.key,
    this.enableStartupUpdateCheck = false,
    this.startupFutureOverride,
    this.initialLocationOverride,
  });

  final bool enableStartupUpdateCheck;
  final Future<void>? startupFutureOverride;
  final String? initialLocationOverride;

  @override
  State<TrinexApp> createState() => _TrinexAppState();
}

/// Backwards-compatible name for existing tests and integrations.
typedef LeoAssociationApp = TrinexApp;

class _TrinexAppState extends State<TrinexApp> with WidgetsBindingObserver {
  final AppPreferences _preferences = AppPreferences();
  ThemeMode _themeMode = ThemeMode.system;
  Locale? _locale;
  String _accentColorId = 'amber';
  late Future<void> _preferencesFuture;
  late final GoRouter _router;
  final GlobalKey _appScreenCaptureKey = GlobalKey();
  StreamSubscription<AccelerometerEvent>? _shakeSubscription;
  StreamSubscription<MaterialDownloadNotificationTap>? _materialDownloadTapSubscription;
  bool _feedbackOpening = false;
  bool _shakeReady = false;
  bool _gravityInitialized = false;
  double _gravityX = 0, _gravityY = 0, _gravityZ = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Non-blocking seasonal icon selection; launch must never depend on it.
    unawaited(SeasonalAppIconService.refreshForCurrentDate());
    _preferencesFuture = _bootstrap();
    _router = buildRouter(
      startupFuture: _preferencesFuture,
      onRetryStartup: _retryBootstrap,
      onboardingCompleted: () => _preferences.onboardingCompleted,
      resolveInitialDestination: _resolveInitialDestination,
      onThemeModeChanged: setThemeMode,
      onLocaleChanged: setLocale,
      onAccentColorChanged: setAccentColor,
      accentColorId: () => _accentColorId,
      themeMode: () => _themeMode,
      locale: () => _locale,
      initialLocation: widget.initialLocationOverride ?? '/splash',
    );
    _router.routeInformationProvider.addListener(_trackCurrentRoute);
    _materialDownloadTapSubscription = MaterialBackgroundDownloadService.instance.notificationTaps.listen(_handleMaterialDownloadNotificationTap);

    if (widget.enableStartupUpdateCheck) _checkForUpdate();
  }


  Future<void> _handleMaterialDownloadNotificationTap(MaterialDownloadNotificationTap tap) async {
    try {
      final profile = await AppDependencies.instance.authStorage.profile;
      final ownerKey = (profile?['studentId'] ?? profile?['studentNumber'] ?? 'guest').toString();
      if (MaterialBackgroundDownloadService.instance.ownerHashFor(ownerKey) != tap.ownerHash) return;
      await MaterialBackgroundDownloadService.instance.finalizeCompletedTask(tap: tap, ownerKey: ownerKey);
      _router.go('/downloads?materialId=${Uri.encodeComponent(tap.materialId)}');
    } catch (_) {
      // A notification from a previous signed-in account must never cross account boundaries.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_shakeReady) _startShakeDetection();
      // Re-check on resume to catch date changes while the process was paused.
      unawaited(SeasonalAppIconService.refreshForCurrentDate());
    } else {
      _stopShakeDetection();
      if (state == AppLifecycleState.paused) {
        unawaited(SeasonalAppIconService.applyPendingChange());
      }
    }
  }

  void _startShakeDetection() {
    if (!_shakeReady || _shakeSubscription != null) return;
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
    if (subscription != null) unawaited(subscription.cancel());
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
    const gravitySmoothing = 0.82;
    _gravityX = gravitySmoothing * _gravityX + (1 - gravitySmoothing) * event.x;
    _gravityY = gravitySmoothing * _gravityY + (1 - gravitySmoothing) * event.y;
    _gravityZ = gravitySmoothing * _gravityZ + (1 - gravitySmoothing) * event.z;
    final linearMagnitude = math.sqrt(
      math.pow(event.x - _gravityX, 2) +
      math.pow(event.y - _gravityY, 2) +
      math.pow(event.z - _gravityZ, 2),
    );
    // No route gate, debounce window, or cooldown: one strong shake is enough.
    if (linearMagnitude < 20.0) return;
    _feedbackOpening = true;
    unawaited(_openFeedbackFromShake());
  }

  Future<Uint8List?> _captureCurrentScreen() async {
    try {
      await WidgetsBinding.instance.endOfFrame;
      final object = _appScreenCaptureKey.currentContext?.findRenderObject();
      if (object is! RenderRepaintBoundary || !object.attached || !object.hasSize) return null;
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
      // Keep the one-shot screenshot in memory. The feedback form already
      // serializes these bytes for upload, so an app-private file copy is not
      // needed and could remain on the device after an interrupted session.
      return Uint8List.fromList(
        encoded.buffer.asUint8List(encoded.offsetInBytes, encoded.lengthInBytes),
      );
    } catch (error, stackTrace) {
      debugPrint('Could not capture shake feedback screenshot: $error\n$stackTrace');
      return null;
    }
  }

  Future<void> _openFeedbackFromShake() async {
    try {
      final screenshotBytes = await _captureCurrentScreen();
      if (!mounted) return;
      await _router.push<void>(
        '/feedback',
        extra: <String, Object?>{
          'openedByShake': true,
          'initialCategory': 'bug',
          'attachmentBytes': ?screenshotBytes,
        },
      );
    } catch (error, stackTrace) {
      debugPrint('Could not open shake feedback form: $error\n$stackTrace');
    } finally {
      _feedbackOpening = false;
    }
  }


  void _trackCurrentRoute() {
    final path = _router.routeInformationProvider.value.uri.path;
    unawaited(_preferencesFuture.then((_) async {
      await UsageAnalytics.trackRoute(path);
    }).catchError((_) {}));
  }

  Future<void> _retryBootstrap() async {
    // A failed initialization may have assigned some late fields before the
    // failure. Dispose/reset the container so retry starts from a clean state.
    AppDependencies.instance.dispose();
    final retry = _bootstrap();
    _preferencesFuture = retry;
    await retry;
  }

  Future<void> _bootstrap() async {
    // Run startup stages separately so a device-only failure can be traced to
    // the exact plugin/service instead of being hidden by Future.wait.
    await _runStartupStage('preferences', _loadPreferences);
    // Remove the bounded disk cache created by older app versions. New image
    // loads are memory-only, so this is a one-time, non-blocking cleanup.
    unawaited(_cleanupLegacyImageDiskCache());

    // Tests may inject an additional startup gate; preferences must still be
    // initialized because the splash uses the configured onboarding state.
    await _runStartupStage(
      'startup override',
      () => widget.startupFutureOverride ?? Future<void>.value(),
    );

    await _runStartupStage(
      'dependency container / secure storage',
      AppDependencies.instance.initialize,
    );
    // Keep shake-to-report active across every router destination, not only
    // while the student happens to be inside the main ShellRoute.
    _shakeReady = true;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _startShakeDetection();
    }

    unawaited(
      StartupPreloader(AppDependencies.instance.apiClient)
          .warmPublicCache()
          .catchError((Object error, StackTrace stackTrace) {
        debugPrint('TRINEX non-blocking public cache warmup failed: $error\n$stackTrace');
      }),
    );
    // FCM permission is requested at first launch; absent Firebase config never blocks app startup.
    unawaited(
      PushNotificationService.instance.initializeForCurrentSession().catchError(
        (Object error, StackTrace stackTrace) {
          debugPrint('TRINEX non-blocking notification initialization failed: $error\n$stackTrace');
        },
      ),
    );
  }

  Future<void> _runStartupStage(
    String stage,
    Future<void> Function() operation,
  ) async {
    final stopwatch = Stopwatch()..start();
    debugPrint('TRINEX startup stage started: $stage');
    try {
      // Never leave the splash screen waiting forever if a native plugin call
      // fails to answer. A timeout exposes a recoverable error and preserves
      // the stage name in logcat for diagnosis.
      await operation().timeout(
        const Duration(seconds: 15),
        onTimeout: () => throw TimeoutException(
          'Startup stage "$stage" did not finish within 15 seconds.',
        ),
      );
      debugPrint(
        'TRINEX startup stage completed: $stage '
        '(${stopwatch.elapsedMilliseconds} ms)',
      );
    } catch (error, stackTrace) {
      debugPrint(
        'TRINEX startup stage FAILED: $stage '
        '(${stopwatch.elapsedMilliseconds} ms)\n$error\n$stackTrace',
      );
      rethrow;
    } finally {
      stopwatch.stop();
    }
  }

  Future<void> _loadPreferences() async {
    await _preferences.init();
    // Detect the device theme once on the first run, then persist an explicit
    // light/dark choice so later OS theme changes do not move the app.
    if (!_preferences.hasThemeModePreference ||
        _preferences.themeMode == ThemeMode.system) {
      final systemBrightness = WidgetsBinding.instance.platformDispatcher.platformBrightness;
      await _preferences.setThemeMode(
        systemBrightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      );
    }
    if (!mounted) return;
    setState(() {
      _themeMode = _preferences.themeMode;
      _locale = _preferences.locale;
      _accentColorId = _preferences.accentColorId;
    });
  }


  Future<void> _cleanupLegacyImageDiskCache() async {
    if (kIsWeb || _preferences.legacyImageDiskCacheCleared) return;
    try {
      final temporaryDirectory = await getTemporaryDirectory();
      final legacyCache = Directory(
        '${temporaryDirectory.path}${Platform.pathSeparator}trinexStudentImages',
      );
      if (await legacyCache.exists()) {
        await legacyCache.delete(recursive: true);
      }
      await _preferences.markLegacyImageDiskCacheCleared();
      debugPrint('TRINEX legacy image disk cache cleanup completed.');
    } catch (error, stackTrace) {
      // A cache cleanup failure must never block startup; the next launch
      // retries because the completion flag is written only after success.
      debugPrint('TRINEX legacy image cache cleanup deferred: $error\n$stackTrace');
    }
  }

  Future<void> _checkForUpdate() async {
    try {
      await _preferencesFuture;
    } catch (_) {
      // Startup recovery UI handles the initialization failure. Do not create
      // an unhandled asynchronous error from the optional update check.
      return;
    }
    final service = UpdateService(AppDependencies.instance.apiClient);
    final info = await service.check();
    if (!mounted || info == null) return;
    if (!service.isForceRequired(info) && !service.isOptional(info)) return;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    await _showUpdateDialog(info, force: service.isForceRequired(info));
  }

  Future<void> _showUpdateDialog(UpdateInfo info, {required bool force}) async {
    final l10n = AppLocalizations.of(context);
    final title = force ? l10n.t('updateRequired') : l10n.t('updateAvailable');
    await showDialog<void>(
      context: context,
      barrierDismissible: !force,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.t('installedVersion', {'version': AppVersion.full})),
              const SizedBox(height: 4),
              Text(l10n.t('availableVersion', {'version': info.currentVersion})),
              if (force) ...[
                const SizedBox(height: 12),
                Text(l10n.t('forceUpdateMessage')),
              ],
              if ((info.releaseNotes ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(info.releaseNotes!),
              ],
            ],
          ),
        ),
        actions: [
          if (!force) TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(l10n.t('later'))),
          FilledButton.icon(
            onPressed: info.updateUrl == null || info.updateUrl!.trim().isEmpty ? null : () async {
              final uri = Uri.tryParse(info.updateUrl!);
              if (uri == null) return;
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            },
            icon: const Icon(Icons.system_update_rounded),
            label: Text(l10n.t('updateNow')),
          ),
        ],
      ),
    );
  }

  Future<String> _resolveInitialDestination() async {
    final authenticated = await AppDependencies.instance.authStorage.isLoggedIn;
    if (authenticated) return '/home';
    if (_preferences.guestModeEnabled) return '/home';
    return _preferences.onboardingCompleted ? '/login' : '/onboarding';
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await _preferences.setThemeMode(mode);
    if (!mounted) return;
    setState(() => _themeMode = mode);
  }

  Future<void> setLocale(Locale? locale) async {
    await _preferences.setLocale(locale);
    if (!mounted) return;
    setState(() => _locale = locale);
  }

  Future<void> setAccentColor(String colorId) async {
    await _preferences.setAccentColorId(colorId);
    if (!mounted) return;
    setState(() => _accentColorId = colorId);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopShakeDetection();
    _router.routeInformationProvider.removeListener(_trackCurrentRoute);
    _materialDownloadTapSubscription?.cancel();
    AppDependencies.instance.dispose();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppAccentColor.fromId(_accentColorId);
    return MaterialApp.router(
      title: 'TRINEX',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(accent: accent),
      darkTheme: AppTheme.dark(accent: accent),
      themeMode: _themeMode,
      themeAnimationDuration: const Duration(milliseconds: 680),
      themeAnimationCurve: Curves.easeInOutCubic,
      locale: _locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      routerConfig: _router,
      builder: (context, child) {
        final appContent = MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
          child: RepaintBoundary(
            key: _appScreenCaptureKey,
            child: child ?? const SizedBox.shrink(),
          ),
        );
        // Keep third-party widgets that still use Flutter's legacy Material
        // library compatible while the dependency ecosystem completes migration.
        // ignore: deprecated_member_use
        return MaterialUiCompatibilityBridge(child: appContent);
      },
    );
  }
}
