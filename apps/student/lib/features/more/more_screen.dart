import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:showcaseview/showcaseview.dart';

import '../../core/localization/app_localizations.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/app_feedback.dart';
import '../../core/di/app_dependencies.dart';
import '../../core/storage/app_preferences.dart';
import '../onboarding/guided_tour_overlay.dart';
import '../../shared/widgets/eino_tour_targets.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final services = <_MoreItem>[
      _MoreItem('notifications', Icons.notifications_none_rounded, '/notifications', guidedTourNotificationsKey),
      const _MoreItem('generalChat', Icons.forum_outlined, '/general-chat'),
      _MoreItem('downloads', Icons.download_for_offline_outlined, '/downloads', guidedTourDownloadsKey),
      const _MoreItem('feedbackReports', Icons.feedback_outlined, '/feedback'),
      const _MoreItem('xpLevel', Icons.bolt_rounded, '/xp'),
      const _MoreItem('recent', Icons.history_rounded, '/recent'),
      _MoreItem('engineeringTools', Icons.construction_outlined, '/tools', guidedTourToolsKey),
      _MoreItem('market', Icons.storefront_outlined, '/market', guidedTourMarketKey),
      _MoreItem('settings', Icons.settings_outlined, '/settings', guidedTourSettingsKey),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 28),
      children: [
        Text(
          l10n.t('more'),
          textAlign: TextAlign.end,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 4),
        Text(
          l10n.t('allServices'),
          textAlign: TextAlign.end,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 16),
        Showcase(
          key: einoMoreServicesKey,
          title: 'الخدمات',
          description: 'هذه شبكة الخدمات والأقسام المتاحة في التطبيق.',
          child: GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: services.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 2.45,
          ),
          itemBuilder: (context, index) {
            final item = services[index];
            return AppCard(
              key: item.tourKey,
              hapticOnTap: true,
              onTap: () => context.push(item.route),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Icon(item.icon, size: 20, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.t(item.labelKey),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        ),
        const SizedBox(height: 14),
        AppCard(
          hapticOnTap: true,
          onTap: () => _restartGuidedTour(context),
          child: Row(
            children: [
              Icon(Icons.explore_outlined, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.t('guidedTourReplayTitle'), style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    Text(l10n.t('guidedTourReplayDesc'), style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios_rounded, size: 15),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _restartGuidedTour(BuildContext context) async {
    try {
      final authStorage = AppDependencies.instance.authStorage;
      final profile = await authStorage.profile;
      final studentNumber =
          (profile?['studentNumber'] ?? await authStorage.studentNumber)
                  ?.toString()
                  .trim() ??
              '';
      if (studentNumber.isEmpty) {
        if (context.mounted) {
          AppFeedback.show(
            context,
            message: AppLocalizations.of(context).t('guidedTourLoginRequired'),
            type: AppFeedbackType.info,
          );
        }
        return;
      }

      final preferences = AppPreferences();
      await preferences.init();
      await preferences.setGuidedTourPending(true);
      if (!context.mounted) return;
      AppFeedback.show(
        context,
        message: AppLocalizations.of(context).t('guidedTourReplayStarting'),
        type: AppFeedbackType.success,
      );
      context.go('/home');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        guidedTourReplaySignal.value++;
      });
    } catch (_) {
      if (context.mounted) {
        AppFeedback.show(
          context,
          message: AppLocalizations.of(context).t('genericError'),
          type: AppFeedbackType.error,
        );
      }
    }
  }
}

class _MoreItem {
  const _MoreItem(this.labelKey, this.icon, this.route, [this.tourKey]);

  final String labelKey;
  final IconData icon;
  final String route;
  final GlobalKey? tourKey;
}
