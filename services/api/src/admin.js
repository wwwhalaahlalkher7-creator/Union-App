import {
  headers, json, ok, databaseErrorResponse, error, parseJson, clampInt, queryAll, queryOne, rowMap,
  parseJsonValue, currentQuotaMonth, bearer, timingSafeEqualHex, makeId, sqlValue, positiveInt,
  PUBLIC_MAX, AUTH_ACCESS_TTL, AUTH_REFRESH_TTL, AUTH_MAX_FAILED, AUTH_LOCK_SECONDS, AUTH_IP_WINDOW_SECONDS,
  AUTH_IP_LOGIN_LIMIT, AUTH_IP_REFRESH_LIMIT, XP_DAILY_CAP, XP_LEVEL_BASE,
  EINO_MAX_MESSAGE, EINO_MAX_CONTEXT, EINO_WINDOW_SECONDS, EINO_WINDOW_LIMIT, EINO_REQUEST_WINDOW_LIMIT,
  EINO_STUDENT_DAILY_LIMIT_DEFAULT, EINO_GUEST_DAILY_LIMIT_DEFAULT, EINO_GLOBAL_DAILY_LIMIT_DEFAULT, EINO_CAPABILITY_BUDGET_DEFAULTS,
  R2_MAX_OBJECT_BYTES, R2_MAX_STORAGE_BYTES, R2_MAX_CLASS_A_MONTHLY, R2_MAX_UPLOAD_FILES_PER_REQUEST, R2_ALLOWED_TYPES,
  normalizeEmail, isValidEmail, logEvent,
} from './core.js';
import { createPasswordHash, recordAuthEvent, staffAuth, studentAuth } from './auth.js';
import { deleteOwnedMediaUrls, extractMediaUrlsFromRow, markOwnedMediaAttached } from './media.js';
import { deleteDriveFilesViaAppsScript } from './drive.js';
import { einoPdfIndexLimits, getEinoPdfIndexDailyUsage, utcDayKey } from './eino_index_queue.js';

const ADMIN_ROLE_PERMISSIONS = Object.freeze({
  super_admin: ['*'],
  content_manager: ['content.read', 'content.write', 'dashboard.read'],
  academic_manager: ['academic.read', 'academic.write', 'dashboard.read'],
  moderator: ['moderation.read', 'moderation.write', 'notifications.read', 'notifications.write', 'dashboard.read'],
});
const ADMIN_ROLE_IDS = new Set(Object.keys(ADMIN_ROLE_PERMISSIONS));

const ADMIN_FIELDS = {
  news: ['title','body','image_url','images_json','publish_at','expires_at','status','category','publisher'],
  announcements: ['title','body','type','target_department_id','target_semester_id','publish_at','expires_at','status'],
  events: ['title','body','image_url','images_json','category','event_at','end_at','location','publisher','status'],
  achievements: ['title','description','intro','highlights_title','highlights','badge','publisher','image_url','images_json','achieved_at','status'],
  subjects: ['semester_id','department_id','code','name_ar','name_en','active','sort_order'],
  materials: ['subject_id','title','description','drive_file_id','drive_url','mime_type','size_bytes','active','sort_order','drive_parent_id','drive_modified_at','drive_web_view_url','pinned','source'],
  schedules: ['semester_id','department_id','subject_id','day_of_week','start_time','end_time','room','lecturer','active'],
  students: ['student_number','full_name','email','department_id','current_semester_id','active'],
  badges: ['name_ar','description_ar','icon_url','rule_type','rule_value','active','sort_order'],
  market_items: ['title_ar','title_en','description_ar','description_en','category','price_label','image_url','contact_url','department_id','status','active','sort_order'],
};

const CONTENT_STATUS_VALUES = Object.freeze(new Set(['draft', 'published']));
const CONTENT_TABLES = Object.freeze(new Set(['news', 'events', 'announcements', 'achievements']));
const CONTENT_UPDATED_BY_TABLES = Object.freeze(new Set(['news', 'events', 'achievements']));


const ADMIN_SELECT_COLUMNS = {
  news: 'id,title,body,image_url,images_json,publish_at,expires_at,status,category,publisher,created_by,updated_by,created_at,updated_at',
  announcements: 'id,title,body,type,target_department_id,target_semester_id,publish_at,expires_at,status,created_by,created_at,updated_at',
  events: 'id,title,body,image_url,images_json,category,event_at,end_at,location,publisher,status,created_by,updated_by,created_at,updated_at',
  achievements: 'id,title,description,intro,highlights_title,highlights,badge,publisher,image_url,images_json,achieved_at,status,created_by,updated_by,created_at,updated_at',
  subjects: 'id,semester_id,department_id,code,name_ar,name_en,active,sort_order',
  materials: 'id,subject_id,title,description,drive_file_id,drive_url,mime_type,size_bytes,active,sort_order,drive_parent_id,drive_modified_at,drive_web_view_url,pinned,source,created_at,updated_at',
  schedules: 'id,semester_id,department_id,subject_id,day_of_week,start_time,end_time,room,lecturer,active,created_by,updated_by,updated_at',
  students: 'id,student_number,full_name,email,department_id,current_semester_id,active,is_moderator,CASE WHEN auth_secret_hash IS NULL THEN 0 ELSE 1 END AS registered,created_at,updated_at',
  badges: 'id,name_ar,description_ar,icon_url,rule_type,rule_value,active,sort_order,created_at,updated_at',
  market_items: 'id,title_ar,title_en,description_ar,description_en,category,price_label,image_url,contact_url,department_id,status,active,sort_order,created_by,updated_by,created_at,updated_at',
};
export async function submitStudentFeedback(ctx) {
  const a = await studentAuth(ctx);
  if (a.response) return a.response;
  const body = await parseJson(ctx.request) || {};
  const sourceCategory = String(body.category || '').trim().toLowerCase();
  const category = sourceCategory === 'suggestion' ? 'suggestion' : 'report';
  const title = String(body.title || '').trim().slice(0, 160);
  const details = String(body.details || '').trim().slice(0, 5000);
  const screen = String(body.screen || '').trim().slice(0, 120) || null;
  const attachmentDataUrl = body.attachmentDataUrl == null ? null : String(body.attachmentDataUrl);
  if (attachmentDataUrl != null && (!/^data:image\/(?:png|jpeg|webp);base64,[A-Za-z0-9+/=]+$/.test(attachmentDataUrl) || attachmentDataUrl.length > 1_200_000)) return error('FEEDBACK_ATTACHMENT_INVALID', 'الصورة المرفقة غير صالحة أو أكبر من الحد المسموح.', 400, ctx.requestId, ctx.cors);
  if (!['suggestion', 'bug', 'content', 'other', 'report'].includes(sourceCategory)) return error('FEEDBACK_CATEGORY_INVALID', 'نوع البلاغ غير صالح.', 400, ctx.requestId, ctx.cors);
  if (!details) return error('FEEDBACK_DETAILS_REQUIRED', 'اكتب تفاصيل المقترح أو البلاغ.', 400, ctx.requestId, ctx.cors);
  const id = makeId('feedback');
  await ctx.env.DB.prepare(`INSERT INTO feedback_reports
    (id, student_id, category, title, details, screen, status, source_category, attachment_data_url)
    VALUES (?, ?, ?, ?, ?, ?, 'open', ?, ?)`).bind(id, a.session.student_id, category, title || null, details, screen, sourceCategory, attachmentDataUrl).run();
  return ok(ctx, { id, status: 'open' }, null, 201);
}

export async function submitStudentChatReport(ctx) {
  const a = await studentAuth(ctx);
  if (a.response) return a.response;
  const body = await parseJson(ctx.request) || {};
  const messageId = String(body.messageId || '').trim().slice(0, 160) || null;
  const messageBody = String(body.messageBody || '').trim().slice(0, 3000);
  const authorName = String(body.authorName || '').trim().slice(0, 160) || null;
  const reason = String(body.reason || '').trim().slice(0, 500);
  const screen = String(body.screen || '').trim().slice(0, 120) || null;
  if (!reason) return error('CHAT_REPORT_REASON_REQUIRED', 'اختر سبب البلاغ أو اكتبه.', 400, ctx.requestId, ctx.cors);
  if (!messageId && !messageBody) return error('CHAT_REPORT_MESSAGE_REQUIRED', 'يلزم تحديد الرسالة المبلّغ عنها.', 400, ctx.requestId, ctx.cors);
  const id = makeId('chat-report');
  await ctx.env.DB.prepare(`INSERT INTO chat_reports
    (id, reporter_student_id, reported_message_id, author_name, message_body, reason, screen, status, message_status)
    VALUES (?, ?, ?, ?, ?, ?, ?, 'open', 'visible')`).bind(id, a.session.student_id, messageId, authorName, messageBody || null, reason, screen).run();
  return ok(ctx, { id, status: 'open' }, null, 201);
}

export async function adminSetStudentModerator(ctx, id) {
  const a = await requireAdminPermission(ctx, 'academic.write');
  if (a.response) return a.response;
  const body = await parseJson(ctx.request) || {};
  const raw = body.isModerator;
  if (![true, false, 1, 0, '1', '0'].includes(raw)) {
    return error('STUDENT_MODERATOR_VALUE_INVALID', 'قيمة صلاحية مشرف الطالب غير صالحة.', 400, ctx.requestId, ctx.cors);
  }
  const enabled = raw === true || raw === 1 || raw === '1';
  const student = await queryOne(ctx.env, 'SELECT id, is_moderator FROM students WHERE id=? LIMIT 1', id);
  if (!student) return error('STUDENT_NOT_FOUND', 'الطالب غير موجود.', 404, ctx.requestId, ctx.cors);
  await ctx.env.DB.prepare('UPDATE students SET is_moderator=?, updated_at=CURRENT_TIMESTAMP WHERE id=?')
    .bind(enabled ? 1 : 0, id).run();
  await writeAudit(ctx, a.session.staff_user_id, enabled ? 'grant_student_moderator' : 'revoke_student_moderator', 'student', id, {
    isModerator: enabled,
    previousIsModerator: Number(student.is_moderator || 0) === 1,
  });
  return ok(ctx, { id, isModerator: enabled });
}

export async function adminModerationInbox(ctx) {
  const a = await requireAdminPermission(ctx, 'moderation.read');
  if (a.response) return a.response;
  const limit = clampInt(ctx.url.searchParams.get('limit'), 200, 1, 500);
  const [feedback, chats] = await Promise.all([
    queryAll(ctx.env, `SELECT f.id, 'feedback' AS source, COALESCE(f.source_category, f.category) AS category, f.title, f.details, f.screen,
      f.status, f.attachment_data_url AS attachmentDataUrl, f.admin_notes AS adminNotes, f.created_at AS createdAt, f.updated_at AS updatedAt,
      s.full_name AS studentName, s.student_number AS studentNumber
      FROM feedback_reports f JOIN students s ON s.id=f.student_id
      ORDER BY f.created_at DESC LIMIT ?`, limit),
    queryAll(ctx.env, `SELECT c.id, 'chat' AS source, c.reason, c.message_body AS messageBody,
      c.message_status AS messageStatus, c.screen, c.status, c.admin_notes AS adminNotes,
      c.created_at AS createdAt, c.updated_at AS updatedAt,
      reporter.full_name AS studentName, reporter.full_name AS reporterName, reporter.student_number AS studentNumber,
      c.author_name AS authorName, c.reported_message_id AS reportedMessageId
      FROM chat_reports c JOIN students reporter ON reporter.id=c.reporter_student_id
      ORDER BY c.created_at DESC LIMIT ?`, limit),
  ]);
  const rows = [...feedback, ...chats].sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || ''))).slice(0, limit);
  return ok(ctx, rows, { count: rows.length, feedbackCount: feedback.length, chatReportsCount: chats.length });
}

