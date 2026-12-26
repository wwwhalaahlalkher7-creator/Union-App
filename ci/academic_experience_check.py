#!/usr/bin/env python3
"""Static integration checks for the subject workspace and local lecture reminders."""
from pathlib import Path
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
student = ROOT / 'apps/student/lib'

router = (student / 'app/router.dart').read_text(encoding='utf-8')
subject = (student / 'features/materials/subject_details_screen.dart').read_text(encoding='utf-8')
materials = (student / 'features/materials/materials_screen.dart').read_text(encoding='utf-8')
schedule = (student / 'features/schedule/schedule_screen.dart').read_text(encoding='utf-8')
academic_api = (ROOT / 'services/api/src/academic.js').read_text(encoding='utf-8')
settings = (student / 'features/settings/settings_screen.dart').read_text(encoding='utf-8')
preferences = (student / 'features/notifications/notification_preferences_screen.dart').read_text(encoding='utf-8')
push = (student / 'core/notifications/push_notification_service.dart').read_text(encoding='utf-8')
planner = (student / 'core/notifications/lecture_reminder_planner.dart').read_text(encoding='utf-8')
repository = (student / 'data/repositories/notifications_repository.dart').read_text(encoding='utf-8')
api_client = (student / 'core/network/api_client.dart').read_text(encoding='utf-8')
localizations = (student / 'core/localization/app_localizations.dart').read_text(encoding='utf-8')
activity = (ROOT / 'apps/student/android/app/src/main/kotlin/com/leoassociation/app/MainActivity.kt').read_text(encoding='utf-8')
manifest_path = ROOT / 'apps/student/android/app/src/main/AndroidManifest.xml'
manifest = ET.parse(manifest_path).getroot()

checks = {
    'subject route': "path: '/materials/subject/:subjectId'" in router,
    'subject workspace fetches materials': 'deps.materials.list(semesterId: semesterId, subjectId: widget.subjectId)' in subject,
    'subject workspace fetches exams': 'deps.materials.exams(semesterId: semesterId, subjectId: widget.subjectId)' in subject,
    'subject workspace fetches schedule and progress': 'deps.schedule.getSchedule(semesterId: semesterId)' in subject and 'deps.progress.getProgress()' in subject,
    'subject workspace can open Eino': "context.push('/eino?from=subject'" in subject,
    'materials link to subject workspace': ("'/materials/subject/${Uri.encodeComponent(groups.entries.elementAt(groupIndex).key)}?semesterId=" in materials and "!groups.entries.elementAt(groupIndex).key.startsWith('name:')" in materials),
    'lecture card links to subject': bool(re.search(r"context\.push\(\s*'/materials/subject/\$\{Uri\.encodeComponent\(item\.subjectId!\)\}\?semesterId=", schedule)),
    'weekly schedule defaults to a full Sunday-to-Saturday strip': 'ScheduleCalendar.week(_selectedDate)' in schedule and 'List<DateTime>.generate(\n      7,' in (student / 'features/schedule/schedule_calendar.dart').read_text(encoding='utf-8'),
    'monthly schedule calendar supports selecting dated cells': 'ScheduleCalendar.monthGrid(_visibleMonth)' in schedule and 'GridView.builder(' in schedule,
    'monthly calendar shows clean date cells without lecture markers': 'hasLectures' not in schedule and 'Positioned(' not in schedule[schedule.index('class _MonthGrid'):schedule.index('class _EmptySchedule')],
    'lecture cards show only room and lecturer as details': 'item.subjectCode' not in schedule[schedule.index('class _Lecture'):],
    'subject details hide the internal subject identifier': 'Text(code,' not in subject and 'subjectCode' in subject,
    'student API responses keep raw Drive identifiers private': 'delete row.drive_file_id;' in academic_api and 'delete row.drive_url;' in academic_api and 'drive_file_id' not in academic_api[academic_api.index('export async function schedule'):academic_api.index('export async function progress')],
    'lecture card shows localized 12-hour times': 'ScheduleCalendar.formatTime(' in schedule and "l10n.t('scheduleAm')" in schedule and "l10n.t('schedulePm')" in schedule,
    'selected day has a dedicated empty state': "l10n.t('scheduleNoLecturesForDate'" in schedule,
    'calendar helpers cover Sunday/Saturday and month-grid dates': 'daySaturday' in localizations and 'schedule_calendar_test.dart' in str(ROOT / 'apps/student/test/schedule_calendar_test.dart'),
    'notification preferences route': "path: '/notification-preferences'" in router,
    'settings links notification preferences': "context.push('/notification-preferences')" in settings,
    'repository reads preferences': "'/api/v1/student/notification-preferences'" in repository,
    'repository updates preferences with PATCH': 'patchJson(' in repository,
    'API client exposes PATCH': "_request('PATCH'" in api_client,
    'planner subtracts lead time': 'lecture.subtract(leadTime)' in planner,
    'planner handles Sunday zero': 'apiWeekday == 0 ? DateTime.sunday : apiWeekday' in planner,
    'weekly notification repeat': 'DateTimeComponents.dayOfWeekAndTime' in push,
    'avoids exact alarm permission': 'AndroidScheduleMode.inexactAllowWhileIdle' in push,
    'reads device timezone': 'getTimeZoneId' in activity and "MethodChannel('app.trinex/system')" in push,
    'sets explicit local timezone': 'tz.setLocalLocation(location)' in push,
    'permission state is checked': 'areNotificationsEnabled()' in push,
    'reminders cancelled on logout': 'await cancelLectureReminders();' in push,
    'disable reminders cancels locally without schedule fetch': 'if (!saved.lectureReminders)' in preferences and 'await PushNotificationService.instance.cancelLectureReminders();' in preferences,
    'schedule refresh does not access context after dispose': 'if (!mounted) return data;' in schedule,
}
failed = [name for name, passed in checks.items() if not passed]
if failed:
    raise SystemExit('Academic experience checks failed: ' + ', '.join(failed))

