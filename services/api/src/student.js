import {
  headers, json, ok, databaseErrorResponse, error, parseJson, clampInt, queryAll, queryOne, rowMap,
  parseJsonValue, currentQuotaMonth, bearer, sha256, token, pbkdf2Hash, timingSafeEqualHex, makeId, sqlValue, positiveInt,
  PUBLIC_MAX, AUTH_ACCESS_TTL, AUTH_REFRESH_TTL, AUTH_MAX_FAILED, AUTH_LOCK_SECONDS, AUTH_IP_WINDOW_SECONDS,
  AUTH_IP_LOGIN_LIMIT, AUTH_IP_REFRESH_LIMIT, PBKDF2_ITERATIONS, XP_DAILY_CAP, XP_LEVEL_BASE,
  EINO_MAX_MESSAGE, EINO_MAX_CONTEXT, EINO_WINDOW_SECONDS, EINO_WINDOW_LIMIT,
  EINO_STUDENT_DAILY_LIMIT_DEFAULT, EINO_GUEST_DAILY_LIMIT_DEFAULT, EINO_GLOBAL_DAILY_LIMIT_DEFAULT,
  R2_MAX_OBJECT_BYTES, R2_MAX_STORAGE_BYTES, R2_MAX_CLASS_A_MONTHLY, R2_MAX_UPLOAD_FILES_PER_REQUEST, R2_ALLOWED_TYPES,
} from './core.js';
import { auth, issueSession, staffAuth, studentAuth } from './auth.js';
export async function studentMe(ctx) {
  const a = await studentAuth(ctx);
  if (a.response) return a.response;
  const row = await queryOne(
    ctx.env,
    `SELECT st.id AS studentId, st.student_number AS studentNumber, st.full_name AS fullName, st.email, st.department_id AS departmentId, d.name_ar AS departmentName, st.current_semester_id AS currentSemesterId, se.name_ar AS semesterName, st.is_moderator AS isModerator FROM students st LEFT JOIN departments d ON d.id = st.department_id LEFT JOIN semesters se ON se.id = st.current_semester_id WHERE st.id = ? AND st.active = 1`,
    a.session.student_id,
  );
  return ok(ctx, row || sanitizeSession(a.session));
}

export async function updateStudentSemester(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const body = await parseJson(ctx.request);
  const semesterId = String(body?.semesterId || '').trim();
  if (!semesterId) return error('SEMESTER_REQUIRED', 'اختر الفصل الدراسي.', 400, ctx.requestId, ctx.cors);
  const semester = await queryOne(ctx.env, 'SELECT id FROM semesters WHERE id=? AND active=1 LIMIT 1', semesterId);
  if (!semester) return error('SEMESTER_NOT_FOUND', 'الفصل الدراسي غير موجود أو غير نشط.', 400, ctx.requestId, ctx.cors);
  await ctx.env.DB.prepare('UPDATE students SET current_semester_id=?, updated_at=CURRENT_TIMESTAMP WHERE id=? AND active=1')
    .bind(semesterId, a.session.student_id).run();
  return ok(ctx, { updated: true, semesterId });
}

export async function studentStats(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const aggregate = await queryOne(ctx.env, 'SELECT COALESCE(SUM(xp),0) AS xp_total FROM xp_events WHERE student_id=?', a.session.student_id);
  const xpTotal = Math.max(0, Number(aggregate?.xp_total || 0));
  const level = Math.floor(xpTotal / XP_LEVEL_BASE) + 1;
  await ctx.env.DB.prepare(`
    INSERT INTO student_stats (student_id, xp_total, level) VALUES (?, ?, ?)
    ON CONFLICT(student_id) DO UPDATE SET xp_total=excluded.xp_total, level=excluded.level, updated_at=CURRENT_TIMESTAMP
  `).bind(a.session.student_id, xpTotal, level).run();
  return ok(ctx, { xp_total: xpTotal, level, updated_at: new Date().toISOString() });
}

const DEFAULT_NOTIFICATION_PREFERENCES = Object.freeze({
  announcements: true, news: true, events: true, achievements: true, academic: true,
  lectureReminders: false,
});

function notificationPreferenceValue(value) {
  return value === true || value === 1 || value === '1';
}

function normalizeNotificationPreferences(row) {
  return {
    announcements: row ? notificationPreferenceValue(row.announcements) : DEFAULT_NOTIFICATION_PREFERENCES.announcements,
    news: row ? notificationPreferenceValue(row.news) : DEFAULT_NOTIFICATION_PREFERENCES.news,
    events: row ? notificationPreferenceValue(row.events) : DEFAULT_NOTIFICATION_PREFERENCES.events,
    achievements: row ? notificationPreferenceValue(row.achievements) : DEFAULT_NOTIFICATION_PREFERENCES.achievements,
    academic: row ? notificationPreferenceValue(row.academic) : DEFAULT_NOTIFICATION_PREFERENCES.academic,
    // Lecture reminders run locally on the device and are deliberately opt-in.
    lectureReminders: row ? notificationPreferenceValue(row.lecture_reminders) : DEFAULT_NOTIFICATION_PREFERENCES.lectureReminders,
  };
}

