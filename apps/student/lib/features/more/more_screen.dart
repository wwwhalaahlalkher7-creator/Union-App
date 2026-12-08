import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/localization/app_localizations.dart';
import '../../shared/widgets/app_card.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    const services = <_MoreItem>[
      _MoreItem('notifications', Icons.notifications_none_rounded, '/notifications'),
      _MoreItem('generalChat', Icons.forum_outlined, '/general-chat'),
      _MoreItem('downloads', Icons.download_for_offline_outlined, '/downloads'),
      _MoreItem('feedbackReports', Icons.feedback_outlined, '/feedback'),
      _MoreItem('xpLevel', Icons.bolt_rounded, '/xp'),
      _MoreItem('recent', Icons.history_rounded, '/recent'),
      _MoreItem('engineeringTools', Icons.construction_outlined, '/tools'),
      _MoreItem('market', Icons.storefront_outlined, '/market'),
      _MoreItem('settings', Icons.settings_outlined, '/settings'),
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
        GridView.builder(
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
      ],
    );
  }
}

class _MoreItem {
  const _MoreItem(this.labelKey, this.icon, this.route);

  final String labelKey;
  final IconData icon;
  final String route;
}
