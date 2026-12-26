import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:showcaseview/showcaseview.dart';
import '../../shared/widgets/eino_tour_targets.dart';
import 'package:go_router/go_router.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/errors/error_message.dart';
import '../../core/errors/app_error.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/di/app_dependencies.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/login_required_card.dart';
import '../../shared/widgets/app_state_view.dart';
import '../../shared/widgets/app_network_image.dart';
import '../../shared/widgets/app_feedback.dart';
import 'profile_avatar_crop_dialog.dart';
import 'profile_covers.dart';
import '../../shared/widgets/trinex_refresh.dart';

class StudentScreen extends StatefulWidget {
  const StudentScreen({super.key});

  @override
  State<StudentScreen> createState() => _StudentScreenState();
}

class _StudentScreenState extends State<StudentScreen> {
  late Future<_StudentData?> _future;
  final _bioController = TextEditingController();
  final _locationController = TextEditingController();

  Map<String, dynamic> _profileSnapshot = const {};
  Map<String, dynamic> _latestStats = const {};
  String _draftCoverId = 'blueprint';
  Uint8List? _pendingAvatar;
  bool _showBio = true;
  bool _showLocation = false;
  bool _showDepartment = true;
  bool _showSemester = true;
  bool _isEditing = false;
  bool _isSaving = false;
  bool _choosingAvatar = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void dispose() {
    _bioController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<_StudentData?> _load() async {
    if (!await AppDependencies.instance.authStorage.isLoggedIn) return null;
    final repository = AppDependencies.instance.student;
    final profile = await repository.profileDetails();
    final stats = await repository.stats();
    if (mounted && !_isEditing) {
      _profileSnapshot = Map<String, dynamic>.from(profile);
      _latestStats = Map<String, dynamic>.from(stats);
      _resetDraft(profile);
    }
    return _StudentData(profile, stats);
  }

  void _resetDraft(Map<String, dynamic> profile) {
    final privacy = profile['privacy'] is Map
        ? Map<String, dynamic>.from(profile['privacy'] as Map)
        : const <String, dynamic>{};
    _bioController.text = (profile['bio'] ?? '').toString();
    _locationController.text = (profile['location'] ?? '').toString();
    _draftCoverId = (profile['coverId'] ?? 'blueprint').toString();
    _pendingAvatar = null;
    _showBio = privacy['bio'] != false;
    _showLocation = privacy['location'] == true;
    _showDepartment = privacy['department'] != false;
    _showSemester = privacy['semester'] != false;
  }

  Future<void> _reload() async {
    if (_isEditing || _isSaving) return;
    setState(() => _future = _load());
    await _future;
  }

  void _beginEditing() {
    if (_isSaving) return;
    setState(() {
      _resetDraft(_profileSnapshot);
      _isEditing = true;
    });
  }

  void _cancelEditing() {
    if (_isSaving) return;
    setState(() {
      _resetDraft(_profileSnapshot);
      _isEditing = false;
    });
  }

  bool get _hasUnsavedChanges {
    final originalPrivacy = _profileSnapshot['privacy'] is Map
        ? Map<String, dynamic>.from(_profileSnapshot['privacy'] as Map)
        : const <String, dynamic>{};
    return _bioController.text.trim() != (_profileSnapshot['bio'] ?? '').toString().trim() ||
        _locationController.text.trim() != (_profileSnapshot['location'] ?? '').toString().trim() ||
        _draftCoverId != (_profileSnapshot['coverId'] ?? 'blueprint').toString() ||
        _pendingAvatar != null ||
        _showBio != (originalPrivacy['bio'] != false) ||
        _showLocation != (originalPrivacy['location'] == true) ||
        _showDepartment != (originalPrivacy['department'] != false) ||
        _showSemester != (originalPrivacy['semester'] != false);
  }

  Future<void> _chooseCover() async {
    if (_isSaving) return;
    final selected = await ProfileCoverPicker.show(context, _draftCoverId);
    if (!mounted || selected == null) return;
    setState(() => _draftCoverId = selected);
  }

  Future<void> _chooseAvatar() async {
    if (_choosingAvatar || _isSaving) return;
    setState(() => _choosingAvatar = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
        withData: true,
      );
      if (!mounted || result == null || result.files.isEmpty) return;
      final selectedFile = result.files.single;
      if (selectedFile.size > 20 * 1024 * 1024) {
        AppFeedback.show(
          context,
          message: AppLocalizations.of(context).t('profileSourceImageTooLarge'),
          type: AppFeedbackType.warning,
        );
        return;
      }
      final bytes = selectedFile.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('The selected image could not be read.');
      }
      if (bytes.length > 20 * 1024 * 1024) {
        AppFeedback.show(
          context,
          message: AppLocalizations.of(context).t('profileSourceImageTooLarge'),
          type: AppFeedbackType.warning,
        );
        return;
      }
      final cropped = await ProfileAvatarCropDialog.show(context, bytes);
      if (!mounted || cropped == null) return;
      setState(() => _pendingAvatar = cropped);
    } catch (_) {
      if (!mounted) return;
      AppFeedback.show(
        context,
        message: AppLocalizations.of(context).t('profileImageProcessFailed'),
        type: AppFeedbackType.error,
      );
    } finally {
      if (mounted) setState(() => _choosingAvatar = false);
    }
  }

  Future<void> _previewAsOthers(String studentId) async {
    if (_isSaving) return;
    final draft = Map<String, dynamic>.from(_profileSnapshot)
      ..['bio'] = _bioController.text.trim()
      ..['location'] = _locationController.text.trim()
      ..['coverId'] = _draftCoverId
      ..['privacy'] = <String, bool>{
        'bio': _showBio,
        'location': _showLocation,
        'department': _showDepartment,
        'semester': _showSemester,
      }
      ..['isOwnProfile'] = true
      ..['previewAvatarBytes'] = _pendingAvatar;
    await context.push(
      '/student/profile/${Uri.encodeComponent(studentId)}?preview=1',
      extra: draft,
    );
  }

  Future<void> _saveProfile() async {
    if (_isSaving || !_hasUnsavedChanges) return;
    final l10n = AppLocalizations.of(context);
    final originalPrivacy = _profileSnapshot['privacy'] is Map
        ? Map<String, dynamic>.from(_profileSnapshot['privacy'] as Map)
        : const <String, dynamic>{};
    final changes = <String, dynamic>{};
    final bio = _bioController.text.trim();
    final location = _locationController.text.trim();
    if (bio != (_profileSnapshot['bio'] ?? '').toString().trim()) changes['bio'] = bio;
    if (location != (_profileSnapshot['location'] ?? '').toString().trim()) changes['location'] = location;
    if (_draftCoverId != (_profileSnapshot['coverId'] ?? 'blueprint').toString()) {
      changes['coverId'] = _draftCoverId;
    }
    if (_showBio != (originalPrivacy['bio'] != false)) changes['showBio'] = _showBio;
    if (_showLocation != (originalPrivacy['location'] == true)) changes['showLocation'] = _showLocation;
    if (_showDepartment != (originalPrivacy['department'] != false)) changes['showDepartment'] = _showDepartment;
    if (_showSemester != (originalPrivacy['semester'] != false)) changes['showSemester'] = _showSemester;

    setState(() => _isSaving = true);
    try {
      // One PATCH carries the profile fields and optional optimized WebP bytes.
      // No draft content is sent before this explicit save action.
      final updated = await AppDependencies.instance.student.updateProfile(
        changes,
        avatarBytes: _pendingAvatar,
      );
      if (!mounted) return;
      final merged = <String, dynamic>{..._profileSnapshot, ...updated};
      _profileSnapshot = merged;
      _resetDraft(merged);
      setState(() {
        _isEditing = false;
        _isSaving = false;
        _future = Future<_StudentData?>.value(_StudentData(merged, _latestStats));
      });
      AppFeedback.show(context, message: l10n.t('profileSaved'), type: AppFeedbackType.success);
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      final message = error is ApiException && error.message.trim().isNotEmpty
          ? error.message
          : l10n.t('profileSaveFailed');
      AppFeedback.show(context, message: message, type: AppFeedbackType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopScope<Object?>(
      canPop: !_isEditing,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isEditing && !_isSaving) _cancelEditing();
      },
      child: TrinexRefresh(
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
              message: ErrorMessage.from(context, e, fallbackKey: 'connectionFailed'),
              retry: e is! ApiException || e.retryable ? _reload : null,
            );
          }

          final data = snapshot.data;
          if (data == null) {
            return LoginRequiredCard(
              title: l10n.t('studentProfileGuestTitle'),
              subtitle: l10n.t('studentProfileGuestSubtitle'),
            );
          }

          final profile = data.profile;
          final stats = data.stats;
          final studentId = (profile['studentId'] ?? profile['id'] ?? '').toString();
          final name = (profile['fullName'] ?? '').toString().trim();
          final number = (profile['studentNumber'] ?? '').toString().trim();
          final department = (profile['departmentName'] ?? '').toString().trim();
          final semester = (profile['semesterName'] ?? '').toString().trim();
          final avatarUrl = (profile['avatarUrl'] ?? '').toString().trim();
          final coverId = _isEditing ? _draftCoverId : (profile['coverId'] ?? 'blueprint').toString();
          final bio = (profile['bio'] ?? '').toString().trim();
          final location = (profile['location'] ?? '').toString().trim();

          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsetsDirectional.fromSTEB(14.72, 12, 14.72, 92),
            children: [
              Showcase(
                key: einoStudentHeaderKey,
                title: 'ملفك الطلابي',
                description: 'هذه واجهة هويتك ومعلوماتك الأكاديمية.',
                child: _buildProfileHeader(
                name: name,
                number: number,
                department: department,
                semester: semester,
                avatarUrl: avatarUrl,
                coverId: coverId,
              ),
              ),
              if (_isEditing) ...[
                const SizedBox(height: 14),
                _buildProfileEditor(studentId),
              ] else if (bio.isNotEmpty || location.isNotEmpty) ...[
                const SizedBox(height: 14),
                AppCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (bio.isNotEmpty) Text(bio, textAlign: TextAlign.center, style: const TextStyle(height: 1.5)),
                      if (location.isNotEmpty) ...[
                        if (bio.isNotEmpty) const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.location_on_outlined, size: 16, color: context.colors.onSurfaceVariant),
                            const SizedBox(width: 4),
                            Text(location, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Showcase(
                key: einoStudentStatsKey,
                title: 'مؤشرات التقدم',
                description: 'مستواك ونقاطك وفصلك الدراسي.',
                child: AppCard(
                child: Row(
                  children: [
                    Expanded(child: _Stat(l10n.t('levelShort'), '${stats['level'] ?? 1}')),
                    const SizedBox(width: 8),
                    Expanded(child: _Stat('XP', '${stats['xp_total'] ?? 0}', onTap: () => context.push('/xp'))),
                    const SizedBox(width: 8),
                    Expanded(child: _Stat(l10n.t('semesterShort'), semester.isEmpty ? '—' : semester)),
                  ],
                ),
              ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _Action(l10n.t('materials'), Icons.menu_book_rounded, () => context.go('/materials'))),
                  const SizedBox(width: 8),
                  Expanded(child: _Action(l10n.t('schedule'), Icons.calendar_month_rounded, () => context.push('/schedule'))),
                  const SizedBox(width: 8),
                  Expanded(child: _Action(l10n.t('accountSettings'), Icons.manage_accounts_outlined, () => context.push('/account-settings'))),
                ],
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 3, bottom: 8),
                child: Text(
                  l10n.t('personalStudyCenter'),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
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
      ),
    );
  }

  Widget _buildProfileHeader({
    required String name,
    required String number,
    required String department,
    required String semester,
    required String avatarUrl,
    required String coverId,
  }) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        // The Stack is tall enough to include the part of the avatar that
        // overlaps the cover card. This is important: overflow painted by a
        // shorter Stack is visible but cannot receive taps on Android.
        SizedBox(
          height: 300,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 226,
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: colors.outlineVariant),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .10),
                        blurRadius: 18,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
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
                              colors: [
                                Colors.black.withValues(alpha: .14),
                                Colors.black.withValues(alpha: .32),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: _ProfileHeaderAction(
                            tooltip: _isEditing ? l10n.t('profileSave') : l10n.t('profileEdit'),
                            icon: _isEditing ? Icons.save_outlined : Icons.edit_outlined,
                            enabled: !_isSaving && (!_isEditing || _hasUnsavedChanges),
                            busy: _isSaving,
                            onPressed: _isEditing ? _saveProfile : _beginEditing,
                          ),
                        ),
                        if (_isEditing)
                          Positioned(
                            top: 8,
                            left: 8,
                            child: _ProfileHeaderAction(
                              tooltip: l10n.t('cancel'),
                              icon: Icons.close_rounded,
                              enabled: !_isSaving,
                              onPressed: _cancelEditing,
                            ),
                          ),
                        if (_isEditing)
                          Positioned(
                            bottom: 12,
                            left: 12,
                            child: _CameraAction(
                              tooltip: l10n.t('profileChooseCover'),
                              onPressed: _chooseCover,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 164,
                left: 0,
                right: 0,
                child: Center(
                  child: SizedBox(
                    width: 132,
                    height: 132,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 132,
                          height: 132,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            shape: BoxShape.circle,
                            border: Border.all(color: colors.surface, width: 2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: .20),
                                blurRadius: 16,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: ClipOval(
                            child: _pendingAvatar != null
                                ? Image.memory(_pendingAvatar!, fit: BoxFit.cover)
                                : avatarUrl.isEmpty
                                    ? ColoredBox(
                                        color: colors.primaryContainer,
                                        child: Icon(
                                          Icons.person_rounded,
                                          size: 62,
                                          color: colors.onPrimaryContainer,
                                        ),
                                      )
                                    : AppNetworkImage(
                                        avatarUrl,
                                        fit: BoxFit.cover,
                                        maxCacheWidth: 720,
                                        errorBuilder: (_) => ColoredBox(
                                          color: colors.primaryContainer,
                                          child: Icon(
                                            Icons.person_rounded,
                                            size: 62,
                                            color: colors.onPrimaryContainer,
                                          ),
                                        ),
                                      ),
                          ),
                        ),
                        if (_isEditing)
                          Positioned(
                            left: 0,
                            bottom: 0,
                            child: _CameraAction(
                              tooltip: l10n.t('profileChangeAvatar'),
                              onPressed: _choosingAvatar ? null : _chooseAvatar,
                              busy: _choosingAvatar,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Text(
          name.isEmpty ? l10n.t('studentFallback') : name,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w900,
                letterSpacing: -.25,
              ),
        ),
        if (number.isNotEmpty) ...[
          const SizedBox(height: 8),
          _Pill(number),
        ],
        if (department.isNotEmpty || semester.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              if (department.isNotEmpty)
                Expanded(child: _AcademicMeta(icon: Icons.school_outlined, label: department)),
              if (department.isNotEmpty && semester.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Container(width: 1, height: 21, color: colors.outlineVariant),
                ),
              if (semester.isNotEmpty)
                Expanded(child: _AcademicMeta(icon: Icons.menu_book_outlined, label: semester)),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildProfileEditor(String studentId) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.t('profileInformation'), textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 10),
              TextField(
                controller: _bioController,
                minLines: 2,
                maxLines: 4,
                maxLength: 180,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: l10n.t('profileBio'), hintText: l10n.t('profileBioHint')),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _locationController,
                maxLength: 100,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: l10n.t('profileLocation'),
                  hintText: l10n.t('profileLocationHint'),
                  prefixIcon: const Icon(Icons.location_on_outlined),
                ),
              ),
              const Divider(height: 20),
              Text(l10n.t('profilePrivacy'), textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w900)),
              _PrivacySwitch(
                title: l10n.t('profileShowBio'),
                subtitle: l10n.t('profileShowBioHint'),
                value: _showBio,
                onChanged: (value) => setState(() => _showBio = value),
              ),
              const Divider(height: 1),
              _PrivacySwitch(
                title: l10n.t('profileShowLocation'),
                subtitle: l10n.t('profileShowLocationHint'),
                value: _showLocation,
                onChanged: (value) => setState(() => _showLocation = value),
              ),
              const Divider(height: 1),
              _PrivacySwitch(
                title: l10n.t('profileShowDepartment'),
                value: _showDepartment,
                onChanged: (value) => setState(() => _showDepartment = value),
              ),
              const Divider(height: 1),
              _PrivacySwitch(
                title: l10n.t('profileShowSemester'),
                value: _showSemester,
                onChanged: (value) => setState(() => _showSemester = value),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _isSaving ? null : () => _previewAsOthers(studentId),
                icon: const Icon(Icons.visibility_outlined),
                label: Text(l10n.t('profilePreviewAsOthers')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StudentData {
  const _StudentData(this.profile, this.stats);
  final Map<String, dynamic> profile;
  final Map<String, dynamic> stats;
}

class _ProfileHeaderAction extends StatelessWidget {
  const _ProfileHeaderAction({
    required this.tooltip,
    required this.icon,
    required this.enabled,
    required this.onPressed,
    this.busy = false,
  });

  final String tooltip;
  final IconData icon;
  final bool enabled;
  final VoidCallback onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: .62),
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: enabled ? onPressed : null,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        icon: busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : Icon(icon, color: enabled ? Colors.white : Colors.white54, size: 21),
      ),
    );
  }
}

class _CameraAction extends StatelessWidget {
  const _CameraAction({required this.tooltip, required this.onPressed, this.busy = false});

  final String tooltip;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.primary,
      shape: const CircleBorder(),
      elevation: 4,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        icon: busy
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Icon(Icons.camera_alt_rounded, size: 19, color: Colors.white),
      ),
    );
  }
}

class _AcademicMeta extends StatelessWidget {
  const _AcademicMeta({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: context.colors.primary),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.colors.primary, fontSize: 12, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

class _PrivacySwitch extends StatelessWidget {
  const _PrivacySwitch({required this.title, required this.value, required this.onChanged, this.subtitle});
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      title: Text(title, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: subtitle == null ? null : Text(subtitle!, textAlign: TextAlign.end),
      value: value,
      onChanged: onChanged,
    );
  }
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
