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

checks = {
    'shake detector runs at app root across route changes': 'accelerometerEventStream(' in app and '_startShakeDetection();' in app and 'accelerometerEventStream' not in shell,
    'shake detector requires strong linear acceleration without a route or timer gate': 'if (linearMagnitude < 20.0) return;' in app and 'if (route' not in app[app.index('void _handleAccelerometerEvent'):app.index('Future<String?> _captureCurrentScreen')].lower() and 'Timer(' not in app[app.index('void _handleAccelerometerEvent'):app.index('Future<String?> _captureCurrentScreen')],
    'feedback attachment cache is temporary and cleaned on page exit or app restart': 'getTemporaryDirectory()' in feedback and 'trinex_feedback_attachments' in feedback and '_cleanupStaleAttachmentCache' in feedback and '_deleteCachedAttachment()' in feedback and '_cleanupAbandonedFeedbackAttachments' in app,
    'feedback title hint and image preview actions match requested UX': 'أذكر مشكلتك أو اقتراحك بإختصار' in feedback and "_attachmentBytes == null ? 'إضافة صورة' : 'استبدال الصورة'" in feedback and 'Positioned(\n                      top: 7,\n                      left: 7,' in feedback and 'file.name' not in feedback[feedback.index('if (_attachmentBytes != null)'):feedback.index('else\n                Text(')],
    'runtime download manager is shared across screens': 'class MaterialDownloadRuntime extends ChangeNotifier' in runtime and 'static final MaterialDownloadRuntime instance' in runtime,
    'active download remains separate from widget lifecycle': 'waitUntilResumed' in materials and 'MaterialDownloadRuntime.instance.update' in materials and 'if (mounted) setState' in materials,
    'downloads center lists active transfers and completed files': 'tasksForOwner(_ownerKey)' in downloads and 'for (final task in active)' in downloads and 'for (final item in _items)' in downloads,
    'active download open blocked but paused transfer uses server URL': 'isActive(material.id)' in materials and 'isPaused(material.id)' in materials and 'final downloaded = pausedTransfer ? null' in materials,
    'download center exports a copy and confirms swipe deletion': 'exportToPublicDownloads(item)' in downloads and '_confirmDelete(item)' in downloads and '_deleteItem(item)' in downloads and 'details.delta.dx * sign' in downloads,
    'student and Drive index restrict study files to PDF': "lower(trim(COALESCE(m.mime_type, ''))) = 'application/pdf'" in academic and 'isSupportedStudyPdf' in drive and 'studyFiles = index.files.filter(isSupportedStudyPdf)' in drive,
    'legacy non-PDF Drive index entries are deactivated': 'activeSet.has(row.drive_file_id)' in drive and 'SET active=0' in drive,
    'PDF progress ignores elapsed reading time': 'activeSeconds = 0' in academic and 'boundedElapsed' not in academic,
    'XP page progress proportional and level progression fixed': 'PDF_MATERIAL_MAX_XP = 60' in progress and 'XP_LEVEL_BASE = 100' in progress and 'Math.floor((percent * PDF_MATERIAL_MAX_XP) / 100)' in academic,
    'badge toast uses the badge palette and icon': 'showBadge' in badges and 'primaryContainer' in badges and 'onPrimaryContainer' in badges and 'Icons.workspace_premium_rounded' in viewer,
    'media taxonomy is localized and category chip appears on cards and details': all(key in media_style for key in ["type == 'news'", "type == 'achievement'", 'knownActivities']) and 'MediaCategoryChip' in media and 'MediaCategoryChip' in media_detail,
    'like animation is bound to the icon rather than screen overlay': 'ScaleTransition' in like or 'AnimatedScale' in like,
    'comment and reply actions have no extra visual or haptic effect': 'ActionFeedback.show' not in comments and 'ActionFeedbackType.comment' in action_feedback and 'ActionFeedbackType.reply' in action_feedback,
    'bottom feedback pauses for software keyboard insets': 'viewInsetsOf(context).bottom' in app_feedback and '_pauseTimer' in app_feedback and '_resumeTimer' in app_feedback,
    'chat has sender grouping and localized date separators': 'groupedWithPrevious' in chat and 'groupedWithNext' in chat and '_dateSeparatorLabel' in chat,
    'chat supports future avatar URL with initials fallback': 'avatarUrl' in chat and 'NetworkImage(avatarUrl)' in chat and '_initial(name)' in chat,
    'chat deletion policy is 12 hours for students and unrestricted for moderators': 'const Duration(hours: 12)' in chat and "created_at >= datetime('now','-12 hours')" in chat_api and 'if (_isModerator) return true' in chat,
    'chat reports notify moderators and route to message': 'student_chat_report_notifications' in chat_api and 'notification_category' in student_api and "context.push('/general-chat?messageId=" in notifications,
    'chat highlight fades for one second and quoted message navigates': 'Duration(milliseconds: 1000)' in chat and '_jumpToMessage(targetId)' in chat,
    'message deletion uses local shatter effect': '_MessageShatterEffect' in chat and '_MessageShatterPainter' in chat and 'milliseconds: 440' in chat,
    'chat report notifications localized in all supported locales': all(key in localizations for key in ['chatReportNotificationTitle', 'chatReportNotificationBody']),
}

failed = [label for label, passed in checks.items() if not passed]
for label, passed in checks.items():
    print(f"{'PASS' if passed else 'FAIL'}: {label}")
if failed:
    print(f'2.1.1 focused checks failed: {len(failed)}')
    sys.exit(1)
print(f'2.1.1 focused integration check passed: {len(checks)} checks.')
