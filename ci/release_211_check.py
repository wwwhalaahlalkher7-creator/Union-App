#!/usr/bin/env python3
"""Focused static integration checks for the TRINEX 2.1.1 work scope."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
student = ROOT / 'apps/student/lib'
app = (student / 'app/app.dart').read_text(encoding='utf-8')
shell = (student / 'shared/widgets/trinex_shell.dart').read_text(encoding='utf-8')
feedback = (student / 'features/feedback/feedback_screen.dart').read_text(encoding='utf-8')
materials = (student / 'features/materials/materials_screen.dart').read_text(encoding='utf-8')
downloads = (student / 'features/materials/downloads_screen.dart').read_text(encoding='utf-8')
runtime = (student / 'data/repositories/material_download_runtime.dart').read_text(encoding='utf-8')
store = (student / 'data/repositories/downloaded_materials_store.dart').read_text(encoding='utf-8')
academic = (ROOT / 'services/api/src/academic.js').read_text(encoding='utf-8')
drive = (ROOT / 'services/api/src/drive.js').read_text(encoding='utf-8')
progress = (ROOT / 'services/api/src/core.js').read_text(encoding='utf-8')
badges = (student / 'shared/widgets/app_feedback.dart').read_text(encoding='utf-8')
viewer = (student / 'features/materials/pdf_material_viewer.dart').read_text(encoding='utf-8')
media_style = (student / 'features/news/media_category_style.dart').read_text(encoding='utf-8')
media = (student / 'features/news/media_card.dart').read_text(encoding='utf-8')
media_detail = (student / 'features/news/content_detail_screen.dart').read_text(encoding='utf-8')
like = (student / 'shared/widgets/like_action_icon.dart').read_text(encoding='utf-8')
comments = (student / 'features/news/content_comments_sheet.dart').read_text(encoding='utf-8')
action_feedback = (student / 'shared/widgets/action_feedback.dart').read_text(encoding='utf-8')
app_feedback = (student / 'shared/widgets/app_feedback.dart').read_text(encoding='utf-8')
chat = (student / 'features/chat/general_chat_screen.dart').read_text(encoding='utf-8')
chat_api = (ROOT / 'services/api/src/chat.js').read_text(encoding='utf-8')
student_api = (ROOT / 'services/api/src/student.js').read_text(encoding='utf-8')
notifications = (student / 'features/notifications/notifications_screen.dart').read_text(encoding='utf-8')
localizations = (student / 'core/localization/app_localizations.dart').read_text(encoding='utf-8')
profile_screen = (student / 'features/student/student_public_profile_screen.dart').read_text(encoding='utf-8')
profile_edit = (student / 'features/student/student_screen.dart').read_text(encoding='utf-8')
profile_covers = (student / 'features/student/profile_covers.dart').read_text(encoding='utf-8')
profile_crop = (student / 'features/student/profile_avatar_crop_dialog.dart').read_text(encoding='utf-8')
profile_repository = (student / 'data/repositories/student_repository.dart').read_text(encoding='utf-8')
profile_model = (ROOT / 'apps/student/lib/data/models/student_profile.dart').read_text(encoding='utf-8')
profile_api = (ROOT / 'services/api/src/student.js').read_text(encoding='utf-8')
profile_public_api = (ROOT / 'services/api/src/public.js').read_text(encoding='utf-8')
profile_migration = (ROOT / 'services/api/migrations/0046_student_public_profile.sql').read_text(encoding='utf-8')
profile_router = (ROOT / 'apps/student/lib/app/router.dart').read_text(encoding='utf-8')
screen_privacy = (student / 'shared/widgets/screen_privacy.dart').read_text(encoding='utf-8')
login_screen = (student / 'features/auth/login_screen.dart').read_text(encoding='utf-8')
register_screen = (student / 'features/auth/register_screen.dart').read_text(encoding='utf-8')
forgot_password_screen = (student / 'features/auth/forgot_password_screen.dart').read_text(encoding='utf-8')
student_account_screen = (student / 'features/settings/student_account_screen.dart').read_text(encoding='utf-8')
student_private_screen = (student / 'features/student/student_screen.dart').read_text(encoding='utf-8')
profile_hero_section = profile_screen.split('class _ProfileHero extends StatelessWidget {', 1)[1].split('class _ProfileMeta extends StatelessWidget {', 1)[0]
private_header_section = student_private_screen.split('Widget _buildProfileHeader({', 1)[1].split('Widget _buildProfileEditor(', 1)[0]

checks = {
    'shake detector runs at app root across route changes': 'accelerometerEventStream(' in app and '_startShakeDetection();' in app and 'accelerometerEventStream' not in shell,
    'shake detector requires strong linear acceleration without a route or timer gate': 'if (linearMagnitude < 20.0) return;' in app and 'if (route' not in app[app.index('void _handleAccelerometerEvent'):app.index('Future<Uint8List?> _captureCurrentScreen')].lower() and 'Timer(' not in app[app.index('void _handleAccelerometerEvent'):app.index('Future<Uint8List?> _captureCurrentScreen')],
    'feedback screenshots and selected images remain in memory without app-created file copies': 'initialAttachmentBytes' in feedback and 'Uint8List.fromList(bytes)' in feedback and 'writeAsBytes' not in feedback and 'getTemporaryDirectory' not in feedback and 'attachmentBytes' in app and 'writeAsBytes' not in app,
    'feedback title hint and image preview actions match requested UX': 'أذكر مشكلتك أو اقتراحك بإختصار' in feedback and "_attachmentBytes == null ? 'إضافة صورة' : 'استبدال الصورة'" in feedback and 'Positioned(\n                      top: 7,\n                      left: 7,' in feedback and 'file.name' not in feedback[feedback.index('if (_attachmentBytes != null)'):feedback.index('else\n                Text(')],
    'runtime download manager is shared across screens': 'class MaterialDownloadRuntime extends ChangeNotifier' in runtime and 'static final MaterialDownloadRuntime instance' in runtime,
    'active download remains separate from widget lifecycle': 'await MaterialBackgroundDownloadService.instance.download(' in materials and 'MaterialDownloadRuntime.instance.update' in materials and 'if (mounted) setState(() => _downloadProgress' in materials,
    'downloads center lists active transfers and completed files': 'tasksForOwner(_ownerKey)' in downloads and 'for (final task in active)' in downloads and 'for (final item in _items)' in downloads,
    'active download open blocked but paused transfer uses server URL': 'isActive(material.id)' in materials and 'isPaused(material.id)' in materials and 'final downloaded = pausedTransfer ? null' in materials,
    'download center exports a copy and confirms swipe deletion': 'exportToPublicDownloads(item)' in downloads and '_confirmDelete(item)' in downloads and '_deleteItem(item)' in downloads and 'details.delta.dx * sign' in downloads,
    'student and Drive index restrict study files to PDF': "lower(trim(COALESCE(m.mime_type, ''))) = 'application/pdf'" in academic and 'isSupportedStudyPdf' in drive and 'activeFiles.filter(isSupportedStudyPdf)' in drive,
    'legacy non-PDF Drive index entries are deactivated': 'const activeSet = new Set(activeDriveIds)' in drive and "!activeSet.has(String(row.drive_file_id || ''))" in drive and 'SET active=0' in drive,
    'PDF progress ignores elapsed reading time': 'activeSeconds = 0' in academic and 'boundedElapsed' not in academic,
    'XP page progress proportional and level progression fixed': 'PDF_MATERIAL_MAX_XP = 60' in progress and 'XP_LEVEL_BASE = 100' in progress and 'Math.floor((percent * PDF_MATERIAL_MAX_XP) / 100)' in academic,
    'badge toast uses the badge palette and icon': 'showBadge' in badges and 'primaryContainer' in badges and 'onPrimaryContainer' in badges and 'Icons.workspace_premium_rounded' in viewer,
    'media taxonomy is localized and category chip appears on cards and details': all(key in media_style for key in ["type == 'news'", "type == 'achievement'", 'knownActivities']) and 'MediaCategoryChip' in media and 'MediaCategoryChip' in media_detail,
    'like animation is bound to the icon rather than screen overlay': 'ScaleTransition' in like or 'AnimatedScale' in like,
    'comment and reply actions have no extra visual or haptic effect': 'ActionFeedback.show' not in comments and 'ActionFeedbackType.comment' in action_feedback and 'ActionFeedbackType.reply' in action_feedback,
    'bottom feedback pauses for software keyboard insets': 'viewInsetsOf(context).bottom' in app_feedback and '_pauseTimer' in app_feedback and '_resumeTimer' in app_feedback,
    'chat has sender grouping and localized date separators': 'groupedWithPrevious' in chat and 'groupedWithNext' in chat and '_dateSeparatorLabel' in chat,
    'chat message API resolves each sender avatar URL from the current profile avatar key': 's.profile_avatar_key AS profileAvatarKey' in chat_api and 'mediaUrlFor(ctx, profileAvatarKey)' in chat_api and 'avatarUrl: profileAvatarKey' in chat_api and 'NetworkImage(avatarUrl)' in chat and '_initial(name)' in chat,
    'network images use memory cache only and no persistent image-cache packages': 'Image.network(' in (student / 'shared/widgets/app_network_image.dart').read_text(encoding='utf-8') and 'CachedNetworkImage' not in (student / 'shared/widgets/app_network_image.dart').read_text(encoding='utf-8') and 'cached_network_image:' not in (ROOT / 'apps/student/pubspec.yaml').read_text(encoding='utf-8') and 'flutter_cache_manager:' not in (ROOT / 'apps/student/pubspec.yaml').read_text(encoding='utf-8'),
    'public media uses Cloudflare Workers Cache while API data remains non-cacheable': '[cache]' in (ROOT / 'services/api/wrangler.toml').read_text(encoding='utf-8') and 'enabled = true' in (ROOT / 'services/api/wrangler.toml').read_text(encoding='utf-8') and 'public, max-age=86400' in (ROOT / 'services/api/src/media.js').read_text(encoding='utf-8') and "'cache-control': 'no-store'" in (ROOT / 'services/api/src/core.js').read_text(encoding='utf-8') and '"wrangler": "^4.69.0"' in (ROOT / 'services/api/package.json').read_text(encoding='utf-8'),
    'previous device image disk cache is removed once without blocking startup': 'unawaited(_cleanupLegacyImageDiskCache())' in app and 'getTemporaryDirectory()' in app and 'trinexStudentImages' in app and 'legacyImageDiskCacheCleared' in (ROOT / 'apps/student/lib/core/storage/app_preferences.dart').read_text(encoding='utf-8') and 'delete(recursive: true)' in app,
    'profile image selection and cropping remain byte-based without app file writes': 'withData: true' in profile_edit and 'Image.memory(_pendingAvatar!' in profile_edit and 'FlutterImageCompress.compressWithList(' in profile_crop and 'onScaleStart:' in profile_crop and 'onScaleUpdate:' in profile_crop and 'writeAsBytes' not in profile_edit and 'File(' not in profile_crop,
    'chat sends optimistically from the composer with an entry slide, rotating pending clock and retry state': "'_localSendState': 'queued'" in chat and 'AnimatedSlide(' in chat and 'RotationTransition(' in chat and 'Icons.schedule_rounded' in chat and '_retryOutgoingMessages' in chat,
    'chat sends in a bounded FIFO queue, caps pending items and respects the 5-per-15-second quota': 'math.min(5, availableSlots)' in chat and '_outgoingQueue.length >= 10' in chat and 'confirmed.length > 100' in chat and 'Duration(seconds: 15)' in chat and '_flushingSendQueue' in chat,
    'chat refreshes incrementally instead of repeatedly downloading the full window': 'Duration(seconds: 8)' in chat and 'afterMessageId: cursor' in chat and '_lastServerMessageId' in chat,
    'chat uses atomic idempotent batch API and stable server sequence ordering': '/api/v1/chat/messages/batch' in (student / 'data/repositories/general_chat_repository.dart').read_text(encoding='utf-8') and 'INSERT OR IGNORE INTO public_chat_messages' in chat_api and 'MAX(sequence)' in chat_api and 'ORDER BY m.sequence' in chat_api,
    'chat deletion policy is 12 hours for students and unrestricted for moderators': 'const Duration(hours: 12)' in chat and "created_at >= datetime('now','-12 hours')" in chat_api and 'if (_isModerator) return true' in chat,
    'chat reports notify moderators and route to message': 'student_chat_report_notifications' in chat_api and 'notification_category' in student_api and "context.push('/general-chat?messageId=" in notifications,
    'chat highlight fades for one second and quoted message navigates': 'Duration(milliseconds: 1000)' in chat and '_jumpToMessage(targetId)' in chat,
    'message deletion uses local shatter effect': '_MessageShatterEffect' in chat and '_MessageShatterPainter' in chat and 'milliseconds: 440' in chat,
    'chat report notifications localized in all supported locales': all(key in localizations for key in ['chatReportNotificationTitle', 'chatReportNotificationBody']),
    'profile uses bundled stable cover IDs and local images': all(f"id: '{cover}'" in profile_covers and (ROOT / f'apps/student/assets/images/profile_covers/{cover}.webp').is_file() for cover in ['blueprint', 'emerald', 'sunset', 'violet', 'sand', 'ocean', 'graphite', 'olive']),
    # The public profile intentionally keeps the original full-bleed layout
    # from the reference screen: a 174px cover with a 116px avatar anchored at
    # the bottom of a 218px hero (72px overlap). The private profile uses the
    # same cover/avatar composition inside its editable rounded card: a 226px
    # cover and a 132px avatar starting at 164px (62px overlap). Verify the
    # actual geometry rather than stale negative-bottom literals from an older
    # card-based public-profile implementation.
    'profile surfaces use the same cover-and-overlapping-avatar layout': (
        'ProfileCoverImage(coverId: coverId)' in profile_screen
        and 'height: 218' in profile_hero_section
        and 'height: 174' in profile_hero_section
        and 'alignment: Alignment.bottomCenter' in profile_hero_section
        and 'bottom: 0' in profile_hero_section
        and 'width: 116' in profile_hero_section
        and 'height: 116' in profile_hero_section
        and 'ProfileCoverImage(coverId: coverId)' in private_header_section
        and 'height: 226' in private_header_section
        and 'top: 164' in private_header_section
        and 'width: 132' in private_header_section
        and 'height: 132' in private_header_section
        and 'SharePlus.instance.share' in profile_screen
    ),
    'profile editing is embedded in the student profile instead of navigating away': '_isEditing = true' in profile_edit and '_buildProfileEditor' in profile_edit and 'context.push<bool>(' not in profile_edit and 'PopScope<Object?>' in profile_edit and '/student/profile/:id/edit' not in profile_router,
    'separate student profile editor route and screen are removed': 'StudentProfileEditScreen' not in profile_router and '/student/profile/:id/edit' not in profile_router and not (student / 'features/student/student_profile_edit_screen.dart').exists(),
    'avatar crop supports pinch zoom and drag while producing optimized WebP': 'img.bakeOrientation' in profile_crop and 'onScaleStart:' in profile_crop and 'onScaleUpdate:' in profile_crop and '_clampOffset' in profile_crop and 'width: 512' in profile_crop and 'height: 512' in profile_crop and 'CompressFormat.webp' in profile_crop and 'keepExif: false' in profile_crop and '512 * 1024' in profile_crop,
    'profile client sends optional avatar and all profile fields in one PATCH': "'/api/v1/student/profile'" in profile_repository and 'avatarWebpBase64' in profile_repository and 'patchJson' in profile_repository and 'postMultipartBytes' not in profile_repository,
    'profile API stores optional WebP avatar in the same authenticated update': 'avatarWebpBase64' in profile_api and 'studentAuth(ctx)' in profile_api and "!== 'WEBP'" in profile_api and 'PROFILE_AVATAR_MAX_BYTES' in profile_api and 'DB.batch([' in profile_api and 'profile_avatar_key = ?' in profile_api,
    'profile public API hides university number from other students and applies privacy flags': 'studentAuth(ctx)' in profile_public_api and 'serializeStudentProfile(ctx, row, viewer.session.student_id)' in profile_public_api and '...(own ? {' in profile_api and "'profile_department_public'" in profile_api,
    'profile migration adds privacy fields and avatar/cover references': all(column in profile_migration for column in ['profile_bio', 'profile_location', 'profile_cover_id', 'profile_avatar_key', 'profile_bio_public', 'profile_location_public', 'profile_department_public', 'profile_semester_public']),
    'no personal preferences or interests are added to the profile editor': all(term not in profile_edit.lower() for term in ['interest', 'preference', 'hobby', 'skill']),
    'capture blocking is conditional and reference-counted': 'final bool enabled' in screen_privacy and 'didUpdateWidget' in screen_privacy and '_activeLeases' in screen_privacy and '_syncLease(widget.enabled)' in screen_privacy,
    'capture blocking is enabled only when a password is revealed': 'enabled: !_obscurePassword' in login_screen and 'enabled: !_obscurePassword || !_obscureConfirm' in register_screen and 'enabled: _sent && (!_hidePassword || !_hideConfirm)' in forgot_password_screen and 'enabled: !_hideCurrent || !_hideNew || !_hideConfirm' in student_account_screen,
    'capture blocking is no longer attached to general route wrappers': 'ScreenPrivacy' not in profile_router and 'ScreenPrivacy(' not in profile_screen and 'ScreenPrivacy(' not in student_private_screen,
    'chat bubbles wrap their text and cap width below three quarters': 'maxWidth: MediaQuery.sizeOf(context).width * .70' in chat and 'widthFactor: 1' in chat and 'maxWidth: MediaQuery.sizeOf(context).width * .66' in chat,
    'chat opens own private file and other students public profiles': "if (id == _studentId) {\n      context.push('/student');" in chat and "context.push('/student/profile/${Uri.encodeComponent(id)}?name=" in chat,
    'private student file supports inline edit, cancel and one disabled-until-changed save': '_beginEditing' in student_private_screen and '_cancelEditing' in student_private_screen and '_hasUnsavedChanges' in student_private_screen and '_saveProfile' in student_private_screen and 'Icons.save_outlined' in student_private_screen and 'Icons.camera_alt_rounded' in student_private_screen and 'avatarBytes: _pendingAvatar' in student_private_screen and "context.push('/account-settings')" in student_private_screen,
    'account details page is labelled as account settings': "l10n.t('accountSettings')" in student_account_screen,
    'profile editor previews unsaved draft with privacy and avatar settings': "..['previewAvatarBytes'] = _pendingAvatar" in profile_edit and "?preview=1" in profile_edit and "..['privacy'] = <String, bool>" in profile_edit,
    'preview route receives draft and applies owner visibility rules': "state.uri.queryParameters['preview'] == '1'" in profile_router and 'previewProfile:' in profile_router and "previewAsOthers && privacy['department'] != true" in profile_screen and "final studentNumber = previewAsOthers" in profile_screen and "final studentNumber = previewAsOthers\n              ? ''" in profile_screen,
    'public profile navigation is limited to general chat and local draft preview': "context.push('/student/profile/${Uri.encodeComponent(id)}?name=" in chat and "?preview=1" in profile_edit and "'/student/profile/" not in comments,
}

failed = [label for label, passed in checks.items() if not passed]
for label, passed in checks.items():
    print(f"{'PASS' if passed else 'FAIL'}: {label}")
if failed:
    print(f'2.1.1 focused checks failed: {len(failed)}')
    sys.exit(1)
print(f'2.1.1 focused integration check passed: {len(checks)} checks.')