export async function adminModerationFeedbackUpdate(ctx, id) {
  const a = await requireAdminPermission(ctx, 'moderation.write');
  if (a.response) return a.response;
  const body = await parseJson(ctx.request) || {};
  const status = String(body.status || '').trim();
  if (!['open', 'in_review', 'resolved', 'dismissed', 'archived'].includes(status)) return error('FEEDBACK_STATUS_INVALID', 'حالة البلاغ غير صالحة.', 400, ctx.requestId, ctx.cors);
  const adminNotes = body.adminNotes == null ? null : String(body.adminNotes).trim().slice(0, 3000);
  const result = await ctx.env.DB.prepare(`UPDATE feedback_reports SET status=?, admin_notes=COALESCE(?,admin_notes), updated_at=CURRENT_TIMESTAMP WHERE id=?`).bind(status, adminNotes, id).run();
  if (!result.meta?.changes) return error('FEEDBACK_NOT_FOUND', 'البلاغ غير موجود.', 404, ctx.requestId, ctx.cors);
  await writeAudit(ctx, a.session.staff_user_id, 'status_update', 'feedback_report', id, { status });
  return ok(ctx, { id, status });
}

export async function adminModerationChatReportUpdate(ctx, id) {
  const a = await requireAdminPermission(ctx, 'moderation.write');
  if (a.response) return a.response;
  const body = await parseJson(ctx.request) || {};
  const status = String(body.status || '').trim();
  const messageStatus = body.messageStatus == null ? null : String(body.messageStatus).trim();
  if (!['open', 'reviewed', 'dismissed', 'archived'].includes(status)) return error('CHAT_REPORT_STATUS_INVALID', 'حالة بلاغ الدردشة غير صالحة.', 400, ctx.requestId, ctx.cors);
  if (messageStatus != null && !['visible', 'hidden'].includes(messageStatus)) return error('CHAT_MESSAGE_STATUS_INVALID', 'حالة الرسالة غير صالحة.', 400, ctx.requestId, ctx.cors);
  const report = await queryOne(ctx.env, 'SELECT reported_message_id FROM chat_reports WHERE id=? LIMIT 1', id);
  const result = await ctx.env.DB.prepare(`UPDATE chat_reports SET status=?, message_status=COALESCE(?,message_status),
    admin_notes=COALESCE(?,admin_notes), updated_at=CURRENT_TIMESTAMP WHERE id=?`)
    .bind(status, messageStatus, body.adminNotes == null ? null : String(body.adminNotes).trim().slice(0, 3000), id).run();
  if (!result.meta?.changes) return error('CHAT_REPORT_NOT_FOUND', 'بلاغ الدردشة غير موجود.', 404, ctx.requestId, ctx.cors);
  if (report?.reported_message_id && messageStatus) {
    await ctx.env.DB.prepare(`UPDATE public_chat_messages SET status=?, updated_at=CURRENT_TIMESTAMP WHERE id=?`)
      .bind(messageStatus === 'hidden' ? 'hidden' : 'visible', report.reported_message_id).run();
  }
  await writeAudit(ctx, a.session.staff_user_id, 'status_update', 'chat_report', id, { status, messageStatus });
  return ok(ctx, { id, status, messageStatus });
}

export async function adminAnalyticsOverview(ctx) {
  const a = await adminRouteAuthOnly(ctx, 'dashboard.read');
  if (a.response) return a.response;

  // Preserve the existing headline counters while capturing D1 metadata from the
  // same reads, so diagnostics do not issue a second round of expensive scans.
  const tableCounts = [
    ['students', 'SELECT COUNT(*) AS count FROM students'],
    ['activeStudents', 'SELECT COUNT(*) AS count FROM students WHERE active=1'],
    ['staffUsers', 'SELECT COUNT(*) AS count FROM staff_users'],
    ['contentNews', 'SELECT COUNT(*) AS count FROM news'],
    ['contentEvents', 'SELECT COUNT(*) AS count FROM events'],
    ['contentAchievements', 'SELECT COUNT(*) AS count FROM achievements'],
    ['activeMaterials', 'SELECT COUNT(*) AS count FROM materials WHERE active=1'],
    ['scheduleRows', 'SELECT COUNT(*) AS count FROM schedules'],
    ['comments', 'SELECT COUNT(*) AS count FROM comments'],
    ['marketItems', 'SELECT COUNT(*) AS count FROM market_items'],
    ['feedbackReports', 'SELECT COUNT(*) AS count FROM feedback_reports'],
    ['chatReports', 'SELECT COUNT(*) AS count FROM chat_reports'],
  ];
  const countResults = await Promise.all(tableCounts.map(async ([key, sql]) => {
    const result = await ctx.env.DB.prepare(sql).all();
    const row = result.results?.[0] || {};
    const meta = result.meta || {};
    return {
      key,
      count: Number(row.count || 0),
      diagnostic: {
        query: key,
        durationMs: meta.duration == null ? null : Number(meta.duration),
        rowsRead: meta.rows_read == null ? null : Number(meta.rows_read),
        rowsWritten: meta.rows_written == null ? null : Number(meta.rows_written),
      },
    };
  }));
  const [auditDaily, auditByResource, authFailures, driveSync, latestDriveSync,
    notificationQueue, notificationTargets, failedPush, retryableFailedPush, mediaQuota, probe] = await Promise.all([
    queryAll(ctx.env, `SELECT substr(created_at,1,10) AS day, COUNT(*) AS count FROM audit_logs
      WHERE created_at >= datetime('now','-6 days') GROUP BY substr(created_at,1,10) ORDER BY day`),
    queryAll(ctx.env, `SELECT resource_type AS resource, action, COUNT(*) AS count FROM audit_logs
      WHERE created_at >= datetime('now','-7 days') GROUP BY resource_type, action ORDER BY count DESC LIMIT 12`),
    queryAll(ctx.env, `SELECT event_type AS event, COUNT(*) AS count FROM auth_audit_events
      WHERE created_at >= datetime('now','-7 days') GROUP BY event_type ORDER BY count DESC`),
    queryAll(ctx.env, `SELECT status, COUNT(*) AS count FROM drive_sync_runs
      WHERE started_at >= datetime('now','-30 days') GROUP BY status ORDER BY count DESC`),
    queryOne(ctx.env, `SELECT id, status, started_at AS startedAt, finished_at AS finishedAt,
        folders_seen AS foldersSeen, files_seen AS filesSeen,
        materials_upserted AS materialsUpserted, materials_deactivated AS materialsDeactivated,
        CASE WHEN error_message IS NULL THEN NULL ELSE 'تعذرت المزامنة؛ راجع صفحة حالة Drive والسجلات.' END AS errorMessage
      FROM drive_sync_runs ORDER BY started_at DESC LIMIT 1`),
    queryAll(ctx.env, `SELECT status, COUNT(*) AS count,
        SUM(CASE WHEN status='pending' AND scheduled_at<=CURRENT_TIMESTAMP THEN 1 ELSE 0 END) AS pendingDue,
        MAX(attempts) AS maxAttempts
      FROM notification_dispatch_queue WHERE channel='push' GROUP BY status ORDER BY status`),
    queryOne(ctx.env, `SELECT COUNT(*) AS targets,
        SUM(CASE WHEN delivered_at IS NOT NULL THEN 1 ELSE 0 END) AS delivered,
        SUM(CASE WHEN read_at IS NOT NULL THEN 1 ELSE 0 END) AS read,
        SUM(CASE WHEN read_at IS NULL THEN 1 ELSE 0 END) AS unread
      FROM notification_targets nt JOIN announcements a ON a.id=nt.announcement_id
      WHERE a.created_at >= datetime('now','-30 days')`),
    queryAll(ctx.env, `SELECT q.id, q.attempts, q.last_error AS lastError,
        q.scheduled_at AS scheduledAt, a.title AS announcementTitle
      FROM notification_dispatch_queue q
      JOIN notification_targets nt ON nt.id=q.notification_target_id
      JOIN announcements a ON a.id=nt.announcement_id
      WHERE q.channel='push' AND q.status='failed'
      ORDER BY q.created_at DESC LIMIT 20`),
    queryOne(ctx.env, `SELECT COUNT(*) AS count
      FROM notification_dispatch_queue q
      JOIN notification_targets nt ON nt.id=q.notification_target_id
      JOIN announcements a ON a.id=nt.announcement_id
      JOIN notification_devices nd ON nd.id=q.device_id AND nd.active=1
      WHERE q.channel='push' AND q.status='failed'
        AND COALESCE(q.last_error,'') NOT LIKE 'FCM_DEVICE_TOKEN_INVALID%'
        AND a.status='published'
        AND (a.publish_at IS NULL OR datetime(a.publish_at)<=CURRENT_TIMESTAMP)
        AND (a.expires_at IS NULL OR datetime(a.expires_at)>CURRENT_TIMESTAMP)`),
    queryOne(ctx.env, `SELECT storage_bytes AS storageBytes, class_a_used AS classAUsed, quota_month AS quotaMonth
      FROM media_quota WHERE id=1`),
    ctx.env.DB.prepare('SELECT COUNT(*) AS count FROM sqlite_master WHERE type = ?').bind('table').all(),
  ]);

  const meta = probe.meta || {};
  const generatedAt = new Date().toISOString();
  const currentMonth = currentQuotaMonth();
  const storedClassA = String(mediaQuota?.quotaMonth || '') === currentMonth
    ? Number(mediaQuota?.classAUsed || 0) : 0;
  const storageBytes = Number(mediaQuota?.storageBytes || 0);
  const d1Queries = countResults.map((item) => item.diagnostic)
    .sort((left, right) => (Number(right.rowsRead || 0) - Number(left.rowsRead || 0))
      || (Number(right.durationMs || 0) - Number(left.durationMs || 0)))
    .slice(0, 8);
  const driveDurationMs = latestDriveSync?.startedAt && latestDriveSync?.finishedAt
    ? Math.max(0, Date.parse(`${latestDriveSync.finishedAt}Z`) - Date.parse(`${latestDriveSync.startedAt}Z`))
    : null;

  return ok(ctx, {
    generatedAt,
    requestId: ctx.requestId,
    counts: Object.fromEntries(countResults.map(({ key, count }) => [key, count])),
    auditDaily,
    auditByResource,
    authFailures,
    driveSync,
    driveSyncLatest: latestDriveSync ? { ...latestDriveSync, durationMs: Number.isFinite(driveDurationMs) ? driveDurationMs : null } : null,
    notifications: {
      pushQueue: notificationQueue,
      targets30d: {
        targets: Number(notificationTargets?.targets || 0),
        delivered: Number(notificationTargets?.delivered || 0),
        read: Number(notificationTargets?.read || 0),
        unread: Number(notificationTargets?.unread || 0),
      },
      failedPush,
      retryableFailed: Number(retryableFailedPush?.count || 0),
      note: 'إحصاءات قناة Push فقط. صفوف in_app في جدول الطابور تمثل إنشاء إشعار داخل التطبيق ولا تُعامل كعملية إرسال FCM.',
    },
    r2Quota: {
      configured: Boolean(ctx.env.MEDIA_BUCKET),
      tracked: Boolean(mediaQuota),
      storageBytes,
      storageLimitBytes: R2_MAX_STORAGE_BYTES,
      storagePercent: Math.min(100, Math.round(storageBytes / R2_MAX_STORAGE_BYTES * 10000) / 100),
      classAUsed: storedClassA,
      classALimit: R2_MAX_CLASS_A_MONTHLY,
      classAPercent: Math.min(100, Math.round(storedClassA / R2_MAX_CLASS_A_MONTHLY * 10000) / 100),
      quotaMonth: currentMonth,
      source: 'media_quota application-managed counters',
      note: 'هذه أرقام الرفع والتخزين التي يديرها التطبيق للوسائط فقط، وليست كشف استهلاك أو فاتورة R2 الكاملة على مستوى حساب Cloudflare.',
    },
    databaseProbe: {
      tableCount: Number(probe.results?.[0]?.count || 0),
      probeDurationMs: meta.duration == null ? null : Number(meta.duration),
      probeRowsRead: meta.rows_read == null ? null : Number(meta.rows_read),
      probeRowsWritten: meta.rows_written == null ? null : Number(meta.rows_written),
      observedQueries: d1Queries,
      note: 'مقاييس D1 مأخوذة من استعلامات العدّ التشخيصية التي نُفذت ضمن هذه الصفحة؛ ليست إجمالي استهلاك D1 على مستوى الحساب.',
    },
    integrations: {
      cloudflareAnalyticsConfigured: Boolean(String(ctx.env.CF_ANALYTICS_ACCOUNT_ID || '').trim() && String(ctx.env.CF_ANALYTICS_API_TOKEN || '').trim()),
      r2BucketConfigured: Boolean(ctx.env.MEDIA_BUCKET),
    },
  });
}

