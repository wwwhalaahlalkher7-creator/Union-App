import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../core/app_version.dart';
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
import 'package:url_launcher/url_launcher.dart';
import 'router.dart';
import '../shared/widgets/offline_banner.dart';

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

class _TrinexAppState extends State<TrinexApp> {
  final AppPreferences _preferences = AppPreferences();
  ThemeMode _themeMode = ThemeMode.system;
  Locale? _locale;
  String _accentColorId = 'amber';
  late Future<void> _preferencesFuture;
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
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

    if (widget.enableStartupUpdateCheck) _checkForUpdate();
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
    _router.routeInformationProvider.removeListener(_trackCurrentRoute);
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
          child: OfflineBanner(child: child ?? const SizedBox.shrink()),
        );
        // Keep third-party widgets that still use Flutter's legacy Material
        // library compatible while the dependency ecosystem completes migration.
        // ignore: deprecated_member_use
        return MaterialUiCompatibilityBridge(child: appContent);
      },
    );
  }
}
