import assert from 'node:assert/strict';
import { adminAnalyticsOverview, adminRetryFailedNotificationPushes } from '../services/api/src/admin.js';
import { logEvent } from '../services/api/src/core.js';

const state = { updates: [], audit: [], logs: [] };

const capturedLogs = [];
const originalConsoleLog = console.log;
console.log = (value) => capturedLogs.push(String(value));
logEvent('info', 'privacy_test', {
  requestId: 'safe-request', component: 'api', operation: 'test',
  token: 'must-not-appear', prompt: 'private-prompt', message: 'private-message',
});
console.log = originalConsoleLog;
assert.equal(capturedLogs.length, 1);
assert.match(capturedLogs[0], /safe-request/);
assert.doesNotMatch(capturedLogs[0], /must-not-appear|private-prompt|private-message/);
const session = {
  id: 'session-monitor-1', student_id: null, staff_user_id: 'staff-monitor-1',
  revoked_at: null, expires_at: '2999-01-01 00:00:00',
};
let role = 'moderator';
const staff = {
  staff_user_id: 'staff-monitor-1', staff_user_id_login: 'monitor',
  staff_email: 'monitor@example.test', staff_display_name: 'Monitor',
  staff_role_id: role, staff_role_name: role, staff_active: 1,
};

function prepare(sql) {
  const item = {
    sql,
    bindings: [],
    bind(...values) { this.bindings = values; return this; },
    async first() {
      if (/FROM sessions WHERE access_token_hash/i.test(sql)) return session;
      if (/FROM staff_users\s+su\s+JOIN roles/i.test(sql)) return { ...staff, staff_role_id: role };
      if (/FROM notification_dispatch_queue q/i.test(sql) && /FCM_DEVICE_TOKEN_INVALID/i.test(sql)) return { count: 1 };
      if (/FROM media_quota/i.test(sql)) return { storageBytes: 1048576, classAUsed: 25, quotaMonth: '2020-01' };
      if (/FROM drive_sync_runs ORDER BY started_at DESC/i.test(sql)) {
        return {
          id: 'sync-1', status: 'success', startedAt: '2026-12-08 07:00:00',
          finishedAt: '2026-12-08 07:00:02', foldersSeen: 4, filesSeen: 12,
          materialsUpserted: 10, materialsDeactivated: 1, errorMessage: null,
        };
      }
      return null;
    },
    async all() {
      let results = [];
      if (/SELECT COUNT\(\*\) AS count FROM sqlite_master/i.test(sql)) {
        results = [{ count: 52 }];
      } else if (/SELECT COUNT\(\*\) AS count FROM/i.test(sql)) {
        results = [{ count: 3 }];
      } else if (/FROM audit_logs/i.test(sql) && /GROUP BY substr/i.test(sql)) {
        results = [{ day: '2026-12-08', count: 4 }];
      } else if (/FROM audit_logs/i.test(sql) && /GROUP BY resource_type/i.test(sql)) {
        results = [{ resource: 'materials', action: 'update', count: 2 }];
      } else if (/FROM auth_audit_events/i.test(sql)) {
        results = [{ event: 'login_failure', count: 1 }];
      } else if (/FROM drive_sync_runs/i.test(sql) && /GROUP BY status/i.test(sql)) {
        results = [{ status: 'success', count: 2 }];
      } else if (/FROM notification_dispatch_queue WHERE channel='push'/i.test(sql)) {
        results = [
          { status: 'pending', count: 2, pendingDue: 1, maxAttempts: 2 },
          { status: 'failed', count: 1, pendingDue: 0, maxAttempts: 8 },
        ];
      } else if (/SELECT COUNT\(\*\) AS count/i.test(sql) && /FROM notification_dispatch_queue q/i.test(sql) && /FCM_DEVICE_TOKEN_INVALID/i.test(sql)) {
        results = [{ count: 1 }];
      } else if (/FROM notification_dispatch_queue q/i.test(sql) && /q.status='failed'/i.test(sql)) {
        results = [{ id: 'push-failed-1', attempts: 8, lastError: 'FCM_HTTP_503', scheduledAt: '2026-12-08 06:00:00', announcementTitle: 'تحديث مهم' }];
      }
      return {
        results,
        meta: { duration: 1.25, rows_read: 12, rows_written: 0 },
      };
    },
    async run() {
      if (/UPDATE notification_dispatch_queue/i.test(sql)) {
        state.updates.push({ sql, bindings: [...this.bindings] });
        return { success: true, meta: { changes: 1 } };
      }
      if (/INSERT INTO audit_logs/i.test(sql)) {
        state.audit.push({ sql, bindings: [...this.bindings] });
      }
      return { success: true, meta: { changes: 1 } };
    },
  };
  return item;
}