export async function adminRetryFailedNotificationPushes(ctx) {
  const a = await requireAdminPermission(ctx, 'notifications.write');
  if (a.response) return a.response;
  const body = await parseJson(ctx.request) || {};
  const limit = clampInt(body.limit, 50, 1, 100);
  // Invalid/unregistered tokens were already disabled by dispatchPushNotifications.
  // Only retry failed pushes for active devices and announcements that are still
  // published and inside their validity window.
  const result = await ctx.env.DB.prepare(`UPDATE notification_dispatch_queue
    SET status='pending', attempts=0, last_error=NULL, scheduled_at=CURRENT_TIMESTAMP
    WHERE id IN (
      SELECT q.id FROM notification_dispatch_queue q
      JOIN notification_targets nt ON nt.id=q.notification_target_id
      JOIN announcements a ON a.id=nt.announcement_id
      JOIN notification_devices nd ON nd.id=q.device_id AND nd.active=1
      WHERE q.channel='push' AND q.status='failed'
        AND COALESCE(q.last_error,'') NOT LIKE 'FCM_DEVICE_TOKEN_INVALID%'
        AND a.status='published'
        AND (a.publish_at IS NULL OR datetime(a.publish_at)<=CURRENT_TIMESTAMP)
        AND (a.expires_at IS NULL OR datetime(a.expires_at)>CURRENT_TIMESTAMP)
      ORDER BY q.created_at ASC LIMIT ?
    )`).bind(limit).run();
  const retried = Number(result.meta?.changes || 0);
  await writeAudit(ctx, a.session.staff_user_id, 'retry_failed', 'notification_dispatch_queue', 'push-batch', {
    retried,
    invalidDeviceTokensExcluded: true,
  });
  logEvent('info', 'notification_failed_push_retry_requested', {
    requestId: ctx.requestId,
    component: 'notifications',
    operation: 'retry_failed_pushes',
    count: retried,
  });
  return ok(ctx, { retried, limit, invalidDeviceTokensExcluded: true });
}

