import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/errors/error_message.dart';
import '../../core/errors/app_error.dart';
import '../../core/theme/design_tokens.dart';
import '../../data/models/student_profile.dart';
import '../../core/di/app_dependencies.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/login_required_card.dart';
import '../../shared/widgets/app_state_view.dart';
import '../../shared/widgets/app_network_image.dart';

class StudentScreen extends StatefulWidget {
  const StudentScreen({super.key});

  @override
  State<StudentScreen> createState() => _StudentScreenState();
}

class _StudentScreenState extends State<StudentScreen> {
  late Future<_StudentData?> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_StudentData?> _load() async {
    if (!await AppDependencies.instance.authStorage.isLoggedIn) return null;

    final repository = AppDependencies.instance.student;
    final profile = await repository.profile();
    final stats = await repository.stats();

    return _StudentData(profile, stats);
  }

  Future<void> _reload() async {
    setState(() {
      _future = _load();
    });

    await _future;
  }

  Future<void> _editStudentProfile(String studentId) async {
    final saved = await context.push<bool>(
      '/student/profile/${Uri.encodeComponent(studentId)}/edit',
    );
    if (!mounted) return;
    if (saved == true) await _reload();
  }



  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return RefreshIndicator(
      onRefresh: _reload,
      child: FutureBuilder<_StudentData?>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const AppStateView.loading();
          }

          if (snapshot.hasError) {
            final Object e = snapshot.error ?? Exception('Unknown error');
            if (e is ApiException && (e.kind == ApiErrorKind.auth || e.code == 'AUTH_REQUIRED')) {
              return const LoginRequiredCard();
            }
            return AppStateView.error(
              icon: Icons.cloud_off_outlined,
              message: ErrorMessage.from(
                context,
                e,
                fallbackKey: 'connectionFailed',
              ),
              retry: e is! ApiException || e.retryable ? _reload : null,
            );
          }

          final data = snapshot.data;
          if (data == null) {
            return LoginRequiredCard(
              title: AppLocalizations.of(context).t('studentProfileGuestTitle'),
              subtitle: AppLocalizations.of(context).t('studentProfileGuestSubtitle'),
            );
          }
          final profile = data.profile;
          final stats = data.stats;

          return ListView(
            padding: const EdgeInsetsDirectional.fromSTEB(
              14.72,
              12,
              14.72,
              92,
            ),
            children: [
              AppCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: IconButton(
                        tooltip: l10n.t('profileEdit'),
                        onPressed: () => _editStudentProfile(profile.id),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ),
                    Container(
                      width: 88,
                      height: 88,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: context.colors.surface,
                        border: Border.all(color: context.colors.outlineVariant),
                      ),
                      child: ClipOval(
                        child: (profile.avatarUrl ?? '').trim().isEmpty
                            ? ColoredBox(
                                color: context.colors.primaryContainer,
                                child: Icon(
                                  Icons.person_rounded,
                                  color: context.colors.onPrimaryContainer,
                                  size: 48,
                                ),
                              )
                            : AppNetworkImage(
                                profile.avatarUrl!,
                                fit: BoxFit.cover,
                                maxCacheWidth: 512,
                                errorBuilder: (_) => ColoredBox(
                                  color: context.colors.primaryContainer,
                                  child: Icon(
                                    Icons.person_rounded,
                                    color: context.colors.onPrimaryContainer,
                                    size: 48,
                                  ),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      profile.name,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      profile.departmentName ?? '',
                      style: TextStyle(
                        color: context.colors.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 7),
                    _Pill(profile.number),
                    const SizedBox(height: 12),
                    Text(
                      profile.semesterName ?? l10n.t('semesterNotSet'),
                      style: TextStyle(
                        color: context.colors.onSurfaceVariant,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              AppCard(
                child: Row(
                  children: [
                    Expanded(
                      child: _Stat(
                        l10n.t('levelShort'),
                        '${stats['level'] ?? 1}',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Stat(
                        'XP',
                        '${stats['xp_total'] ?? 0}',
                        onTap: () => context.push('/xp'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Stat(
                        l10n.t('semesterShort'),
                        profile.semesterName ?? '—',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _Action(
                      l10n.t('materials'),
                      Icons.menu_book_rounded,
                      () => context.go('/materials'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _Action(
                      l10n.t('schedule'),
                      Icons.calendar_month_rounded,
                      () => context.push('/schedule'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _Action(
                      l10n.t('accountSettings'),
                      Icons.manage_accounts_outlined,
                      () => context.push('/account-settings'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 3, bottom: 8),
                child: Text(
                  l10n.t('personalStudyCenter'),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              AppCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    _StudyCenterItem(
                      icon: Icons.calculate_outlined,
                      title: l10n.t('toolsTitle'),
                      subtitle: l10n.t('studyToolsSubtitle'),
                      onTap: () => context.go('/tools'),
                    ),
                    Divider(height: 1, color: context.colors.outlineVariant),
                    _StudyCenterItem(
                      icon: Icons.notifications_none_rounded,
                      title: l10n.t('notifications'),
                      subtitle: l10n.t('studyNotificationsSubtitle'),
                      onTap: () => context.go('/notifications'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StudentData {
  const _StudentData(
    this.profile,
    this.stats,
  );

  final StudentProfile profile;
  final Map<String, dynamic> stats;
}

class _StudyCenterItem extends StatelessWidget {
  const _StudyCenterItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: context.colors.primaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: context.colors.onPrimaryContainer),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: context.colors.outline,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          color: context.colors.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(
    this.label,
    this.value, {
    this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.colors.primary,
              fontWeight: FontWeight.w900,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(12), child: content),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(
    this.label,
    this.icon,
    this.onTap,
  );

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        height: 62,
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: context.colors.outline,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 21,
              color: context.colors.primary,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
