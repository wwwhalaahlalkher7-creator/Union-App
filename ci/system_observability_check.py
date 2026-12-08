from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
core = (ROOT / 'services/api/src/core.js').read_text(encoding='utf-8')
admin = (ROOT / 'services/api/src/admin.js').read_text(encoding='utf-8')
router = (ROOT / 'services/api/src/index.js').read_text(encoding='utf-8')
drive = (ROOT / 'services/api/src/drive.js').read_text(encoding='utf-8')
scheduler = (ROOT / 'services/api/src/scheduler.js').read_text(encoding='utf-8')
analytics = (ROOT / 'apps/admin/lib/src/features/analytics/analytics_page.dart').read_text(encoding='utf-8')
shell = (ROOT / 'apps/admin/lib/src/shell.dart').read_text(encoding='utf-8')

checks = {
    'structured logs use an allow-list and avoid request payload fields': all(token in core for token in ('STRUCTURED_LOG_FIELDS', 'export function logEvent', 'requestId')) and 'request.body' not in core[core.index('export function logEvent'):core.index('export function headers')],
    'request failures and scheduler outcomes use structured correlation logs': all(token in router for token in ('api_request_failed', 'scheduler_hourly_recovery_failed', 'push_dispatch_completed')) and 'requestId' in router,
    'Drive reconciliation emits structured success and failure events': all(token in drive for token in ('drive_sync_completed', 'drive_sync_failed', 'syncId', 'durationMs')),
    'scheduler emits structured completion and failure events': all(token in scheduler for token in ('scheduler_alarm_completed', 'scheduler_alarm_failed')),
    'analytics response includes Drive details, Push delivery, D1 diagnostics and app-managed R2 quota': all(token in admin for token in ('driveSyncLatest', 'pushQueue', 'failedPush', 'retryableFailed', 'observedQueries', 'r2Quota', 'storageBytes', 'classAUsed')),
    'failed Push retry excludes invalid tokens and checks active devices and published announcements': all(token in admin for token in ("export async function adminRetryFailedNotificationPushes", 'FCM_DEVICE_TOKEN_INVALID', 'nd.active=1', "a.status='published'", "'notifications.write'")),
    'retry endpoint is explicitly routed and protected by backend authorization': "path === '/admin/notifications/dispatch/retry-failed'" in router and 'adminRetryFailedNotificationPushes' in router,
    'admin analytics UI renders Drive, Push, D1 and R2 operational indicators': all(token in analytics for token in ('حالة آخر مزامنة Google Drive', 'توصيل الإشعارات — Push', 'فحص D1 التشخيصي', 'استهلاك وسعة R2 المدارة من التطبيق')),
    'notification retry control is restricted to super-admin and moderator roles in the UI': all(token in shell for token in ('canRetryNotifications', 'AdminPermissions.superAdmin', 'AdminPermissions.moderator')),
}

failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(('PASS' if passed else 'FAIL') + ' ' + name)
if failed:
    raise SystemExit('SYSTEM OBSERVABILITY CHECK FAILED: ' + '; '.join(failed))
print('SYSTEM OBSERVABILITY CHECK PASSED')