android_ns = '{http://schemas.android.com/apk/res/android}'
permissions = {node.attrib.get(android_ns + 'name') for node in manifest.findall('uses-permission')}
application = manifest.find('application')
receivers = {node.attrib.get(android_ns + 'name') for node in application.findall('receiver')}
if 'android.permission.RECEIVE_BOOT_COMPLETED' not in permissions:
    raise SystemExit('Missing RECEIVE_BOOT_COMPLETED permission')
if 'com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver' not in receivers:
    raise SystemExit('Missing scheduled notification receiver')
if 'com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver' not in receivers:
    raise SystemExit('Missing scheduled notification boot receiver')
if 'android.permission.SCHEDULE_EXACT_ALARM' in permissions or 'android.permission.USE_EXACT_ALARM' in permissions:
    raise SystemExit('Exact alarm permission must not be requested by inexact reminders')

repository = (ROOT / 'apps/student/lib/data/repositories/notifications_repository.dart').read_text()
preferences_screen = (ROOT / 'apps/student/lib/features/notifications/notification_preferences_screen.dart').read_text()
if 'body: {key: value}' not in repository or 'updatePreference(key, value)' not in preferences_screen:
    raise SystemExit('Notification preferences must submit only the changed key to avoid stale cross-device overwrites')

required_keys = {
    'subjectPageTitle', 'subjectMaterials', 'subjectExams', 'subjectCompleted', 'subjectProgress',
    'month', 'daySaturday', 'previousWeek', 'nextWeek', 'previousMonth', 'nextMonth',
    'scheduleNoLecturesForDate', 'scheduleAm', 'schedulePm',
    'subjectSchedule', 'lastUpdated', 'askEinoAboutSubject', 'openSubjectPage', 'savedFiles',
    'notificationPreferences', 'notificationPreferencesHelp', 'notificationAnnouncements',
    'notificationNews', 'notificationEvents', 'notificationAchievements', 'notificationAcademic',
    'lectureReminders', 'lectureRemindersTenMinutes', 'lectureReminderTitle',
    'lectureStartsInTenMinutes', 'notificationPermissionRequired', 'notificationPreferencesSaved',
}
for language in ('ar', 'en', 'fr'):
    match = re.search(rf"'{language}':\s*\{{(.*?)(?=\n\s*'\w+':\s*\{{|\n\s*\}}[,\n])", localizations, re.S)
    if not match:
        raise SystemExit(f'Missing localization map: {language}')
    missing = sorted(key for key in required_keys if f"'{key}'" not in match.group(1))
    if missing:
        raise SystemExit(f'{language} localization keys missing: {missing}')

print(f'Academic experience check passed: {len(checks)} integration checks, Android manifest, and {len(required_keys)} keys × 3 locales')