export async function studentNotificationPreferencesGet(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const row = await queryOne(ctx.env,
    'SELECT announcements, news, events, achievements, academic, lecture_reminders FROM student_notification_preferences WHERE student_id=? LIMIT 1',
    a.session.student_id,
  );
  return ok(ctx, normalizeNotificationPreferences(row));
}

export async function studentNotificationPreferencesUpdate(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const body = await parseJson(ctx.request);
  const allowed = ['announcements', 'news', 'events', 'achievements', 'academic', 'lectureReminders'];
  const supplied = allowed.filter((key) => Object.prototype.hasOwnProperty.call(body || {}, key));
  if (!supplied.length) return error('NOTIFICATION_PREFERENCES_EMPTY', 'لم يتم تحديد إعدادات للتحديث.', 400, ctx.requestId, ctx.cors);
  for (const key of supplied) {
    const value = body[key];
    if (![true, false, 1, 0].includes(value)) {
      return error('NOTIFICATION_PREFERENCE_INVALID', `قيمة الإعداد ${key} غير صالحة.`, 400, ctx.requestId, ctx.cors);
    }
  }
  const columns = {
    announcements: 'announcements',
    news: 'news',
    events: 'events',
    achievements: 'achievements',
    academic: 'academic',
    lectureReminders: 'lecture_reminders',
  };
  const suppliedColumns = supplied.map((key) => columns[key]);
  const placeholders = suppliedColumns.map(() => '?').join(', ');
  const updates = suppliedColumns.map((column) => `${column}=excluded.${column}`).join(', ');
  await ctx.env.DB.prepare(`
    INSERT INTO student_notification_preferences
      (student_id, ${suppliedColumns.join(', ')}, updated_at)
    VALUES (?, ${placeholders}, CURRENT_TIMESTAMP)
    ON CONFLICT(student_id) DO UPDATE SET
      ${updates}, updated_at=CURRENT_TIMESTAMP
  `).bind(
    a.session.student_id,
    ...supplied.map((key) => notificationPreferenceValue(body[key]) ? 1 : 0),
  ).run();
  const saved = await queryOne(ctx.env,
    'SELECT announcements, news, events, achievements, academic, lecture_reminders FROM student_notification_preferences WHERE student_id=? LIMIT 1',
    a.session.student_id,
  );
  return ok(ctx, normalizeNotificationPreferences(saved));
}

const NOTIFICATION_PREFERENCE_CASE = `CASE
  WHEN lower(trim(COALESCE(a.type, ''))) IN ('news') THEN COALESCE(np.news, 1)
  WHEN lower(trim(COALESCE(a.type, ''))) IN ('event', 'events', 'activity', 'activities') THEN COALESCE(np.events, 1)
  WHEN lower(trim(COALESCE(a.type, ''))) IN ('achievement', 'achievements') THEN COALESCE(np.achievements, 1)
  WHEN lower(trim(COALESCE(a.type, ''))) IN ('academic', 'academic_update', 'material', 'materials', 'schedule') THEN COALESCE(np.academic, 1)
  ELSE COALESCE(np.announcements, 1)
END`;

export async function studentNotifications(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const limit = clampInt(ctx.url.searchParams.get('limit'), 50, 1, 100);
  const announcementRows = await queryAll(ctx.env, `
    SELECT nt.id, nt.announcement_id, nt.delivered_at, nt.read_at,
           a.title, a.body, a.type, a.publish_at, a.expires_at,
           a.type AS notification_category, NULL AS content_type, NULL AS content_id
      FROM notification_targets nt
      JOIN announcements a ON a.id = nt.announcement_id
      LEFT JOIN student_notification_preferences np ON np.student_id = nt.student_id
     WHERE nt.student_id = ? AND a.status = 'published'
       AND (a.publish_at IS NULL OR a.publish_at <= CURRENT_TIMESTAMP)
       AND (a.expires_at IS NULL OR a.expires_at > CURRENT_TIMESTAMP)
       AND ${NOTIFICATION_PREFERENCE_CASE} = 1
     ORDER BY COALESCE(a.publish_at, a.created_at) DESC LIMIT ?`,
  a.session.student_id, limit);
  const chatReportRows = await queryAll(ctx.env, `
    SELECT 'chat-report:' || n.id AS id, n.reported_message_id AS announcement_id,
           n.created_at AS delivered_at, n.read_at,
           'بلاغ عن رسالة في المحادثة العامة' AS title,
           'تم الإبلاغ عن رسالة في المحادثة العامة. اضغط لفتح الرسالة ومراجعتها.' AS body,
           'chat_report' AS type, n.created_at AS publish_at, NULL AS expires_at,
           'chat_report' AS notification_category, 'chat_message' AS content_type,
           n.reported_message_id AS content_id
      FROM student_chat_report_notifications n
     WHERE n.moderator_student_id = ?
     ORDER BY n.created_at DESC LIMIT ?`,
  a.session.student_id, limit);
  const rows = [...announcementRows, ...chatReportRows]
    .sort((left, right) => String(right.publish_at || right.delivered_at || '').localeCompare(String(left.publish_at || left.delivered_at || '')))
    .slice(0, limit);
  const unread = rows.filter(r => !r.read_at).length;
  return ok(ctx, rows, {count: rows.length, unread});
}

