import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'app_page.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/register_screen.dart';
import '../features/auth/forgot_password_screen.dart';
import '../features/settings/student_account_screen.dart';
import '../features/eino/eino_screen.dart';
import '../features/home/home_screen.dart';
import '../features/market/market_screen.dart';
import '../features/more/more_screen.dart';
import '../features/materials/materials_screen.dart';
import '../features/materials/subject_details_screen.dart';
import '../features/notifications/notification_preferences_screen.dart';
import '../features/materials/downloads_screen.dart';
import '../features/feedback/feedback_screen.dart';
import '../features/news/media_screen.dart';
import '../features/news/content_detail_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/chat/general_chat_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/recent/recent_screen.dart';
import '../features/schedule/schedule_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/student/student_screen.dart';
import '../features/student/student_public_profile_screen.dart';
import '../features/splash/splash_screen.dart';
import '../features/tools/tools_screen.dart';
import '../features/xp/xp_screen.dart';
import '../shared/widgets/trinex_shell.dart';
import '../shared/widgets/student_access_gate.dart';
import '../shared/widgets/auth_route_transition.dart';
import '../shared/widgets/eino_route_transition.dart';


GoRouter buildRouter({
  required ValueChanged<ThemeMode> onThemeModeChanged,
  required ValueChanged<Locale?> onLocaleChanged,
  required ThemeMode Function() themeMode,
  required Locale? Function() locale,
  required Future<void> startupFuture,
  required Future<void> Function() onRetryStartup,
  required bool Function() onboardingCompleted,
  Future<String> Function()? resolveInitialDestination,
  ValueChanged<String>? onAccentColorChanged,
  String Function()? accentColorId,
  String initialLocation = '/splash',
}) {
  return GoRouter(initialLocation: initialLocation, routes: [
    GoRoute(
      path: '/splash',
      builder: (_, _) => SplashScreen(
        startupFuture: startupFuture,
        onRetryStartup: onRetryStartup,
        onboardingCompleted: onboardingCompleted,
        resolveInitialDestination: resolveInitialDestination,
      ),
    ),
    GoRoute(path: '/onboarding', pageBuilder: (_, state) => appPage(state, const OnboardingScreen())),
    GoRoute(
      path: '/login',
      pageBuilder: (_, state) => CustomTransitionPage<void>(
        key: state.pageKey,
        transitionDuration: const Duration(milliseconds: 360),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        child: const LoginScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            AuthRouteTransition(animation: animation, child: child),
      ),
    ),
    GoRoute(
      path: '/register',
      pageBuilder: (_, state) => CustomTransitionPage<void>(
        key: state.pageKey,
        transitionDuration: const Duration(milliseconds: 360),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        child: const RegisterScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            AuthRouteTransition(animation: animation, child: child),
      ),
    ),
    GoRoute(path: '/forgot-password', pageBuilder: (_, state) => appPage(state, ForgotPasswordScreen(initialStudentNumber: state.uri.queryParameters['studentNumber']))),
    ShellRoute(builder: (context, state, child) => TrinexShell(location: state.uri.path, child: child), routes: [
      GoRoute(path: '/home', pageBuilder: (_, state) => appPage(state, const HomeScreen(), tab: true)),
      GoRoute(path: '/student', pageBuilder: (_, state) => appPage(state, const StudentScreen(), tab: true)),
      GoRoute(path: '/schedule', pageBuilder: (_, state) => appPage(state, const ScheduleScreen(), tab: true)),
      GoRoute(path: '/materials', pageBuilder: (_, state) => appPage(state, MaterialsScreen(
        initialSemesterId: state.uri.queryParameters['semesterId'],
        initialSubjectId: state.uri.queryParameters['subjectId'],
        initialExamMode: state.uri.queryParameters['exams'] == '1',
      ), tab: true)),
      GoRoute(path: '/materials/subject/:subjectId', pageBuilder: (_, state) => appPage(state, SubjectDetailsScreen(
        subjectId: state.pathParameters['subjectId'] ?? '',
        semesterId: state.uri.queryParameters['semesterId'],
      ))),
      GoRoute(path: '/downloads', pageBuilder: (_, state) => appPage(state, const DownloadsScreen())),
      GoRoute(path: '/feedback', pageBuilder: (_, state) => appPage(state, Builder(builder: (_) {
        final extra = state.extra is Map ? state.extra! as Map : const <Object?, Object?>{};
        return FeedbackScreen(
          openedByShake: extra['openedByShake'] == true,
          initialCategory: extra['initialCategory']?.toString(),
          initialAttachmentBytes: extra['attachmentBytes'] is Uint8List
              ? extra['attachmentBytes'] as Uint8List
              : null,
        );
      }))),
      GoRoute(path: '/more', pageBuilder: (_, state) => appPage(state, const MoreScreen(), tab: true)),
      GoRoute(path: '/media', pageBuilder: (_, state) => appPage(state, Builder(builder: (_) {
        final rawTab = int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
        final initialTab = rawTab.clamp(0, 2).toInt();
        return MediaScreen(initialTab: initialTab);
      }), tab: true)),
      GoRoute(path: '/media/detail', pageBuilder: (_, state) => appPage(state, Builder(builder: (_) {
        final type = state.uri.queryParameters['type']?.trim() ?? '';
        final id = state.uri.queryParameters['id']?.trim() ?? '';
        if ((type == 'news' || type == 'achievement' || type == 'activity') && id.isNotEmpty) {
          return ContentDetailScreen(id: id, type: type);
        }
        return const MediaScreen();
      }))),
    ]),
    // Keep the public profile on the root navigator, like general chat.
    // This avoids crossing ShellRoute navigator boundaries when opening a
    // student's profile from chat and preserves the pushed route on screen.
    GoRoute(path: '/student/profile/:id', pageBuilder: (_, state) => appPage(state, StudentPublicProfileScreen(
      studentId: state.pathParameters['id'] ?? '',
      name: state.uri.queryParameters['name'] ?? '',
      department: state.uri.queryParameters['department'] ?? '',
      semester: state.uri.queryParameters['semester'] ?? '',
      previewAsOthers: state.uri.queryParameters['preview'] == '1',
      previewProfile: state.extra is Map
          ? Map<String, dynamic>.from(state.extra as Map)
          : null,
    ))),
    GoRoute(path: '/tools', pageBuilder: (_, state) => appPage(state, const ToolsScreen())),
    GoRoute(path: '/market', pageBuilder: (_, state) => appPage(state, const MarketScreen())),
    GoRoute(path: '/recent', pageBuilder: (_, state) => appPage(state, const RecentScreen())),
    GoRoute(path: '/xp', pageBuilder: (_, state) => appPage(state, const StudentAccessGate(child: XpScreen()))),
    GoRoute(path: '/notifications', pageBuilder: (_, state) => appPage(state, const NotificationsScreen())),
    GoRoute(path: '/notification-preferences', pageBuilder: (_, state) => appPage(state, const StudentAccessGate(child: NotificationPreferencesScreen()))),
    GoRoute(path: '/general-chat', pageBuilder: (_, state) => appPage(state, StudentAccessGate(child: GeneralChatScreen(highlightMessageId: state.uri.queryParameters['messageId'])))),
    GoRoute(
      path: '/eino',
      pageBuilder: (_, state) {
        final animated = state.uri.queryParameters['animated'] == '1';
        final extraOrigin = state.extra;
        final originX = extraOrigin is Map ? extraOrigin['x'] : null;
        final originY = extraOrigin is Map ? extraOrigin['y'] : null;
        final origin = animated && originX is num && originY is num
            ? Offset(originX.toDouble(), originY.toDouble())
            : null;
        return CustomTransitionPage<void>(
          key: state.pageKey,
          opaque: false,
          transitionDuration: animated
              ? const Duration(milliseconds: 560)
              : Duration.zero,
          reverseTransitionDuration: animated
              ? const Duration(milliseconds: 440)
              : Duration.zero,
          child: EinoScreen(
            source: state.uri.queryParameters['from'] ?? 'home',
            animatedEntrance: animated,
            initialPrompt: extraOrigin is Map ? extraOrigin['initialPrompt']?.toString() : null,
          ),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (!animated) return child;
            return EinoCircularRouteTransition(
              animation: animation,
              origin: origin,
              onReverseCompleted: EinoRouteTransitionSignal.completeExit,
              child: child,
            );
          },
        );
      },
    ),
    GoRoute(path: '/edit-profile', pageBuilder: (_, state) => appPage(state, const StudentAccountScreen())),
    GoRoute(path: '/account-settings', pageBuilder: (_, state) => appPage(state, const StudentAccountScreen())),
    GoRoute(path: '/settings', pageBuilder: (_, state) => appPage(state, SettingsScreen(currentThemeMode: themeMode(), onThemeModeChanged: onThemeModeChanged, locale: locale(), onLocaleChanged: onLocaleChanged, accentColorId: accentColorId?.call(), onAccentColorChanged: onAccentColorChanged))),
  ]);
}