export async function adminCloudflareWorkerMetrics(ctx) {
  const a = await requireAdminPermission(ctx, 'dashboard.read');
  if (a.response) return a.response;

  const accountTag = String(ctx.env.CF_ANALYTICS_ACCOUNT_ID || '').trim();
  const apiToken = String(ctx.env.CF_ANALYTICS_API_TOKEN || '').trim();
  const scriptName = String(ctx.env.CF_ANALYTICS_SCRIPT_NAME || 'leo-association-api').trim();
  const hours = clampInt(ctx.url.searchParams.get('hours'), 24, 1, 720);
  if (!accountTag || !apiToken) {
    return ok(ctx, {
      configured: false,
      hours,
      scriptName,
      message: 'يلزم ضبط CF_ANALYTICS_ACCOUNT_ID وCF_ANALYTICS_API_TOKEN (رمز منفصل بصلاحية Account Analytics Read) لتفعيل بيانات Cloudflare الفعلية.',
      rows: [],
      summary: { requests: 0, errors: 0, subrequests: 0 },
    });
  }

  const end = new Date();
  const start = new Date(end.getTime() - hours * 3600000);
  const query = `query GetWorkersAnalytics($accountTag: string, $datetimeStart: string, $datetimeEnd: string, $scriptName: string) {
    viewer {
      accounts(filter: { accountTag: $accountTag }) {
        workersInvocationsAdaptive(limit: 1000, filter: {
          scriptName: $scriptName,
          datetime_geq: $datetimeStart,
          datetime_leq: $datetimeEnd
        }) {
          sum { requests errors subrequests }
          quantiles { cpuTimeP50 cpuTimeP99 }
          dimensions { datetime scriptName status }
        }
      }
    }
  }`;

  let upstream;
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 12000);
  try {
    const response = await fetch('https://api.cloudflare.com/client/v4/graphql', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiToken}`,
        Accept: 'application/json',
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        query,
        variables: {
          accountTag,
          datetimeStart: start.toISOString(),
          datetimeEnd: end.toISOString(),
          scriptName,
        },
      }),
      signal: controller.signal,
    });
    upstream = await response.json().catch(() => null);
    if (!response.ok || upstream?.errors?.length) {
      console.warn('Cloudflare analytics query failed', { status: response.status, hasGraphqlErrors: Boolean(upstream?.errors?.length) });
      return error('CLOUDFLARE_ANALYTICS_UNAVAILABLE', 'تعذر جلب بيانات مراقبة Cloudflare. تحقق من صلاحية رمز Account Analytics Read واسم Worker.', 502, ctx.requestId, ctx.cors);
    }
  } catch (e) {
    const timeoutError = e?.name === 'AbortError';
    return error('CLOUDFLARE_ANALYTICS_UNAVAILABLE', timeoutError ? 'انتهت مهلة جلب بيانات Cloudflare.' : 'تعذر الاتصال بخدمة Cloudflare Analytics.', 502, ctx.requestId, ctx.cors);
  } finally {
    clearTimeout(timeout);
  }

  const account = upstream?.data?.viewer?.accounts?.[0];
  const sourceRows = Array.isArray(account?.workersInvocationsAdaptive) ? account.workersInvocationsAdaptive : [];
  const rows = sourceRows.map((row) => ({
    datetime: row?.dimensions?.datetime || null,
    status: String(row?.dimensions?.status || 'unknown'),
    requests: Number(row?.sum?.requests || 0),
    errors: Number(row?.sum?.errors || 0),
    subrequests: Number(row?.sum?.subrequests || 0),
    cpuTimeP50: row?.quantiles?.cpuTimeP50 == null ? null : Number(row.quantiles.cpuTimeP50),
    cpuTimeP99: row?.quantiles?.cpuTimeP99 == null ? null : Number(row.quantiles.cpuTimeP99),
  })).sort((left, right) => String(right.datetime).localeCompare(String(left.datetime)));
  const summary = rows.reduce((total, row) => ({
    requests: total.requests + row.requests,
    errors: total.errors + row.errors,
    subrequests: total.subrequests + row.subrequests,
  }), { requests: 0, errors: 0, subrequests: 0 });

  return ok(ctx, {
    configured: true,
    source: 'cloudflare_graphql_workers_invocations_adaptive',
    scriptName,
    hours,
    start: start.toISOString(),
    end: end.toISOString(),
    summary: { ...summary, errorRatePercent: summary.requests ? Math.round(summary.errors / summary.requests * 10000) / 100 : 0 },
    rows,
    note: 'مقاييس تشغيلية من Cloudflare Workers Analytics وقد تكون مجمّعة/مأخوذة بعينة. ليست فاتورة أو حسابًا نهائيًا للاستهلاك القابل للفوترة.',
  });
}

export async function adminDashboardOverview(ctx) {
  const a = await adminRouteAuthOnly(ctx, 'dashboard.read');
  if (a.response) return a.response;

  const [students, activeStudents, staff, activeStaff, news, materials, comments, announcements] = await Promise.all([
    queryOne(ctx.env, 'SELECT COUNT(*) AS count FROM students'),
    queryOne(ctx.env, 'SELECT COUNT(*) AS count FROM students WHERE active = 1'),
    queryOne(ctx.env, 'SELECT COUNT(*) AS count FROM staff_users'),
    queryOne(ctx.env, 'SELECT COUNT(*) AS count FROM staff_users WHERE active = 1'),
    queryOne(ctx.env, 'SELECT COUNT(*) AS count FROM news'),
    queryOne(ctx.env, 'SELECT COUNT(*) AS count FROM materials WHERE active = 1'),
    queryOne(ctx.env, "SELECT COUNT(*) AS count FROM comments WHERE status = 'visible'"),
    queryOne(ctx.env, 'SELECT COUNT(*) AS count FROM announcements'),
  ]);

  return ok(ctx, {
    students: Number(students?.count || 0),
    activeStudents: Number(activeStudents?.count || 0),
    staff: Number(staff?.count || 0),
    activeStaff: Number(activeStaff?.count || 0),
    news: Number(news?.count || 0),
    materials: Number(materials?.count || 0),
    visibleComments: Number(comments?.count || 0),
    announcements: Number(announcements?.count || 0),
  });
}

export function hasAdminPermission(roleId, permissionName) {
  const allowed = ADMIN_ROLE_PERMISSIONS[roleId] || [];
  return allowed.includes('*') || allowed.includes(permissionName);
}

export async function requireAdminPermission(ctx, permissionName) {
  const a = await staffAuth(ctx);
  if (a.response) return a;
  if (!a.session.staff_user_id || a.session.staff_active !== 1) {
    return { response: error('STAFF_AUTH_REQUIRED', 'صلاحيات الإدارة مطلوبة.', 403, ctx.requestId, ctx.cors) };
  }
  if (!hasAdminPermission(a.session.staff_role_id, permissionName)) {
    return { response: error('FORBIDDEN', 'ليس لديك صلاحية لتنفيذ هذا الإجراء.', 403, ctx.requestId, ctx.cors) };
  }
  return a;
}

export async function adminRoute(ctx) {
  const a = await requireAdminPermission(ctx, adminPermission(ctx.path, ctx.request.method));
  if (a.response) return a.response;

  const parts = ctx.path.split('/').filter(Boolean);
  const resource = parts[1] || '';
  const id = parts[2] || null;
  if (resource === 'comments') return error('ADMIN_COMMENT_MODERATION_DISABLED', 'إشراف التعليقات والردود مخصص لنظام الطالب المشرف.', 403, ctx.requestId, ctx.cors);
  if (resource === 'badges') return error('BADGE_ADMIN_DISABLED', 'الشارات تعريفات ثابتة ضمن إصدار الخادم ولا تُدار من لوحة التحكم.', 403, ctx.requestId, ctx.cors);
  if (resource === 'audit-logs' && ctx.request.method === 'GET') return adminAuditLogs(ctx);
  if (resource === 'settings') return adminSettings(ctx, id);
  if (resource === 'staff') return adminStaff(ctx, id, a.session.staff_user_id);
  if (resource === 'notifications' && parts[2] === 'send' && ctx.request.method === 'POST') return adminNotificationSend(ctx, a.session.staff_user_id);
  if (resource === 'drive') return error('DRIVE_ROUTE_NOT_FOUND', 'مسار Drive غير معروف.', 404, ctx.requestId, ctx.cors);
  const table = adminResourceTable(resource);
  if (!table) return error('ADMIN_RESOURCE_NOT_FOUND', 'وحدة الإدارة غير معروفة.', 404, ctx.requestId, ctx.cors);
  return adminCrud(ctx, table, id, a.session.staff_user_id);
}

export function adminPermission(path, method) {
  if (path.includes('/dashboard/')) return 'dashboard.read';
  if (path.includes('/staff')) return method === 'GET' ? 'superadmin.read' : 'superadmin.write';
  if (path.includes('/settings')) return method === 'GET' ? 'superadmin.read' : 'superadmin.write';
  if (path.includes('/audit-logs')) return method === 'GET' ? 'superadmin.read' : 'superadmin.write';
  if (path.includes('/notifications') || path.includes('/announcements')) return method === 'GET' ? 'notifications.read' : 'notifications.write';
  if (path.includes('/students') || path.includes('/subjects') || path.includes('/materials') || path.includes('/schedule')) return method === 'GET' ? 'academic.read' : 'academic.write';
  if (path.includes('/comments') || path.includes('/moderation')) return method === 'GET' ? 'moderation.read' : 'moderation.write';
  return method === 'GET' ? 'content.read' : 'content.write';
}

export function adminResourceTable(resource) {
  const map = { news:'news', announcements:'announcements', events:'events', achievements:'achievements', subjects:'subjects', materials:'materials', schedule:'schedules', schedules:'schedules', students:'students', badges:'badges', 'market-items':'market_items' };
  return map[resource] || null;
}

export function cleanAdminPayload(table, body) {
  const out = {};
  const aliases = {
    students: { studentNumber: 'student_number', studentId: 'student_number', fullName: 'full_name', emailAddress: 'email', departmentId: 'department_id', department: 'department_id', currentSemesterId: 'current_semester_id', semesterId: 'current_semester_id', semester: 'current_semester_id' },
    subjects: { semesterId: 'semester_id', departmentId: 'department_id', name: 'name_ar', nameAr: 'name_ar', nameEn: 'name_en', sortOrder: 'sort_order' },
    schedules: { semesterId: 'semester_id', departmentId: 'department_id', dayOfWeek: 'day_of_week', startTime: 'start_time', endTime: 'end_time', subjectId: 'subject_id', lecturer: 'lecturer' },
    materials: { subjectId: 'subject_id', driveFileId: 'drive_file_id', driveUrl: 'drive_url', driveWebViewUrl: 'drive_web_view_url', mimeType: 'mime_type', sizeBytes: 'size_bytes', sortOrder: 'sort_order', driveParentId: 'drive_parent_id', driveModifiedAt: 'drive_modified_at' },
  };
  const source = body || {};
  if (table === 'students' && Object.prototype.hasOwnProperty.call(source, 'email')) {
    source.email = source.email === '' || source.email == null ? null : normalizeEmail(source.email);
  }
  for (const key of ADMIN_FIELDS[table] || []) {
    if (Object.prototype.hasOwnProperty.call(source, key)) out[key] = source[key] === '' ? null : source[key];
  }
  for (const [alias, key] of Object.entries(aliases[table] || {})) {
    if (out[key] === undefined && Object.prototype.hasOwnProperty.call(source, alias)) out[key] = source[alias] === '' ? null : source[alias];
  }
  if (table === 'students' && out.email !== undefined && out.email !== null) out.email = normalizeEmail(out.email);
  return out;
}

export async function validateAcademicReferences(ctx, table, fields, existing = null) {
  const value = (key) => fields[key] !== undefined ? fields[key] : existing?.[key];

  if (table === 'students') {
    if (value('department_id')) {
      const row = await queryOne(ctx.env, 'SELECT id FROM departments WHERE id=? AND active=1', value('department_id'));
      if (!row) return error('DEPARTMENT_NOT_FOUND', 'القسم الأكاديمي غير موجود أو غير نشط.', 400, ctx.requestId, ctx.cors);
    }
    if (value('current_semester_id')) {
      const row = await queryOne(ctx.env, 'SELECT id FROM semesters WHERE id=? AND active=1', value('current_semester_id'));
      if (!row) return error('SEMESTER_NOT_FOUND', 'الفصل الدراسي غير موجود أو غير نشط.', 400, ctx.requestId, ctx.cors);
    }
  }

  if (table === 'subjects') {
    const [department, semester] = await Promise.all([
      queryOne(ctx.env, 'SELECT id FROM departments WHERE id=? AND active=1', value('department_id')),
      queryOne(ctx.env, 'SELECT id FROM semesters WHERE id=? AND active=1', value('semester_id')),
    ]);
    if (!department) return error('DEPARTMENT_NOT_FOUND', 'القسم الأكاديمي غير موجود أو غير نشط.', 400, ctx.requestId, ctx.cors);
    if (!semester) return error('SEMESTER_NOT_FOUND', 'الفصل الدراسي غير موجود أو غير نشط.', 400, ctx.requestId, ctx.cors);
  }

  if (table === 'materials' && value('subject_id')) {
    const row = await queryOne(ctx.env, 'SELECT id FROM subjects WHERE id=? AND active=1', value('subject_id'));
    if (!row) return error('SUBJECT_NOT_FOUND', 'المادة الدراسية غير موجودة أو غير نشطة.', 400, ctx.requestId, ctx.cors);
  }

  if (table === 'market_items' && value('department_id')) {
    const row = await queryOne(ctx.env, 'SELECT id FROM departments WHERE id=? AND active=1', value('department_id'));
    if (!row) return error('DEPARTMENT_NOT_FOUND', 'القسم المستهدف غير موجود أو غير نشط.', 400, ctx.requestId, ctx.cors);
  }

  if (table === 'schedules') {
    const [department, semester] = await Promise.all([
      queryOne(ctx.env, 'SELECT id FROM departments WHERE id=? AND active=1', value('department_id')),
      queryOne(ctx.env, 'SELECT id FROM semesters WHERE id=? AND active=1', value('semester_id')),
    ]);
    if (!department) return error('DEPARTMENT_NOT_FOUND', 'القسم الأكاديمي غير موجود أو غير نشط.', 400, ctx.requestId, ctx.cors);
    if (!semester) return error('SEMESTER_NOT_FOUND', 'الفصل الدراسي غير موجود أو غير نشط.', 400, ctx.requestId, ctx.cors);

    const subjectId = value('subject_id');
    if (!subjectId) return error('SUBJECT_REQUIRED', 'اختر المادة الدراسية للجدول.', 400, ctx.requestId, ctx.cors);
    const subject = await queryOne(ctx.env,
      'SELECT id, department_id, semester_id, active FROM subjects WHERE id=?', subjectId);
    if (!subject || Number(subject.active) !== 1) return error('SUBJECT_NOT_FOUND', 'المادة الدراسية غير موجودة أو غير نشطة.', 400, ctx.requestId, ctx.cors);
    if (subject.department_id !== value('department_id') || subject.semester_id !== value('semester_id')) {
      return error('SCHEDULE_SUBJECT_MISMATCH', 'المادة لا تنتمي إلى القسم والفصل المحددين في الجدول.', 400, ctx.requestId, ctx.cors);
    }
    const day = Number(value('day_of_week'));
    if (!Number.isInteger(day) || day < 0 || day > 6) return error('SCHEDULE_DAY_INVALID', 'يوم الجدول يجب أن يكون رقمًا بين 0 و6.', 400, ctx.requestId, ctx.cors);
    const start = String(value('start_time') || '');
    const end = String(value('end_time') || '');
    if (!/^\d{2}:\d{2}$/.test(start) || !/^\d{2}:\d{2}$/.test(end) || start >= end) {
      return error('SCHEDULE_TIME_INVALID', 'وقت بداية المحاضرة يجب أن يسبق وقت نهايتها وبصيغة HH:MM.', 400, ctx.requestId, ctx.cors);
    }
  }

  return null;
}

export async function writeAudit(ctx, actorId, action, resourceType, resourceId, metadata = {}) {
  await ctx.env.DB.prepare('INSERT INTO audit_logs (id, actor_type, actor_id, action, resource_type, resource_id, metadata_json) VALUES (?, ?, ?, ?, ?, ?, ?)')
    .bind(crypto.randomUUID(), 'staff', actorId, action, resourceType, resourceId, JSON.stringify(metadata || {})).run();
}

export async function adminCrud(ctx, table, id, actorId) {
  if (ctx.request.method === 'GET') {
    const limit = clampInt(ctx.url.searchParams.get('limit'), 50, 1, 100);
    const offset = Math.max(0, Number.parseInt(ctx.url.searchParams.get('offset') || '0', 10) || 0);
    const columns = ADMIN_SELECT_COLUMNS[table];
    if (!columns) return error('ADMIN_RESOURCE_NOT_FOUND','وحدة الإدارة غير معروفة.',404,ctx.requestId,ctx.cors);
    let where = '';
    const params = [];
    if (table === 'students') {
      const q = String(ctx.url.searchParams.get('q') || '').trim();
      const department = String(ctx.url.searchParams.get('department') || '').trim();
      const semester = String(ctx.url.searchParams.get('semester') || '').trim();
      const clauses = [];
      if (q) { clauses.push('(student_number LIKE ? OR full_name LIKE ? OR email LIKE ?)'); const like = `%${q}%`; params.push(like, like, like); }
      if (department) { clauses.push('department_id = ?'); params.push(department); }
      if (semester) { clauses.push('current_semester_id = ?'); params.push(semester); }
      if (clauses.length) where = ` WHERE ${clauses.join(' AND ')}`;
    }
    const rows = await queryAll(ctx.env, `SELECT ${columns} FROM ${table}${where} ORDER BY rowid DESC LIMIT ? OFFSET ?`, ...params, limit, offset);
    const count = await queryOne(ctx.env, `SELECT COUNT(*) AS count FROM ${table}${where}`, ...params);
    return ok(ctx, rows, { limit, offset, total: Number(count?.count || 0) });
  }
  if (ctx.request.method === 'POST') {
    const body = await parseJson(ctx.request); const fields = cleanAdminPayload(table, body);
    // News, activities and achievements are intended for immediate public
    // publication unless an administrator explicitly chooses Draft. Keep this
    // default in the API as well as the admin UI so older admin clients cannot
    // silently create invisible draft records.
    if (['news', 'events', 'achievements'].includes(table) && fields.status === undefined) {
      fields.status = 'published';
    }
    if (CONTENT_TABLES.has(table) && fields.status !== undefined && !CONTENT_STATUS_VALUES.has(String(fields.status))) return error('CONTENT_STATUS_INVALID','حالة المحتوى غير مدعومة.',400,ctx.requestId,ctx.cors);
    if (table === 'badges') {
      const allowedRules = new Set(['xp_total','level','completed_materials','progress_events']);
      if (fields.rule_type && !allowedRules.has(String(fields.rule_type))) return error('BADGE_RULE_INVALID','نوع قاعدة الشارة غير مدعوم.',400,ctx.requestId,ctx.cors);
      if (fields.rule_value != null && (!Number.isInteger(Number(fields.rule_value)) || Number(fields.rule_value)<=0)) return error('BADGE_RULE_VALUE_INVALID','قيمة قاعدة الشارة يجب أن تكون رقمًا صحيحًا موجبًا.',400,ctx.requestId,ctx.cors);
    }
    const id = String(body?.id || makeId(table.slice(0, -1) || table));
    if (table === 'students') {
      if (!fields.student_number || !fields.full_name || !fields.department_id) {
        return error('STUDENT_INPUT_INVALID','بيانات الطالب الأساسية مطلوبة.',400,ctx.requestId,ctx.cors);
      }
      if (!/^[0-9]+(?:-[0-9]+)?$/.test(String(fields.student_number).trim())) {
        return error('STUDENT_NUMBER_INVALID','صيغة الرقم الجامعي غير صالحة. استخدم أرقامًا فقط أو أرقامًا مفصولة بشرطة (-).',400,ctx.requestId,ctx.cors);
      }
      if (fields.email != null && fields.email !== '' && !isValidEmail(fields.email)) {
        return error('EMAIL_INVALID','يرجى إدخال بريد إلكتروني صالح.',400,ctx.requestId,ctx.cors);
      }
      if (fields.email) {
        const emailInUse = await queryOne(ctx.env, 'SELECT id FROM students WHERE lower(email)=?', fields.email);
        if (emailInUse) return error('EMAIL_ALREADY_IN_USE','البريد الإلكتروني مستخدم بالفعل لحساب طالب آخر.',409,ctx.requestId,ctx.cors);
      }
    }
    if (table === 'subjects' && (!fields.semester_id || !fields.department_id || !fields.name_ar)) return error('SUBJECT_INPUT_INVALID','بيانات المادة الأساسية مطلوبة.',400,ctx.requestId,ctx.cors);
    if (table === 'materials' && (!fields.subject_id || !fields.title)) return error('MATERIAL_INPUT_INVALID','المادة والعنوان مطلوبان.',400,ctx.requestId,ctx.cors);
    if (table === 'market_items' && (!fields.title_ar || !fields.description_ar)) return error('MARKET_ITEM_INPUT_INVALID','العنوان والوصف بالعربية مطلوبان.',400,ctx.requestId,ctx.cors);
    if (table === 'market_items' && fields.status !== undefined && !['draft','published'].includes(String(fields.status))) return error('MARKET_ITEM_STATUS_INVALID','حالة عنصر السوق غير صالحة.',400,ctx.requestId,ctx.cors);
    if (table === 'market_items') { for (const key of ['image_url','contact_url']) { if (fields[key] && !/^https:\/\//i.test(String(fields[key]))) return error('MARKET_ITEM_URL_INVALID','يجب أن تبدأ روابط الصور والتواصل بـ https://',400,ctx.requestId,ctx.cors); } }
    if (table === 'schedules' && (!fields.semester_id || !fields.department_id || fields.day_of_week == null || !fields.start_time || !fields.end_time)) return error('SCHEDULE_INPUT_INVALID','بيانات الجدول الأساسية مطلوبة.',400,ctx.requestId,ctx.cors);
    const academicError = await validateAcademicReferences(ctx, table, fields);
    if (academicError) return academicError;
    const cols = ['id', ...Object.keys(fields)]; const vals = [id, ...Object.values(fields)];
    if (table === 'news' || table === 'events' || table === 'announcements' || table === 'achievements') { cols.push('created_by'); vals.push(actorId); }
    if (table === 'schedules' || table === 'market_items') { cols.push('created_by','updated_by'); vals.push(actorId,actorId); }
    const marks = cols.map(()=>'?').join(',');
    await ctx.env.DB.prepare(`INSERT INTO ${table} (${cols.join(',')}) VALUES (${marks})`).bind(...vals.map(sqlValue)).run();
    if (CONTENT_TABLES.has(table)) await markOwnedMediaAttached(ctx, extractMediaUrlsFromRow(ctx, fields));
    await writeAudit(ctx, actorId, 'create', table, id, { fields: Object.keys(fields) });
    return ok(ctx, await queryOne(ctx.env, `SELECT * FROM ${table} WHERE id=?`, id), null, 201);
  }
  if (!id) return error('ADMIN_ID_REQUIRED','معرّف السجل مطلوب.',400,ctx.requestId,ctx.cors);
  if (ctx.request.method === 'PATCH') {
    const body = await parseJson(ctx.request); const fields = cleanAdminPayload(table, body);
    if (CONTENT_TABLES.has(table) && fields.status !== undefined && !CONTENT_STATUS_VALUES.has(String(fields.status))) return error('CONTENT_STATUS_INVALID','حالة المحتوى غير مدعومة.',400,ctx.requestId,ctx.cors);
    if (table === 'badges') {
      const allowedRules = new Set(['xp_total','level','completed_materials','progress_events']);
      if (fields.rule_type && !allowedRules.has(String(fields.rule_type))) return error('BADGE_RULE_INVALID','نوع قاعدة الشارة غير مدعوم.',400,ctx.requestId,ctx.cors);
      if (fields.rule_value != null && (!Number.isInteger(Number(fields.rule_value)) || Number(fields.rule_value)<=0)) return error('BADGE_RULE_VALUE_INVALID','قيمة قاعدة الشارة يجب أن تكون رقمًا صحيحًا موجبًا.',400,ctx.requestId,ctx.cors);
    }
    if (!Object.keys(fields).length) return error('ADMIN_NO_FIELDS','لم يتم إرسال أي تغييرات.',400,ctx.requestId,ctx.cors);
    if (table === 'market_items' && fields.status !== undefined && !['draft','published'].includes(String(fields.status))) return error('MARKET_ITEM_STATUS_INVALID','حالة عنصر السوق غير صالحة.',400,ctx.requestId,ctx.cors);
    if (table === 'market_items') { for (const key of ['image_url','contact_url']) { if (fields[key] && !/^https:\/\//i.test(String(fields[key]))) return error('MARKET_ITEM_URL_INVALID','يجب أن تبدأ روابط الصور والتواصل بـ https://',400,ctx.requestId,ctx.cors); } }
    if (table === 'students' && fields.student_number !== undefined &&
        !/^[0-9]+(?:-[0-9]+)?$/.test(String(fields.student_number).trim())) {
      return error('STUDENT_NUMBER_INVALID','صيغة الرقم الجامعي غير صالحة. استخدم أرقامًا فقط أو أرقامًا مفصولة بشرطة (-).',400,ctx.requestId,ctx.cors);
    }
    if (table === 'students' && fields.email !== undefined && fields.email !== null && fields.email !== '' && !isValidEmail(fields.email)) {
      return error('EMAIL_INVALID','يرجى إدخال بريد إلكتروني صالح.',400,ctx.requestId,ctx.cors);
    }
    if (table === 'students' && fields.email) {
      const emailInUse = await queryOne(ctx.env, 'SELECT id FROM students WHERE lower(email)=? AND id<>?', fields.email, id);
      if (emailInUse) return error('EMAIL_ALREADY_IN_USE','البريد الإلكتروني مستخدم بالفعل لحساب طالب آخر.',409,ctx.requestId,ctx.cors);
    }
    const existing = await queryOne(ctx.env, `SELECT * FROM ${table} WHERE id=?`, id);
    if (!existing) return error('ADMIN_NOT_FOUND','السجل غير موجود.',404,ctx.requestId,ctx.cors);
    const oldMediaUrls = CONTENT_TABLES.has(table) ? extractMediaUrlsFromRow(ctx, existing) : [];
    const academicError = await validateAcademicReferences(ctx, table, fields, existing);
    if (academicError) return academicError;
    if (CONTENT_UPDATED_BY_TABLES.has(table) || table === 'market_items') { fields.updated_by = actorId; fields.updated_at = new Date().toISOString(); }
    if (table === 'announcements') { fields.updated_at = new Date().toISOString(); }
    if (table === 'achievements') { fields.updated_at = new Date().toISOString(); fields.updated_by = actorId; }
    if (table === 'schedules') { fields.updated_at = new Date().toISOString(); fields.updated_by = actorId; }
    const sets = Object.keys(fields).map(k=>`${k}=?`).join(',');
    const result = await ctx.env.DB.prepare(`UPDATE ${table} SET ${sets} WHERE id=?`).bind(...Object.values(fields).map(sqlValue), id).run();
    if (!result.meta?.changes) return error('ADMIN_NOT_FOUND','السجل غير موجود.',404,ctx.requestId,ctx.cors);
    const updatedRow = await queryOne(ctx.env, `SELECT * FROM ${table} WHERE id=?`, id);
    if (CONTENT_TABLES.has(table)) {
      const newMediaUrls = extractMediaUrlsFromRow(ctx, updatedRow);
      await markOwnedMediaAttached(ctx, newMediaUrls);
      const removed = oldMediaUrls.filter(u => !newMediaUrls.includes(u));
      if (removed.length) await deleteOwnedMediaUrls(ctx, removed);
    }
    await writeAudit(ctx, actorId, 'update', table, id, { fields: Object.keys(fields) });
    return ok(ctx, updatedRow);
  }
  if (ctx.request.method === 'DELETE') {
    const existing = await queryOne(ctx.env, `SELECT * FROM ${table} WHERE id=?`, id);
    if (!existing) return error('ADMIN_NOT_FOUND','السجل غير موجود.',404,ctx.requestId,ctx.cors);

    const deleteGenericContentRefs = async (contentType, contentId) => {
      const comments = await queryAll(ctx.env, 'SELECT id FROM comments WHERE content_type=? AND content_id=?', contentType, contentId);
      const commentIds = comments.map(r => r.id);
      const stmts = [];
      if (commentIds.length) {
        const marks = commentIds.map(() => '?').join(',');
        stmts.push(ctx.env.DB.prepare(`DELETE FROM comment_reactions WHERE comment_id IN (${marks})`).bind(...commentIds));
        stmts.push(ctx.env.DB.prepare(`DELETE FROM comment_replies WHERE comment_id IN (${marks})`).bind(...commentIds));
        stmts.push(ctx.env.DB.prepare(`DELETE FROM comments WHERE id IN (${marks})`).bind(...commentIds));
      }
      stmts.push(ctx.env.DB.prepare('DELETE FROM reactions WHERE content_type=? AND content_id=?').bind(contentType, contentId));
      if (stmts.length) await ctx.env.DB.batch(stmts);
    };

    if (table === 'staff_users') {
      if (id === actorId) return error('STAFF_SELF_DELETE_FORBIDDEN','لا يمكنك حذف حسابك الحالي.',400,ctx.requestId,ctx.cors);
      const staffDeleteBatch = await ctx.env.DB.batch([
        ctx.env.DB.prepare('DELETE FROM sessions WHERE staff_user_id=?').bind(id),
        ctx.env.DB.prepare('UPDATE news SET created_by=NULL, updated_by=NULL WHERE created_by=? OR updated_by=?').bind(id,id),
        ctx.env.DB.prepare('UPDATE events SET created_by=NULL, updated_by=NULL WHERE created_by=? OR updated_by=?').bind(id,id),
        ctx.env.DB.prepare('UPDATE achievements SET created_by=NULL, updated_by=NULL WHERE created_by=? OR updated_by=?').bind(id,id),
        ctx.env.DB.prepare('UPDATE announcements SET created_by=NULL WHERE created_by=?').bind(id),
        ctx.env.DB.prepare('UPDATE schedules SET created_by=NULL, updated_by=NULL WHERE created_by=? OR updated_by=?').bind(id,id),
        ctx.env.DB.prepare('UPDATE app_settings SET updated_by=NULL WHERE updated_by=?').bind(id),
        ctx.env.DB.prepare('DELETE FROM staff_users WHERE id=?').bind(id),
      ]);
      const result = staffDeleteBatch[staffDeleteBatch.length - 1];
      if (!result.meta?.changes) return error('ADMIN_NOT_FOUND','المستخدم غير موجود.',404,ctx.requestId,ctx.cors);
      await writeAudit(ctx, actorId, 'delete', 'staff_users', id, { mode: 'hard_delete' });
      return ok(ctx, { deleted:true, id, mode:'hard_delete' });
    }

    if (table === 'students') {
      const commentRows = await queryAll(ctx.env, 'SELECT id FROM comments WHERE student_id=?', id);
      const commentIds = commentRows.map(r => r.id);
      const stmts = [];
      if (commentIds.length) {
        const marks = commentIds.map(() => '?').join(',');
        stmts.push(ctx.env.DB.prepare(`DELETE FROM comment_reactions WHERE comment_id IN (${marks})`).bind(...commentIds));
        stmts.push(ctx.env.DB.prepare(`DELETE FROM comment_replies WHERE comment_id IN (${marks})`).bind(...commentIds));
        stmts.push(ctx.env.DB.prepare(`DELETE FROM comments WHERE id IN (${marks})`).bind(...commentIds));
      }
      stmts.push(ctx.env.DB.prepare('DELETE FROM notification_dispatch_queue WHERE notification_target_id IN (SELECT id FROM notification_targets WHERE student_id=?)').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM notification_targets WHERE student_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM notification_devices WHERE student_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM material_progress_events WHERE student_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM material_progress WHERE student_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM student_badges WHERE student_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM xp_events WHERE student_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM student_stats WHERE student_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM interaction_rate_limits WHERE student_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM sessions WHERE student_id=?').bind(id));
      // A student can author replies under another student's comment, so
      // deleting only replies belonging to the student's own comments is insufficient.
      stmts.push(ctx.env.DB.prepare('DELETE FROM comment_replies WHERE student_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM comment_reactions WHERE student_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM eino_memories WHERE student_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM reactions WHERE student_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM students WHERE id=?').bind(id));
      const studentDeleteBatch = await ctx.env.DB.batch(stmts);
      const result = studentDeleteBatch[studentDeleteBatch.length - 1];
      if (!result.meta?.changes) return error('ADMIN_NOT_FOUND','الطالب غير موجود.',404,ctx.requestId,ctx.cors);
      await writeAudit(ctx, actorId, 'delete', 'students', id, { mode:'hard_delete', xp_policy:'preserved_history_is_not_applicable_after_student_delete' });
      return ok(ctx, { deleted:true, id, mode:'hard_delete' });
    }

    if (table === 'materials') {
      const fileId = String(existing.drive_file_id || '').trim();
      if (fileId) {
        try { await deleteDriveFilesViaAppsScript(ctx, [fileId]); }
        catch (e) { return error('DRIVE_DELETE_FAILED','تعذّر حذف ملف المادة من Google Drive؛ لم يتم حذف سجل D1.',502,ctx.requestId,ctx.cors); }
      }
      await ctx.env.DB.batch([
        ctx.env.DB.prepare('DELETE FROM material_progress_events WHERE material_id=?').bind(id),
        ctx.env.DB.prepare('DELETE FROM material_progress WHERE material_id=?').bind(id),
        ctx.env.DB.prepare('DELETE FROM materials WHERE id=?').bind(id),
      ]);
      await writeAudit(ctx, actorId, 'delete', 'materials', id, { mode:'hard_delete', drive_file_id:fileId || null, xp_policy:'preserve_xp_events' });
      return ok(ctx, { deleted:true, id, mode:'hard_delete', driveDeleted:Boolean(fileId) });
    }

    if (table === 'subjects') {
      const materials = await queryAll(ctx.env, 'SELECT id,drive_file_id FROM materials WHERE subject_id=?', id);
      const fileIds = materials.map(r => r.drive_file_id).filter(Boolean);
      const driveFolder = await queryOne(ctx.env, "SELECT * FROM drive_folder_index WHERE subject_id=? AND folder_type='subject' AND active=1", id);
      const driveFolderId = String(driveFolder?.id || '').startsWith('apps-script-subject-') ? String(driveFolder.id).slice('apps-script-subject-'.length) : '';
      if (fileIds.length) {
        try { await deleteDriveFilesViaAppsScript(ctx, fileIds); }
        catch (e) { return error('DRIVE_DELETE_FAILED','تعذّر حذف ملفات المادة من Google Drive؛ لم يتم حذف بيانات D1.',502,ctx.requestId,ctx.cors); }
      }
      if (driveFolderId) {
        try { await deleteDriveFoldersViaAppsScript(ctx, [driveFolderId]); }
        catch (e) { return error('DRIVE_DELETE_FAILED','تعذّر حذف مجلد المادة من Google Drive؛ لم يتم حذف بيانات D1.',502,ctx.requestId,ctx.cors); }
      }
      const materialIds = materials.map(r => r.id);
      const stmts = [];
      if (materialIds.length) {
        const marks = materialIds.map(() => '?').join(',');
        stmts.push(ctx.env.DB.prepare(`DELETE FROM material_progress_events WHERE material_id IN (${marks})`).bind(...materialIds));
        stmts.push(ctx.env.DB.prepare(`DELETE FROM material_progress WHERE material_id IN (${marks})`).bind(...materialIds));
      }
      stmts.push(ctx.env.DB.prepare('DELETE FROM materials WHERE subject_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM schedules WHERE subject_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('UPDATE drive_folder_index SET active=0,last_synced_at=CURRENT_TIMESTAMP WHERE subject_id=?').bind(id));
      stmts.push(ctx.env.DB.prepare('DELETE FROM subjects WHERE id=?').bind(id));
      await ctx.env.DB.batch(stmts);
      await writeAudit(ctx, actorId, 'delete', 'subjects', id, { mode:'hard_delete', materials_deleted:materials.length, drive_files_deleted:fileIds.length, xp_policy:'preserve_xp_events' });
      return ok(ctx, { deleted:true, id, mode:'hard_delete', materialsDeleted:materials.length, driveFilesDeleted:fileIds.length });
    }

    if (table === 'announcements') {
      // Announcements are ordinary content in this project: DELETE means a real
      // hard delete. Remove queued deliveries and targets first so no orphaned
      // notification records remain.
      const results = await ctx.env.DB.batch([
        ctx.env.DB.prepare('DELETE FROM notification_dispatch_queue WHERE notification_target_id IN (SELECT id FROM notification_targets WHERE announcement_id=?)').bind(id),
        ctx.env.DB.prepare('DELETE FROM notification_targets WHERE announcement_id=?').bind(id),
        ctx.env.DB.prepare('DELETE FROM announcements WHERE id=?').bind(id),
      ]);
      const result = results[results.length - 1];
      if (!result.meta?.changes) return error('ADMIN_NOT_FOUND','الإعلان غير موجود.',404,ctx.requestId,ctx.cors);
      await writeAudit(ctx, actorId, 'delete', table, id, { mode:'hard_delete', notification_targets_deleted:true });
      return ok(ctx, { deleted:true, id, mode:'hard_delete' });
    }

    if (CONTENT_TABLES.has(table)) {
      // Content deletion is intentionally permanent. Remove owned R2 media and
      // generic interactions/comments before deleting the content row.
      const mediaUrls = extractMediaUrlsFromRow(ctx, existing);
      if (mediaUrls.length) await deleteOwnedMediaUrls(ctx, mediaUrls);
      await deleteGenericContentRefs(table, id);
      const result = await ctx.env.DB.prepare(`DELETE FROM ${table} WHERE id=?`).bind(id).run();
      if (!result.meta?.changes) return error('ADMIN_NOT_FOUND','السجل غير موجود.',404,ctx.requestId,ctx.cors);
      await writeAudit(ctx, actorId, 'delete', table, id, { mode:'hard_delete', media_deleted:mediaUrls.length });
      return ok(ctx, { deleted:true, id, mode:'hard_delete', mediaDeleted:mediaUrls.length });
    }

    if (table === 'comments') {
      await ctx.env.DB.batch([
        ctx.env.DB.prepare('DELETE FROM comment_replies WHERE comment_id=?').bind(id),
        ctx.env.DB.prepare('DELETE FROM reactions WHERE content_type=? AND content_id=?').bind('comment', id),
        ctx.env.DB.prepare('DELETE FROM comments WHERE id=?').bind(id),
      ]);
      await writeAudit(ctx, actorId, 'delete', table, id, { mode:'hard_delete' });
      return ok(ctx, { deleted:true, id, mode:'hard_delete' });
    }

    // Operational records: schedules are hard-deleted. Badges remain an internal system
    // and are intentionally not exposed through the dashboard CRUD surface.
    if (table === 'schedules') {
      await ctx.env.DB.prepare('DELETE FROM schedules WHERE id=?').bind(id).run();
      await writeAudit(ctx, actorId, 'delete', table, id, { mode:'hard_delete' });
      return ok(ctx, { deleted:true, id, mode:'hard_delete' });
    }

    if (table === 'badges') {
      return error('BADGE_ADMIN_DISABLED','الشارات نظام داخلي ثابت ولا تُدار من لوحة التحكم.',403,ctx.requestId,ctx.cors);
    }

    const result = await ctx.env.DB.prepare(`DELETE FROM ${table} WHERE id=?`).bind(id).run();
    if (!result.meta?.changes) return error('ADMIN_NOT_FOUND','السجل غير موجود.',404,ctx.requestId,ctx.cors);
    await writeAudit(ctx, actorId, 'delete', table, id, { mode:'hard_delete' });
    return ok(ctx, { deleted:true, id, mode:'hard_delete' });
  }

  return error('METHOD_NOT_ALLOWED','الطريقة غير مدعومة.',405,ctx.requestId,ctx.cors);
}

export async function adminAuthEvents(ctx) {
  const a = await adminRouteAuthOnly(ctx, 'superadmin.read');
  if (a.response) return a.response;
  const limit = clampInt(ctx.url.searchParams.get('limit'), 50, 1, 100);
  const rows = await queryAll(ctx.env, `SELECT e.id, e.actor_type, e.actor_id, e.event_type, e.created_at, su.user_id AS actor_user_id, su.email AS actor_email, su.display_name AS actor_name, r.name AS role_name
    FROM auth_audit_events e
    LEFT JOIN staff_users su ON su.id = e.actor_id
    LEFT JOIN roles r ON r.id = su.role_id
    WHERE e.event_type IN ('login_failed','login_locked','password_change_failed','password_change_locked')
    ORDER BY e.created_at DESC LIMIT ?`, limit);
  return ok(ctx, rows, {limit});
}

export async function adminAuditLogs(ctx) {
  const limit = clampInt(ctx.url.searchParams.get('limit'), 50, 1, 100);
  const rows = await queryAll(ctx.env, `SELECT al.*, su.display_name AS actor_name, r.name AS role_name FROM audit_logs al LEFT JOIN staff_users su ON su.id=al.actor_id LEFT JOIN roles r ON r.id=su.role_id ORDER BY al.created_at DESC LIMIT ?`, limit);
  return ok(ctx, rows, {limit});
}

export async function adminSettings(ctx, id) {
  if (ctx.request.method === 'GET') return ok(ctx, await queryAll(ctx.env, 'SELECT * FROM app_settings ORDER BY key'));
  const a = await staffAuth(ctx); if (a.response) return a.response;
  const body = await parseJson(ctx.request); const key = String(body?.key || id || '').trim();
  if (!key || key.length > 128) return error('SETTING_KEY_INVALID','مفتاح الإعداد غير صالح.',400,ctx.requestId,ctx.cors);
  if (ctx.request.method !== 'PUT' && ctx.request.method !== 'PATCH' && ctx.request.method !== 'POST') return error('METHOD_NOT_ALLOWED','الطريقة غير مدعومة.',405,ctx.requestId,ctx.cors);
  const previous = key === 'Logo' ? await queryOne(ctx.env, 'SELECT value_json FROM app_settings WHERE key=?', key) : null;
  const value = JSON.stringify(body?.value ?? body?.value_json ?? null);
  await ctx.env.DB.prepare('INSERT INTO app_settings(key,value_json,updated_by,updated_at) VALUES(?,?,?,CURRENT_TIMESTAMP) ON CONFLICT(key) DO UPDATE SET value_json=excluded.value_json,updated_by=excluded.updated_by,updated_at=CURRENT_TIMESTAMP').bind(key,value,a.session.staff_user_id).run();
  if (key === 'Logo') {
    try {
      const oldValue = previous ? parseJsonValue(previous.value_json, null) : null;
      if (oldValue && oldValue !== (body?.value ?? body?.value_json ?? null)) await deleteOwnedMediaUrls(ctx, [oldValue]);
    } catch (_) {}
  }
  await writeAudit(ctx,a.session.staff_user_id,'update','app_settings',key);
  return ok(ctx,{key,value_json:value});
}

export async function adminStaff(ctx, id, actorId) {
  if (ctx.request.method === 'GET') {
    const rows = await queryAll(ctx.env, `SELECT su.id,su.user_id,su.email,su.display_name,su.role_id,su.active,su.created_at,su.updated_at,su.last_login_at,r.name AS role_name FROM staff_users su JOIN roles r ON r.id=su.role_id ORDER BY su.created_at DESC LIMIT 100`);
    return ok(ctx, rows);
  }
  if (ctx.session?.staff_role_id !== 'super_admin' && actorId) { /* permission map already blocks non-super admin writes below */ }
  const body = await parseJson(ctx.request);
  if (ctx.request.method === 'POST') {
    const userId=String(body?.userId||body?.username||body?.email||'').trim(), emailRaw=String(body?.email||'').trim(), email=emailRaw?emailRaw.toLowerCase():null, name=String(body?.displayName||body?.display_name||'').trim(), password=String(body?.password||''), role=String(body?.roleId||body?.role_id||'content_manager');
    if(!userId||userId.length>128||!name||password.length<8) return error('STAFF_INPUT_INVALID','اسم المستخدم والاسم وكلمة المرور من 8 أحرف مطلوبة.',400,ctx.requestId,ctx.cors);
    if(!ADMIN_ROLE_IDS.has(role)) return error('STAFF_ROLE_INVALID','دور الإدارة غير صالح.',400,ctx.requestId,ctx.cors);
    const duplicate = await queryOne(ctx.env, 'SELECT id FROM staff_users WHERE lower(user_id)=? LIMIT 1', userId.toLowerCase());
    if (duplicate) return error('STAFF_USER_ID_TAKEN','اسم المستخدم مستخدم بالفعل.',409,ctx.requestId,ctx.cors);
    const passwordHash=await createPasswordHash(password), sid=crypto.randomUUID();
    await ctx.env.DB.prepare('INSERT INTO staff_users(id,user_id,email,display_name,role_id,password_hash,password_salt,password_algo) VALUES(?,?,?,?,?,?,?,?)').bind(sid,userId,email,name,role,passwordHash.hash,passwordHash.salt,passwordHash.algo).run();
    await writeAudit(ctx,actorId,'create','staff_users',sid,{userId,email,role}); return ok(ctx,{id:sid,user_id:userId,email,display_name:name,role_id:role},null,201);
  }
  if(!id) return error('ADMIN_ID_REQUIRED','معرّف المستخدم مطلوب.',400,ctx.requestId,ctx.cors);
  if(ctx.request.method==='PATCH') {
    const sets=[], vals=[];
    if(body?.userId||body?.username){const nextUserId=String(body.userId||body.username).trim(); if(!nextUserId||nextUserId.length>128)return error('STAFF_USER_ID_INVALID','اسم المستخدم غير صالح.',400,ctx.requestId,ctx.cors); const duplicate=await queryOne(ctx.env,'SELECT id FROM staff_users WHERE lower(user_id)=? AND id<>? LIMIT 1',nextUserId.toLowerCase(),id); if(duplicate)return error('STAFF_USER_ID_TAKEN','اسم المستخدم مستخدم بالفعل.',409,ctx.requestId,ctx.cors); sets.push('user_id=?');vals.push(nextUserId);}
    if(body?.email!==undefined){const nextEmail=String(body.email||'').trim();sets.push('email=?');vals.push(nextEmail?nextEmail.toLowerCase():null);}
    if(body?.displayName||body?.display_name){sets.push('display_name=?');vals.push(String(body.displayName||body.display_name).trim());}
    if(body?.roleId||body?.role_id){
      const nextRole=String(body.roleId||body.role_id);
      if(!ADMIN_ROLE_IDS.has(nextRole)) return error('STAFF_ROLE_INVALID','دور الإدارة غير صالح.',400,ctx.requestId,ctx.cors);
      if(id===actorId) return error('STAFF_SELF_ROLE_CHANGE_FORBIDDEN','لا يمكنك تغيير دور حسابك الحالي.',400,ctx.requestId,ctx.cors);
      sets.push('role_id=?');vals.push(nextRole);
    }
    if(body?.active!==undefined){
      if(id===actorId && !body.active) return error('STAFF_SELF_DEACTIVATE_FORBIDDEN','لا يمكنك تعطيل حسابك الحالي.',400,ctx.requestId,ctx.cors);
      sets.push('active=?');vals.push(body.active?1:0);
    }
    let passwordChanged = false;
    if(body?.password){
      const nextPassword=String(body.password);
      if(nextPassword.length<8 || nextPassword.length>256)return error('STAFF_PASSWORD_INVALID','كلمة المرور يجب أن تكون بين 8 و256 حرفًا.',400,ctx.requestId,ctx.cors);
      if(id===actorId)return error('STAFF_USE_CHANGE_PASSWORD','استخدم تغيير كلمة المرور من حسابك بدل تعديلها إداريًا.',400,ctx.requestId,ctx.cors);
      const passwordHash=await createPasswordHash(nextPassword);
      sets.push('password_hash=?','password_salt=?','password_algo=?','failed_login_attempts=?','locked_until=?');
      vals.push(passwordHash.hash,passwordHash.salt,passwordHash.algo,0,null);
      passwordChanged = true;
    }
    if(!sets.length)return error('ADMIN_NO_FIELDS','لم يتم إرسال أي تغييرات.',400,ctx.requestId,ctx.cors);
    vals.push(id); const result=await ctx.env.DB.prepare(`UPDATE staff_users SET ${sets.join(',')},updated_at=CURRENT_TIMESTAMP WHERE id=?`).bind(...vals).run();
    if(!result.meta?.changes)return error('ADMIN_NOT_FOUND','المستخدم غير موجود.',404,ctx.requestId,ctx.cors);
    if(passwordChanged){
      await ctx.env.DB.prepare('UPDATE sessions SET revoked_at=CURRENT_TIMESTAMP WHERE staff_user_id=? AND revoked_at IS NULL').bind(id).run();
      await recordAuthEvent(ctx,'staff',id,'password_reset_by_admin');
    }
    await writeAudit(ctx,actorId,'update','staff_users',id,{fields:sets.map(x=>x.split('=')[0]),passwordChanged});
    return ok(ctx,{updated:true,passwordSessionsRevoked:passwordChanged});
  }
  if(ctx.request.method==='DELETE'){
    if(id===actorId)return error('STAFF_SELF_DELETE_FORBIDDEN','لا يمكنك حذف حسابك الحالي.',400,ctx.requestId,ctx.cors);
    const existing=await queryOne(ctx.env,'SELECT id FROM staff_users WHERE id=?',id);
    if(!existing)return error('ADMIN_NOT_FOUND','المستخدم غير موجود.',404,ctx.requestId,ctx.cors);
    await ctx.env.DB.batch([
      ctx.env.DB.prepare('DELETE FROM sessions WHERE staff_user_id=?').bind(id),
      ctx.env.DB.prepare('UPDATE news SET created_by=NULL, updated_by=NULL WHERE created_by=? OR updated_by=?').bind(id,id),
      ctx.env.DB.prepare('UPDATE events SET created_by=NULL, updated_by=NULL WHERE created_by=? OR updated_by=?').bind(id,id),
      ctx.env.DB.prepare('UPDATE achievements SET created_by=NULL, updated_by=NULL WHERE created_by=? OR updated_by=?').bind(id,id),
      ctx.env.DB.prepare('UPDATE announcements SET created_by=NULL WHERE created_by=?').bind(id),
      ctx.env.DB.prepare('UPDATE schedules SET created_by=NULL, updated_by=NULL WHERE created_by=? OR updated_by=?').bind(id,id),
      ctx.env.DB.prepare('UPDATE app_settings SET updated_by=NULL WHERE updated_by=?').bind(id),
    ]);
    const r=await ctx.env.DB.prepare('DELETE FROM staff_users WHERE id=?').bind(id).run();
    if(!r.meta?.changes)return error('ADMIN_NOT_FOUND','المستخدم غير موجود.',404,ctx.requestId,ctx.cors);
    await writeAudit(ctx,actorId,'delete','staff_users',id,{mode:'hard_delete'});
    return ok(ctx,{deleted:true,id,mode:'hard_delete'});
  }
  return error('METHOD_NOT_ALLOWED','الطريقة غير مدعومة.',405,ctx.requestId,ctx.cors);
}

export async function adminNotifications(ctx) {
  const a = await adminRouteAuthOnly(ctx, 'notifications.read'); if (a.response) return a.response;
  const limit = clampInt(ctx.url.searchParams.get('limit'), 50, 1, 100);
  const rows = await queryAll(ctx.env, `SELECT a.id, a.title, a.type, a.status, a.publish_at, a.expires_at, COUNT(nt.id) AS targets, SUM(CASE WHEN nt.read_at IS NOT NULL THEN 1 ELSE 0 END) AS reads FROM announcements a LEFT JOIN notification_targets nt ON nt.announcement_id=a.id GROUP BY a.id ORDER BY COALESCE(a.publish_at,a.created_at) DESC LIMIT ?`, limit);
  return ok(ctx, rows);
}

export async function adminNotificationSend(ctx, actorId) {
  const authResult = await adminRouteAuthOnly(ctx, 'notifications.write');
  if (authResult.response) return authResult.response;
  actorId = actorId || authResult.session.staff_user_id;

  const body = await parseJson(ctx.request);
  const announcementId = String(body?.announcementId || '').trim();
  if (!announcementId) return error('ANNOUNCEMENT_REQUIRED', 'معرّف الإعلان مطلوب.', 400, ctx.requestId, ctx.cors);

  const announcement = await queryOne(ctx.env,
    'SELECT id, status, target_department_id, target_semester_id FROM announcements WHERE id=?',
    announcementId);
  if (!announcement) return error('ANNOUNCEMENT_NOT_FOUND', 'الإعلان غير موجود.', 404, ctx.requestId, ctx.cors);
  if (announcement.status !== 'published') return error('ANNOUNCEMENT_NOT_PUBLISHED', 'يجب نشر الإعلان قبل إرساله.', 400, ctx.requestId, ctx.cors);

  const targetWhere = [
    's.active=1',
    '(? IS NULL OR s.department_id=?)',
    '(? IS NULL OR s.current_semester_id=?)',
  ].join(' AND ');
  const targetBinds = [
    announcement.target_department_id || null,
    announcement.target_department_id || null,
    announcement.target_semester_id || null,
    announcement.target_semester_id || null,
  ];

  // One set-based insert replaces the previous per-student N+1 loop.
  // randomblob() is used only for opaque internal IDs; UUID format is not required by the schema.
  const targetInsert = await ctx.env.DB.prepare(`
    INSERT INTO notification_targets (id, announcement_id, student_id)
    SELECT lower(hex(randomblob(16))), ?, s.id
    FROM students s
    WHERE ${targetWhere}
      AND NOT EXISTS (
        SELECT 1 FROM notification_targets nt
        WHERE nt.announcement_id=? AND nt.student_id=s.id
      )
  `).bind(announcementId, ...targetBinds, announcementId).run();

  // Queue push deliveries once per active device, and one in-app delivery per target.
  // NOT EXISTS keeps repeated sends idempotent even though the legacy queue table has
  // no uniqueness constraint on delivery rows.
  await ctx.env.DB.batch([
    ctx.env.DB.prepare(`
      INSERT OR IGNORE INTO notification_dispatch_queue (id, notification_target_id, device_id, channel)
      SELECT lower(hex(randomblob(16))), nt.id, nd.id, 'push'
      FROM notification_targets nt
      JOIN notification_devices nd ON nd.student_id=nt.student_id AND nd.active=1
      WHERE nt.announcement_id=?
        AND NOT EXISTS (
          SELECT 1 FROM notification_dispatch_queue q
          WHERE q.notification_target_id=nt.id AND q.device_id=nd.id AND q.channel='push'
        )
    `).bind(announcementId),
    ctx.env.DB.prepare(`
      INSERT OR IGNORE INTO notification_dispatch_queue (id, notification_target_id, channel)
      SELECT lower(hex(randomblob(16))), nt.id, 'in_app'
      FROM notification_targets nt
      WHERE nt.announcement_id=?
        AND NOT EXISTS (
          SELECT 1 FROM notification_dispatch_queue q
          WHERE q.notification_target_id=nt.id AND q.device_id IS NULL AND q.channel='in_app'
        )
    `).bind(announcementId),
  ]);

  const counts = await queryOne(ctx.env,
    'SELECT COUNT(*) AS targets FROM notification_targets WHERE announcement_id=?',
    announcementId);
  const targetCount = Number(counts?.targets || 0);
  const newTargets = Number(targetInsert?.meta?.changes || 0);

  await writeAudit(ctx, actorId, 'send', 'notifications', announcementId, {
    targets: targetCount,
    newTargets,
    mode: 'set_based_idempotent',
  });
  return ok(ctx, {
    announcementId,
    targets: targetCount,
    newTargets,
    pushQueued: true,
    idempotent: true,
  });
}

export async function adminRouteAuthOnly(ctx, permissionName) {
  return requireAdminPermission(ctx, permissionName);
}


export async function adminEinoIndexQueue(ctx) {
  const a = await requireAdminPermission(ctx, 'dashboard.read');
  if (a.response) return a.response;
  const limits = einoPdfIndexLimits(ctx.env);
  const [statusRows, recent, dailyUsage] = await Promise.all([
    queryAll(ctx.env, `SELECT status, COUNT(*) AS count FROM eino_material_index_queue GROUP BY status`),
    queryAll(ctx.env, `SELECT q.material_id AS materialId, m.title, q.status, q.attempts, q.priority,
        q.source_modified_at AS sourceModifiedAt, q.pages_indexed AS pagesIndexed,
        q.pages_estimated AS pagesEstimated, q.characters_indexed AS charactersIndexed, q.last_error AS lastError,
        q.queued_at AS queuedAt, q.updated_at AS updatedAt, q.last_started_at AS lastStartedAt
      FROM eino_material_index_queue q LEFT JOIN materials m ON m.id=q.material_id
      ORDER BY CASE q.status WHEN 'processing' THEN 0 WHEN 'queued' THEN 1 WHEN 'failed' THEN 2 ELSE 3 END,
        q.priority DESC, q.updated_at DESC LIMIT 60`),
    getEinoPdfIndexDailyUsage(ctx.env, utcDayKey()),
  ]);
  const counts = Object.fromEntries(statusRows.map((row) => [String(row.status), Number(row.count || 0)]));
  return ok(ctx, {
    counts,
    queueDepth: Number(counts.queued || 0) + Number(counts.processing || 0),
    queueLimit: limits.queueMax,
    dailyUsage,
    dailyLimits: { pages: limits.dailyPages, documents: limits.dailyDocuments, batchSize: limits.batchSize },
    canManageIndexing: ['super_admin', 'academic_manager'].includes(a.session.staff_role_id),
    recent: recent.map((row) => ({
      ...row,
      attempts: Number(row.attempts || 0), priority: Number(row.priority || 0),
      pagesIndexed: Number(row.pagesIndexed || 0), pagesEstimated: Number(row.pagesEstimated || 0) === 1, charactersIndexed: Number(row.charactersIndexed || 0),
      lastError: String(row.lastError || '').slice(0, 220),
    })),
  });
}

export async function adminEinoUsage(ctx) {
  const a = await requireAdminPermission(ctx, 'dashboard.read');
  if (a.response) return a.response;
  const hours = clampInt(ctx.url.searchParams.get('hours'), 24, 1, 168);
  const since = new Date(Date.now() - hours * 3600000).toISOString();
  const rows = await queryAll(ctx.env, `
    SELECT bucket_started_at AS bucketStartedAt, event_type AS eventType, actor_type AS actorType,
           event_count AS eventCount, total_latency_ms AS totalLatencyMs, last_event_at AS lastEventAt
      FROM eino_telemetry
     WHERE bucket_started_at >= ?
     ORDER BY bucket_started_at DESC, event_type ASC, actor_type ASC
     LIMIT 2000`, since);
  const summaryRows = await queryAll(ctx.env, `
    SELECT event_type AS eventType, actor_type AS actorType,
           SUM(event_count) AS eventCount, SUM(total_latency_ms) AS totalLatencyMs
      FROM eino_telemetry
     WHERE bucket_started_at >= ?
     GROUP BY event_type, actor_type
     ORDER BY eventCount DESC`, since);
  const providerSummary = await queryAll(ctx.env, `
    SELECT capability, provider, model, status, SUM(event_count) AS eventCount,
           SUM(total_latency_ms) AS totalLatencyMs
      FROM eino_provider_telemetry
     WHERE bucket_started_at >= ?
     GROUP BY capability, provider, model, status
     ORDER BY eventCount DESC
     LIMIT 50`, since);
  const detailBuckets = await queryAll(ctx.env, `
    SELECT bucket_started_at AS bucketStartedAt, capability, actor_type AS actorType,
           provider, model, status, event_count AS eventCount,
           total_latency_ms AS totalLatencyMs, last_event_at AS lastEventAt
      FROM eino_provider_telemetry
     WHERE bucket_started_at >= ?
     ORDER BY bucket_started_at DESC, event_count DESC
     LIMIT 100`, since);
  const today = new Date();
  const dayStarted = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate())).toISOString();
  const capabilityUsageRows = await queryAll(ctx.env, `
    SELECT scope_key AS scopeKey, request_count AS unitsUsed
      FROM eino_quota_usage
     WHERE bucket_type='capability_day' AND bucket_started_at=? AND scope_key LIKE 'global:%'`, dayStarted);
  const capabilityUsage = new Map(capabilityUsageRows.map((row) => [String(row.scopeKey).slice('global:'.length), Number(row.unitsUsed || 0)]));
  const capabilityBudgets = Object.entries(EINO_CAPABILITY_BUDGET_DEFAULTS).map(([capability, defaults]) => {
    const prefix = `EINO_${capability.toUpperCase()}_DAILY_`;
    const configuredLimit = Number.parseInt(String(ctx.env[`${prefix}GLOBAL_UNITS`] ?? ''), 10);
    const limit = Number.isSafeInteger(configuredLimit) && configuredLimit >= 0 ? configuredLimit : defaults.global;
    const used = capabilityUsage.get(capability) || 0;
    return { capability, unit: defaults.unit, used, limit, remaining: Math.max(0, limit - used), dayStarted };
  });
  return ok(ctx, {
    hours,
    since,
    limits: {
      window: EINO_WINDOW_LIMIT,
      requestWindow: EINO_REQUEST_WINDOW_LIMIT,
      windowSeconds: EINO_WINDOW_SECONDS,
      studentDaily: positiveInt(ctx.env.EINO_STUDENT_DAILY_LIMIT, EINO_STUDENT_DAILY_LIMIT_DEFAULT),
      guestDaily: positiveInt(ctx.env.EINO_GUEST_DAILY_LIMIT, EINO_GUEST_DAILY_LIMIT_DEFAULT),
      globalDaily: positiveInt(ctx.env.EINO_GLOBAL_DAILY_LIMIT, EINO_GLOBAL_DAILY_LIMIT_DEFAULT),
    },
    summary: summaryRows.map(r => ({
      eventType: r.eventType, actorType: r.actorType, eventCount: Number(r.eventCount || 0),
      averageLatencyMs: r.eventCount ? Math.round(Number(r.totalLatencyMs || 0) / Number(r.eventCount)) : 0,
    })),
    providerSummary: providerSummary.map(r => ({
      capability: r.capability, provider: r.provider, model: r.model, status: r.status,
      eventCount: Number(r.eventCount || 0),
      averageLatencyMs: r.eventCount ? Math.round(Number(r.totalLatencyMs || 0) / Number(r.eventCount)) : 0,
    })),
    capabilityBudgets,
    detailBuckets: detailBuckets.map(r => ({
      ...r,
      eventCount: Number(r.eventCount || 0),
      totalLatencyMs: Number(r.totalLatencyMs || 0),
      averageLatencyMs: r.eventCount ? Math.round(Number(r.totalLatencyMs || 0) / Number(r.eventCount)) : 0,
    })),
    buckets: rows.map(r => ({
      ...r, eventCount: Number(r.eventCount || 0), totalLatencyMs: Number(r.totalLatencyMs || 0),
    })),
  });
}
