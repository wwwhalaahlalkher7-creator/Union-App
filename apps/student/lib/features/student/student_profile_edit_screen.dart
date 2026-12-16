import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/app_dependencies.dart';
import '../../core/localization/app_localizations.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/app_feedback.dart';
import '../../shared/widgets/app_network_image.dart';
import '../../shared/widgets/app_state_view.dart';
import 'profile_avatar_crop_dialog.dart';
import 'profile_covers.dart';

class StudentProfileEditScreen extends StatefulWidget {
  const StudentProfileEditScreen({super.key, required this.studentId});

  final String studentId;

  @override
  State<StudentProfileEditScreen> createState() => _StudentProfileEditScreenState();
}

class _StudentProfileEditScreenState extends State<StudentProfileEditScreen> {
  final _bioController = TextEditingController();
  final _locationController = TextEditingController();
  Map<String, dynamic> _profile = const {};
  String _coverId = 'blueprint';
  String _avatarUrl = '';
  Uint8List? _pendingAvatar;
  bool _showBio = true;
  bool _showLocation = false;
  bool _showDepartment = true;
  bool _showSemester = true;
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;
  bool _choosingAvatar = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _bioController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadFailed = false;
      });
    }
    try {
      final profile = await AppDependencies.instance.student.profileDetails();
      if (!mounted) return;
      if ((profile['studentId'] ?? '').toString() != widget.studentId) {
        throw StateError('A student can edit only their own profile.');
      }
      final privacy = profile['privacy'] is Map
          ? Map<String, dynamic>.from(profile['privacy'] as Map)
          : const <String, dynamic>{};
      setState(() {
        _profile = profile;
        _bioController.text = (profile['bio'] ?? '').toString();
        _locationController.text = (profile['location'] ?? '').toString();
        _coverId = (profile['coverId'] ?? 'blueprint').toString();
        _avatarUrl = (profile['avatarUrl'] ?? '').toString();
        _showBio = privacy['bio'] != false;
        _showLocation = privacy['location'] == true;
        _showDepartment = privacy['department'] != false;
        _showSemester = privacy['semester'] != false;
        _loading = false;
        _loadFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  Future<void> _chooseCover() async {
    final selected = await ProfileCoverPicker.show(context, _coverId);
    if (!mounted || selected == null || selected == _coverId) return;
    setState(() => _coverId = selected);
  }

  Future<void> _chooseAvatar() async {
    if (_choosingAvatar || _saving) return;
    setState(() => _choosingAvatar = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
        withData: true,
      );
      if (!mounted || result == null || result.files.isEmpty) return;
      final file = result.files.single;
      final bytes = file.bytes;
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

  Future<void> _previewAsOthers() async {
    if (_loading || _saving) return;
    final draft = Map<String, dynamic>.from(_profile)
      ..['bio'] = _bioController.text.trim()
      ..['location'] = _locationController.text.trim()
      ..['coverId'] = _coverId
      ..['privacy'] = <String, bool>{
        'bio': _showBio,
        'location': _showLocation,
        'department': _showDepartment,
        'semester': _showSemester,
      }
      ..['isOwnProfile'] = true
      ..['previewAvatarBytes'] = _pendingAvatar;
    await context.push(
      '/student/profile/${Uri.encodeComponent(widget.studentId)}?preview=1',
      extra: draft,
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _saving = true);
    try {
      // Upload first. The API stores the new object and updates the DB pointer
      // before deleting the previous avatar, so a failed upload keeps the old
      // image intact.
      if (_pendingAvatar != null) {
        final savedAvatar = await AppDependencies.instance.student.uploadProfileAvatar(_pendingAvatar!);
        _avatarUrl = (savedAvatar['avatarUrl'] ?? '').toString();
        _pendingAvatar = null;
      }

      await AppDependencies.instance.student.updateProfile({
        'bio': _bioController.text.trim(),
        'location': _locationController.text.trim(),
        'coverId': _coverId,
        'showBio': _showBio,
        'showLocation': _showLocation,
        'showDepartment': _showDepartment,
        'showSemester': _showSemester,
      });
      if (!mounted) return;
      AppFeedback.show(context, message: l10n.t('profileSaved'), type: AppFeedbackType.success);
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      AppFeedback.show(context, message: l10n.t('profileSaveFailed'), type: AppFeedbackType.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('profileEdit')),
        actions: [
          TextButton(
            onPressed: _loading || _saving ? null : _save,
            child: Text(_saving ? l10n.t('profileSaving') : l10n.t('profileSave')),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadFailed
              ? AppStateView.error(
                  icon: Icons.person_off_outlined,
                  message: l10n.t('profileLoadFailed'),
                  retry: _loadProfile,
                )
              : ListView(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 32),
              children: [
                OutlinedButton.icon(
                  onPressed: _saving ? null : _previewAsOthers,
                  icon: const Icon(Icons.visibility_outlined),
                  label: Text(l10n.t('profilePreviewAsOthers')),
                ),
                const SizedBox(height: 14),
                Text(
                  l10n.t('profileVisualIdentity'),
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(height: 126, child: ProfileCoverImage(coverId: _coverId)),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _chooseCover,
                  icon: const Icon(Icons.wallpaper_outlined),
                  label: Text(l10n.t('profileChooseCover')),
                ),
                const SizedBox(height: 16),
                Center(
                  child: Column(
                    children: [
                      Container(
                        width: 112,
                        height: 112,
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.surface,
                          border: Border.all(color: colors.outlineVariant),
                        ),
                        child: ClipOval(
                          child: _pendingAvatar != null
                              ? Image.memory(_pendingAvatar!, fit: BoxFit.cover)
                              : _avatarUrl.isEmpty
                                  ? ColoredBox(
                                      color: colors.primaryContainer,
                                      child: Icon(Icons.person_rounded, size: 58, color: colors.onPrimaryContainer),
                                    )
                                  : AppNetworkImage(
                                      _avatarUrl,
                                      fit: BoxFit.cover,
                                      maxCacheWidth: 720,
                                      errorBuilder: (_) => ColoredBox(
                                        color: colors.primaryContainer,
                                        child: Icon(Icons.person_rounded, size: 58, color: colors.onPrimaryContainer),
                                      ),
                                    ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _saving || _choosingAvatar ? null : _chooseAvatar,
                        icon: _choosingAvatar
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.photo_camera_outlined),
                        label: Text(l10n.t('profileChangeAvatar')),
                      ),
                      Text(
                        l10n.t('profileAvatarStorageHint'),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  l10n.t('profileInformation'),
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                AppCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      TextField(
                        controller: _bioController,
                        minLines: 2,
                        maxLines: 4,
                        maxLength: 180,
                        decoration: InputDecoration(
                          labelText: l10n.t('profileBio'),
                          hintText: l10n.t('profileBioHint'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _locationController,
                        maxLength: 100,
                        decoration: InputDecoration(
                          labelText: l10n.t('profileLocation'),
                          hintText: l10n.t('profileLocationHint'),
                          prefixIcon: const Icon(Icons.location_on_outlined),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  l10n.t('profilePrivacy'),
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Column(
                    children: [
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
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  l10n.t('profileAcademicDetails'),
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                AppCard(
                  child: Column(
                    children: [
                      _ReadOnlyProfileRow(
                        label: l10n.t('profileDepartment'),
                        value: (_profile['departmentName'] ?? '—').toString(),
                      ),
                      const Divider(height: 1),
                      _ReadOnlyProfileRow(
                        label: l10n.t('profileSemester'),
                        value: (_profile['semesterName'] ?? l10n.t('semesterNotSet')).toString(),
                      ),
                      const Divider(height: 1),
                      _ReadOnlyProfileRow(
                        label: l10n.t('studentNumber'),
                        value: (_profile['studentNumber'] ?? '—').toString(),
                        subtitle: l10n.t('profileNumberPrivateHint'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _PrivacySwitch extends StatelessWidget {
  const _PrivacySwitch({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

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

class _ReadOnlyProfileRow extends StatelessWidget {
  const _ReadOnlyProfileRow({required this.label, required this.value, this.subtitle});

  final String label;
  final String value;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, textAlign: TextAlign.end, style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant)),
          const SizedBox(height: 3),
          Text(value, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800)),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(subtitle!, textAlign: TextAlign.end, style: TextStyle(fontSize: 10, color: colors.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}