export async function studentNotificationRead(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const body = await parseJson(ctx.request);
  const ids = Array.isArray(body?.ids) ? body.ids.map(String).filter(Boolean).slice(0, 100) : [];
  if (!ids.length) return error('NOTIFICATION_IDS_REQUIRED', 'معرّفات الإشعارات مطلوبة.', 400, ctx.requestId, ctx.cors);
  const normalIds = ids.filter(id => !id.startsWith('chat-report:'));
  const chatIds = ids.filter(id => id.startsWith('chat-report:')).map(id => id.substring('chat-report:'.length));
  let updated = 0;
  if (normalIds.length) {
    const marks = normalIds.map(() => '?').join(',');
    const result = await ctx.env.DB.prepare(
      `UPDATE notification_targets SET read_at = COALESCE(read_at, ?)
       WHERE student_id = ? AND id IN (${marks})`
    ).bind(new Date().toISOString(), a.session.student_id, ...normalIds).run();
    updated += Number(result.meta?.changes || 0);
  }
  if (chatIds.length) {
    const marks = chatIds.map(() => '?').join(',');
    const result = await ctx.env.DB.prepare(
      `UPDATE student_chat_report_notifications SET read_at = COALESCE(read_at, CURRENT_TIMESTAMP)
       WHERE moderator_student_id = ? AND id IN (${marks})`
    ).bind(a.session.student_id, ...chatIds).run();
    updated += Number(result.meta?.changes || 0);
  }
  return ok(ctx, {updated});
}

export async function registerNotificationDevice(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const body = await parseJson(ctx.request);
  const tokenValue = String(body?.token || '').trim();
  const platform = String(body?.platform || '').trim().toLowerCase();
  const appVersion = String(body?.appVersion || '').trim().slice(0, 64) || null;
  if (!tokenValue || tokenValue.length > 4096) return error('DEVICE_TOKEN_INVALID', 'رمز الجهاز غير صالح.', 400, ctx.requestId, ctx.cors);
  if (!['android','ios','web'].includes(platform)) return error('DEVICE_PLATFORM_INVALID', 'منصة الجهاز غير مدعومة.', 400, ctx.requestId, ctx.cors);
  const existing = await queryOne(ctx.env, 'SELECT id FROM notification_devices WHERE student_id = ? AND token = ?', a.session.student_id, tokenValue);
  const id = existing?.id || crypto.randomUUID();
  await ctx.env.DB.prepare(`INSERT INTO notification_devices (id, student_id, platform, token, app_version, active, last_seen_at, updated_at) VALUES (?, ?, ?, ?, ?, 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP) ON CONFLICT(student_id, token) DO UPDATE SET platform=excluded.platform, app_version=excluded.app_version, active=1, last_seen_at=CURRENT_TIMESTAMP, updated_at=CURRENT_TIMESTAMP`).bind(id, a.session.student_id, platform, tokenValue, appVersion).run();
  return ok(ctx, {id, registered: true});
}

export async function unregisterNotificationDevice(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const body = await parseJson(ctx.request);
  const tokenValue = String(body?.token || '').trim();
  if (!tokenValue) return error('DEVICE_TOKEN_REQUIRED', 'رمز الجهاز مطلوب.', 400, ctx.requestId, ctx.cors);
  await ctx.env.DB.prepare('UPDATE notification_devices SET active=0, updated_at=CURRENT_TIMESTAMP WHERE student_id=? AND token=?').bind(a.session.student_id, tokenValue).run();
  return ok(ctx, {unregistered: true});
}


export async function studentNotificationDelete(ctx, id) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  if (id.startsWith('chat-report:')) {
    const chatId = id.substring('chat-report:'.length);
    const result = await ctx.env.DB.prepare(
      'DELETE FROM student_chat_report_notifications WHERE id=? AND moderator_student_id=?'
    ).bind(chatId, a.session.student_id).run();
    if (!Number(result.meta?.changes || 0)) return error('NOTIFICATION_NOT_FOUND', 'الإشعار غير موجود.', 404, ctx.requestId, ctx.cors);
    return ok(ctx, {id, deleted: true});
  }
  const target = await queryOne(ctx.env, 'SELECT id FROM notification_targets WHERE id=? AND student_id=? LIMIT 1', id, a.session.student_id);
  if (!target) return error('NOTIFICATION_NOT_FOUND', 'الإشعار غير موجود.', 404, ctx.requestId, ctx.cors);
  await ctx.env.DB.batch([
    ctx.env.DB.prepare('DELETE FROM notification_dispatch_queue WHERE notification_target_id=?').bind(id),
    ctx.env.DB.prepare('DELETE FROM notification_targets WHERE id=? AND student_id=?').bind(id, a.session.student_id),
  ]);
  return ok(ctx, { id, deleted: true });
}
