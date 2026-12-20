import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/di/app_dependencies.dart';
import '../../core/localization/app_localizations.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/app_network_image.dart';
import '../../shared/widgets/app_state_view.dart';
import '../../shared/widgets/app_feedback.dart';
import 'profile_covers.dart';

/// Reuses the existing student profile route but presents it as a compact
/// social-style profile. Private fields are filtered by the API before they
/// reach this widget; the university number is returned only to its owner.
class StudentPublicProfileScreen extends StatefulWidget {
  const StudentPublicProfileScreen({
    super.key,
    required this.studentId,
    this.name = '',
    this.department = '',
    this.semester = '',
    this.previewAsOthers = false,
    this.previewProfile,
  });

  final String studentId;
  final String name;
  final String department;
  final String semester;
  final bool previewAsOthers;
  final Map<String, dynamic>? previewProfile;

  @override
  State<StudentPublicProfileScreen> createState() => _StudentPublicProfileScreenState();
}

class _StudentPublicProfileScreenState extends State<StudentPublicProfileScreen> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.previewProfile == null
        ? _load()
        : Future<Map<String, dynamic>>.value(widget.previewProfile!);
  }

  Future<Map<String, dynamic>> _load() =>
      AppDependencies.instance.student.publicProfile(widget.studentId);

  void _retry() => setState(() => _future = _load());

  Future<void> _reload() async {
    if (widget.previewProfile != null) return;
    final next = _load();
    setState(() => _future = next);
    await next;
  }

  Future<void> _shareProfile(Map<String, dynamic> profile) async {
    final l10n = AppLocalizations.of(context);
    final previewAsOthers = widget.previewAsOthers && profile['isOwnProfile'] == true;
    final privacy = profile['privacy'] is Map
        ? Map<String, dynamic>.from(profile['privacy'] as Map)
        : const <String, dynamic>{};
    final showDepartment = !previewAsOthers || privacy['department'] == true;
    final showSemester = !previewAsOthers || privacy['semester'] == true;
    final showBio = !previewAsOthers || privacy['bio'] == true;
    final showLocation = !previewAsOthers || privacy['location'] == true;
    final details = <String>[
      (profile['fullName'] ?? '').toString(),
      if (showDepartment && (profile['departmentName'] ?? '').toString().trim().isNotEmpty)
        '${l10n.t('profileDepartment')}: ${profile['departmentName']}',
      if (showSemester && (profile['semesterName'] ?? '').toString().trim().isNotEmpty)
        '${l10n.t('profileSemester')}: ${profile['semesterName']}',
      if (showBio && (profile['bio'] ?? '').toString().trim().isNotEmpty)
        profile['bio'].toString().trim(),
      if (showLocation && (profile['location'] ?? '').toString().trim().isNotEmpty)
        '${l10n.t('profileLocation')}: ${profile['location']}',
      'TRINEX',
    ];
    try {
      await SharePlus.instance.share(ShareParams(text: details.join('\n')));
    } catch (_) {
      if (!mounted) return;
      AppFeedback.show(
        context,
        message: l10n.t('profileShareFailed'),
        type: AppFeedbackType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: FutureBuilder<Map<String, dynamic>>(
          future: _future,
          builder: (context, snapshot) {
            final name = (snapshot.data?['fullName'] ?? widget.name).toString().trim();
            return Text(
              name.isEmpty ? l10n.t('publicStudentProfile') : name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            );
          },
        ),
        actions: [
          FutureBuilder<Map<String, dynamic>>(
            future: _future,
            builder: (context, snapshot) {
              final profile = snapshot.data;
              if (profile == null) return const SizedBox.shrink();
              if (profile['isOwnProfile'] == true && !widget.previewAsOthers) {
                return const SizedBox.shrink();
              }
              return IconButton(
                tooltip: l10n.t('profileShare'),
                onPressed: () => _shareProfile(profile),
                icon: const Icon(Icons.share_outlined),
              );
            },
          ),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return AppStateView.error(
              icon: Icons.person_search_outlined,
              message: l10n.t('studentProfileUnavailable'),
              retry: _retry,
            );
          }

          final profile = snapshot.data!;
          final name = (profile['fullName'] ?? widget.name).toString().trim();
          final departmentValue = profile.containsKey('departmentName')
              ? profile['departmentName']
              : widget.department;
          final semesterValue = profile.containsKey('semesterName')
              ? profile['semesterName']
              : widget.semester;
          final own = profile['isOwnProfile'] == true;
          final previewAsOthers = widget.previewAsOthers && own;
          final privacy = profile['privacy'] is Map
              ? Map<String, dynamic>.from(profile['privacy'] as Map)
              : const <String, dynamic>{};
          final department = previewAsOthers && privacy['department'] != true
              ? ''
              : (departmentValue ?? '').toString().trim();
          final semester = previewAsOthers && privacy['semester'] != true
              ? ''
              : (semesterValue ?? '').toString().trim();
          final bio = previewAsOthers && privacy['bio'] != true
              ? ''
              : (profile['bio'] ?? '').toString().trim();
          final location = previewAsOthers && privacy['location'] != true
              ? ''
              : (profile['location'] ?? '').toString().trim();
          final avatarUrl = (profile['avatarUrl'] ?? '').toString().trim();
          final avatarBytes = profile['previewAvatarBytes'] is Uint8List
              ? profile['previewAvatarBytes'] as Uint8List
              : null;
          final coverId = (profile['coverId'] ?? 'blueprint').toString();
          final studentNumber = previewAsOthers
              ? ''
              : (profile['studentNumber'] ?? '').toString().trim();
          final showOwnerDetails = own && !previewAsOthers;
          final hasPersonalDetails = location.isNotEmpty;

          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              padding: const EdgeInsetsDirectional.fromSTEB(0, 0, 0, 36),
              children: [
                _ProfileHero(
                  coverId: coverId,
                  avatarUrl: avatarUrl,
                  avatarBytes: avatarBytes,
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(18, 16, 18, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        name.isEmpty ? l10n.t('publicStudentProfile') : name,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w900,
                              letterSpacing: -.3,
                            ),
                      ),
                      if (showOwnerDetails && studentNumber.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: colors.outlineVariant),
                          ),
                          child: Text(
                            studentNumber,
                            style: TextStyle(color: colors.onSurfaceVariant, fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                        ),
                      ],
                      if (department.isNotEmpty || semester.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            if (department.isNotEmpty)
                              Expanded(child: _ProfileMeta(icon: Icons.school_outlined, label: department)),
                            if (department.isNotEmpty && semester.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 5),
                                child: Container(width: 1, height: 20, color: colors.outlineVariant),
                              ),
                            if (semester.isNotEmpty)
                              Expanded(child: _ProfileMeta(icon: Icons.menu_book_outlined, label: semester)),
                          ],
                        ),
                      ],
                      if (bio.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        AppCard(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          child: Text(
                            bio,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Text(
                        l10n.t('profilePersonalDetails'),
                        textAlign: TextAlign.end,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w900,
                            ),
                      ),
                      const SizedBox(height: 9),
                      AppCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            if (location.isNotEmpty)
                              _ProfileDetailRow(
                                icon: Icons.location_on_outlined,
                                label: l10n.t('profileLocation'),
                                value: location,
                              ),
                            if (!hasPersonalDetails)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Text(
                                  l10n.t('profileNoPublicDetails'),
                                  style: TextStyle(color: colors.onSurfaceVariant),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ProfileHero extends StatelessWidget {
  const _ProfileHero({
    required this.coverId,
    required this.avatarUrl,
    this.avatarBytes,
  });

  final String coverId;
  final String avatarUrl;
  final Uint8List? avatarBytes;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        Container(
          margin: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 0),
          height: 250,
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: colors.outlineVariant),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: .10), blurRadius: 18, offset: const Offset(0, 5)),
            ],
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(23),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ProfileCoverImage(coverId: coverId),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.black.withValues(alpha: .12), Colors.black.withValues(alpha: .28)],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                bottom: -60,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    width: 126,
                    height: 126,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: colors.surface, width: 2),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withValues(alpha: .20), blurRadius: 16, offset: const Offset(0, 4)),
                      ],
                    ),
                    child: ClipOval(
                      child: avatarBytes != null
                          ? Image.memory(avatarBytes!, fit: BoxFit.cover)
                          : avatarUrl.isEmpty
                              ? ColoredBox(
                                  color: colors.primaryContainer,
                                  child: Icon(Icons.person_rounded, size: 60, color: colors.onPrimaryContainer),
                                )
                              : AppNetworkImage(
                                  avatarUrl,
                                  fit: BoxFit.cover,
                                  maxCacheWidth: 720,
                                  errorBuilder: (_) => ColoredBox(
                                    color: colors.primaryContainer,
                                    child: Icon(Icons.person_rounded, size: 60, color: colors.onPrimaryContainer),
                                  ),
                                ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 72),
      ],
    );
  }
}

class _ProfileMeta extends StatelessWidget {
  const _ProfileMeta({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 17, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 5),
        Flexible(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      ],
    );
  }
}

class _ProfileDetailRow extends StatelessWidget {
  const _ProfileDetailRow({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Icon(icon, color: colors.onSurfaceVariant, size: 23),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(label, style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant)),
                const SizedBox(height: 2),
                Text(value, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