const env = {
  CF_ANALYTICS_ACCOUNT_ID: '',
  CF_ANALYTICS_API_TOKEN: '',
  MEDIA_BUCKET: {},
  DB: { prepare },
};
const request = new Request('https://worker.example.test/api/v1/admin/analytics/overview', {
  headers: { authorization: 'Bearer monitor-token' },
});
const ctx = {
  env, request, url: new URL(request.url), path: '/admin/analytics/overview',
  requestId: 'observability-test-request', cors: {},
};

const overviewResponse = await adminAnalyticsOverview(ctx);
assert.equal(overviewResponse.status, 200);
const overview = await overviewResponse.json();
assert.equal(overview.success, true);
assert.equal(overview.data.requestId, ctx.requestId);
assert.equal(overview.data.counts.students, 3);
assert.equal(overview.data.driveSyncLatest.status, 'success');
assert.equal(overview.data.notifications.pushQueue.length, 2);
assert.equal(overview.data.notifications.failedPush[0].lastError, 'FCM_HTTP_503');
assert.equal(overview.data.notifications.retryableFailed, 1);
assert.equal(overview.data.r2Quota.storageBytes, 1048576);
assert.equal(overview.data.r2Quota.classAUsed, 0, 'a prior month counter must not be presented as current-month usage');
assert.ok(overview.data.databaseProbe.observedQueries.length > 0);
assert.equal(overview.data.integrations.r2BucketConfigured, true);

const retryRequest = new Request('https://worker.example.test/api/v1/admin/notifications/dispatch/retry-failed', {
  method: 'POST',
  headers: { authorization: 'Bearer monitor-token', 'content-type': 'application/json' },
  body: JSON.stringify({ limit: 50 }),
});
const retryResponse = await adminRetryFailedNotificationPushes({
  ...ctx,
  request: retryRequest,
  url: new URL(retryRequest.url),
  path: '/admin/notifications/dispatch/retry-failed',
  requestId: 'retry-test-request',
});
assert.equal(retryResponse.status, 200);
const retry = await retryResponse.json();
assert.equal(retry.data.retried, 1);
assert.equal(state.updates.length, 1);
assert.match(state.updates[0].sql, /FCM_DEVICE_TOKEN_INVALID/);
assert.match(state.updates[0].sql, /nd\.active=1/);
assert.match(state.updates[0].sql, /a\.status='published'/);
assert.equal(state.audit.length, 1, 'manual retry should create an audit record');

// Roles that can view analytics but lack notifications.write must not retry queue rows.
role = 'academic_manager';
const forbiddenResponse = await adminRetryFailedNotificationPushes({
  ...ctx,
  request: retryRequest,
  url: new URL(retryRequest.url),
  path: '/admin/notifications/dispatch/retry-failed',
  requestId: 'retry-forbidden-test',
});
assert.equal(forbiddenResponse.status, 403);
assert.equal(state.updates.length, 1, 'unauthorized retry must not change any queue row');

console.log('System observability integration test passed: dashboard diagnostics, Drive status, Push monitoring, R2 quota, bounded safe retry, audit and role authorization.');
