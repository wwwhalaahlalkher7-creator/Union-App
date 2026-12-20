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
const PROFILE_COVER_IDS = new Set([
  'blueprint', 'emerald', 'sunset', 'violet', 'sand', 'ocean', 'graphite', 'olive',
]);
const PROFILE_AVATAR_MAX_BYTES = 512 * 1024;

function profileMediaUrl(ctx, key) {
  if (!key) return null;
  const encoded = String(key).split('/').map(encodeURIComponent).join('/');
  return `${new URL(ctx.request.url).origin}/api/v1/media/${encoded}`;
}

/** Keep student-only identifiers private. The authenticated owner may see their
 * own university number and all profile values; every other student receives
 * only fields whose visibility flag is enabled. */
export function serializeStudentProfile(ctx, row, viewerStudentId) {
  const own = String(row.id || row.studentId || '') === String(viewerStudentId || '');
  const coverId = PROFILE_COVER_IDS.has(String(row.profile_cover_id || ''))
    ? String(row.profile_cover_id)
    : 'blueprint';
  const visible = (value) => Number(value) === 1;
  return {
    studentId: row.id || row.studentId,
    fullName: row.fullName || row.full_name || '',
    departmentName: own || visible(row.profile_department_public)
      ? (row.departmentName || row.department_name || null)
      : null,
    semesterName: own || visible(row.profile_semester_public)
      ? (row.semesterName || row.semester_name || null)
      : null,
    bio: own || visible(row.profile_bio_public) ? (row.profile_bio || null) : null,
    location: own || visible(row.profile_location_public) ? (row.profile_location || null) : null,
    coverId,
    avatarUrl: profileMediaUrl(ctx, row.profile_avatar_key),
    isOwnProfile: own,
    ...(own ? {
      studentNumber: row.studentNumber || row.student_number || null,
      privacy: {
        bio: visible(row.profile_bio_public),
        location: visible(row.profile_location_public),
        department: visible(row.profile_department_public),
        semester: visible(row.profile_semester_public),
      },
    } : {}),
  };
}

async function loadStudentProfileRow(ctx, studentId) {
  return queryOne(ctx.env, `SELECT st.id, st.student_number AS studentNumber, st.email,
      st.department_id AS departmentId, st.current_semester_id AS currentSemesterId, st.is_moderator AS isModerator,
      st.full_name AS fullName, st.profile_bio, st.profile_location,
      st.profile_cover_id, st.profile_avatar_key,
      st.profile_bio_public, st.profile_location_public,
      st.profile_department_public, st.profile_semester_public,
      d.name_ar AS departmentName, se.name_ar AS semesterName
    FROM students st
    LEFT JOIN departments d ON d.id = st.department_id
    LEFT JOIN semesters se ON se.id = st.current_semester_id
    WHERE st.id = ? AND st.active = 1 LIMIT 1`, studentId);
}

export async function studentMe(ctx) {
  const a = await studentAuth(ctx);
  if (a.response) return a.response;
  const row = await loadStudentProfileRow(ctx, a.session.student_id);
  if (!row) return error('STUDENT_NOT_FOUND', 'حساب الطالب غير موجود أو غير فعال.', 404, ctx.requestId, ctx.cors);
  return ok(ctx, {
    ...serializeStudentProfile(ctx, row, a.session.student_id),
    email: row.email || null,
    departmentId: row.departmentId || null,
    currentSemesterId: row.currentSemesterId || null,
    isModerator: row.isModerator === 1,
  });
}

export async function studentProfileUpdate(ctx) {
  const a = await studentAuth(ctx);
  if (a.response) return a.response;
  const body = await parseJson(ctx.request);
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    return error('PROFILE_INPUT_INVALID', 'بيانات الملف الشخصي غير صالحة.', 400, ctx.requestId, ctx.cors);
  }

  const updates = [];
  const values = [];
  const textFields = {
    bio: { column: 'profile_bio', max: 180, label: 'النبذة' },
    location: { column: 'profile_location', max: 100, label: 'مكان الإقامة' },
  };
  for (const [key, rule] of Object.entries(textFields)) {
    if (!Object.prototype.hasOwnProperty.call(body, key)) continue;
    const raw = body[key];
    if (raw !== null && typeof raw !== 'string') {
      return error('PROFILE_FIELD_INVALID', `قيمة ${rule.label} غير صالحة.`, 400, ctx.requestId, ctx.cors);
    }
    const value = String(raw || '').trim().replace(/[\u0000-\u001f\u007f]/g, '');
    if (value.length > rule.max) {
      return error('PROFILE_FIELD_TOO_LONG', `${rule.label} يجب ألا تتجاوز ${rule.max} حرفًا.`, 400, ctx.requestId, ctx.cors);
    }
    updates.push(`${rule.column} = ?`);
    values.push(value || null);
  }

  if (Object.prototype.hasOwnProperty.call(body, 'coverId')) {
    const coverId = String(body.coverId || '').trim();
    if (!PROFILE_COVER_IDS.has(coverId)) {
      return error('PROFILE_COVER_INVALID', 'الغلاف المحدد غير متاح في هذا الإصدار.', 400, ctx.requestId, ctx.cors);
    }
    updates.push('profile_cover_id = ?');
    values.push(coverId);
  }

  const privacyFields = {
    showBio: 'profile_bio_public',
    showLocation: 'profile_location_public',
    showDepartment: 'profile_department_public',
    showSemester: 'profile_semester_public',
  };
  for (const [key, column] of Object.entries(privacyFields)) {
    if (!Object.prototype.hasOwnProperty.call(body, key)) continue;
    const value = body[key];
    if (![true, false, 1, 0].includes(value)) {
      return error('PROFILE_PRIVACY_INVALID', 'أحد إعدادات الخصوصية غير صالح.', 400, ctx.requestId, ctx.cors);
    }
    updates.push(`${column} = ?`);
    values.push(value === true || value === 1 ? 1 : 0);
  }

  // A changed avatar is carried in the same PATCH as text, cover and privacy
  // changes. It is validated and stored before the one D1 batch switches the
  // active avatar pointer and applies the rest of the profile update.
  let avatarUpload = null;
  if (Object.prototype.hasOwnProperty.call(body, 'avatarWebpBase64')) {
    if (!ctx.env.MEDIA_BUCKET) {
      return error('R2_NOT_CONFIGURED', 'تخزين الصور غير مهيأ على الخادم.', 503, ctx.requestId, ctx.cors);
    }
    const encoded = body.avatarWebpBase64;
    const maxBase64Length = Math.ceil(PROFILE_AVATAR_MAX_BYTES / 3) * 4;
    if (typeof encoded !== 'string' || encoded.length === 0 || encoded.length > maxBase64Length ||
        !/^[A-Za-z0-9+/]+={0,2}$/.test(encoded)) {
      return error('PROFILE_AVATAR_SIZE_INVALID', 'بيانات الصورة الشخصية غير صالحة أو تتجاوز 512 كيلوبايت.', 413, ctx.requestId, ctx.cors);
    }
    let bytes;
    try {
      const binary = atob(encoded);
      bytes = Uint8Array.from(binary, (character) => character.charCodeAt(0));
    } catch (_) {
      return error('PROFILE_AVATAR_CONTENT_INVALID', 'تعذر فك بيانات الصورة الشخصية.', 400, ctx.requestId, ctx.cors);
    }
    if (bytes.length <= 0 || bytes.length > PROFILE_AVATAR_MAX_BYTES) {
      return error('PROFILE_AVATAR_SIZE_INVALID', 'حجم الصورة الشخصية يجب ألا يتجاوز 512 كيلوبايت.', 413, ctx.requestId, ctx.cors);
    }
    if (bytes.length < 12 || new TextDecoder().decode(bytes.slice(0, 4)) !== 'RIFF' ||
        new TextDecoder().decode(bytes.slice(8, 12)) !== 'WEBP') {
      return error('PROFILE_AVATAR_CONTENT_INVALID', 'محتوى الصورة لا يطابق صيغة WebP.', 400, ctx.requestId, ctx.cors);
    }

    const old = await queryOne(ctx.env, 'SELECT profile_avatar_key FROM students WHERE id=? AND active=1 LIMIT 1', a.session.student_id);
    if (!old) return error('STUDENT_NOT_FOUND', 'حساب الطالب غير موجود أو غير فعال.', 404, ctx.requestId, ctx.cors);
    const oldKey = old.profile_avatar_key || null;
    const digest = await crypto.subtle.digest('SHA-256', bytes);
    const sha = [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
    const month = currentQuotaMonth();
    const reserved = await ctx.env.DB.prepare(`
      UPDATE media_quota
         SET storage_bytes = storage_bytes + ?,
             class_a_used = CASE WHEN quota_month = ? THEN class_a_used + 1 ELSE 1 END,
             quota_month = ?, updated_at=CURRENT_TIMESTAMP
       WHERE id=1 AND storage_bytes + ? <= ?
         AND (CASE WHEN quota_month = ? THEN class_a_used ELSE 0 END) < ?
    `).bind(bytes.length, month, month, bytes.length, R2_MAX_STORAGE_BYTES, month, R2_MAX_CLASS_A_MONTHLY).run();
    if (!reserved.meta?.changes) {
      return error('PROFILE_AVATAR_QUOTA_REACHED', 'تعذر حفظ الصورة بسبب بلوغ حد التخزين الآمن.', 429, ctx.requestId, ctx.cors);
    }

    const key = `media/profile-avatars/${a.session.student_id}/${crypto.randomUUID()}.webp`;
    try {
      await ctx.env.MEDIA_BUCKET.put(key, bytes, {
        httpMetadata: { contentType: 'image/webp', cacheControl: 'public, max-age=86400, s-maxage=604800, immutable' },
        customMetadata: { sha256: sha, ownerType: 'student-avatar' },
      });
    } catch (e) {
      await ctx.env.DB.prepare('UPDATE media_quota SET storage_bytes=MAX(0,storage_bytes-?),updated_at=CURRENT_TIMESTAMP WHERE id=1')
        .bind(bytes.length).run();
      throw e;
    }
    avatarUpload = { key, bytes, sha, oldKey };
    updates.push('profile_avatar_key = ?');
    values.push(key);
  }

  if (!updates.length) return error('PROFILE_UPDATE_EMPTY', 'لم يتم تحديد أي تعديل.', 400, ctx.requestId, ctx.cors);
  values.push(a.session.student_id);
  const updateStatement = ctx.env.DB.prepare(
    `UPDATE students SET ${updates.join(', ')}, updated_at=CURRENT_TIMESTAMP WHERE id=? AND active=1`,
  ).bind(...values);

  try {
    if (avatarUpload) {
      // D1 batch keeps the asset record and all profile fields in one commit.
      await ctx.env.DB.batch([
        ctx.env.DB.prepare(`INSERT INTO media_assets
          (id, object_key, content_type, size_bytes, sha256, original_name, created_by, attached_at)
          VALUES (?,?,?,?,?,'student-avatar',NULL,CURRENT_TIMESTAMP)`)
          .bind(crypto.randomUUID(), avatarUpload.key, 'image/webp', avatarUpload.bytes.length, avatarUpload.sha),
        updateStatement,
      ]);
      const confirmed = await queryOne(ctx.env, 'SELECT profile_avatar_key FROM students WHERE id=? AND active=1 LIMIT 1', a.session.student_id);
      if (confirmed?.profile_avatar_key !== avatarUpload.key) throw new Error('Student avatar reference was not updated.');
    } else {
      await updateStatement.run();
    }
  } catch (e) {
    if (avatarUpload) {
      try {
        await ctx.env.DB.prepare(`UPDATE students SET profile_avatar_key=?, updated_at=CURRENT_TIMESTAMP
          WHERE id=? AND profile_avatar_key=?`).bind(avatarUpload.oldKey, a.session.student_id, avatarUpload.key).run();
      } catch (_) {}
      let removedNewObject = false;
      try {
        await ctx.env.MEDIA_BUCKET.delete(avatarUpload.key);
        removedNewObject = true;
      } catch (_) {}
      if (removedNewObject) {
        try { await ctx.env.DB.prepare('DELETE FROM media_assets WHERE object_key=?').bind(avatarUpload.key).run(); } catch (_) {}
        await ctx.env.DB.prepare('UPDATE media_quota SET storage_bytes=MAX(0,storage_bytes-?),updated_at=CURRENT_TIMESTAMP WHERE id=1')
          .bind(avatarUpload.bytes.length).run();
      }
    }
    throw e;
  }

  // Replace the old object only after the single profile update has committed.
  if (avatarUpload?.oldKey && avatarUpload.oldKey !== avatarUpload.key) {
    try {
      const oldAsset = await queryOne(ctx.env, 'SELECT size_bytes FROM media_assets WHERE object_key=? LIMIT 1', avatarUpload.oldKey);
      await ctx.env.MEDIA_BUCKET.delete(avatarUpload.oldKey);
      await ctx.env.DB.prepare('DELETE FROM media_assets WHERE object_key=?').bind(avatarUpload.oldKey).run();
      if (oldAsset) {
        await ctx.env.DB.prepare('UPDATE media_quota SET storage_bytes=MAX(0,storage_bytes-?),updated_at=CURRENT_TIMESTAMP WHERE id=1')
          .bind(Number(oldAsset.size_bytes || 0)).run();
      }
    } catch (_) {
      // The newly saved profile remains active; a failed cleanup is non-fatal.
    }
  }

  const saved = await loadStudentProfileRow(ctx, a.session.student_id);
  return ok(ctx, serializeStudentProfile(ctx, saved, a.session.student_id));
}

export async function studentProfileAvatarUpload(ctx) {
  const a = await studentAuth(ctx);
  if (a.response) return a.response;
  if (!ctx.env.MEDIA_BUCKET) return error('R2_NOT_CONFIGURED', 'تخزين الصور غير مهيأ على الخادم.', 503, ctx.requestId, ctx.cors);

  let form;
  try { form = await ctx.request.formData(); } catch (_) {
    return error('PROFILE_AVATAR_MULTIPART_REQUIRED', 'تعذر قراءة الصورة المرسلة.', 400, ctx.requestId, ctx.cors);
  }
  const file = form.get('file');
  if (!(file instanceof File)) return error('PROFILE_AVATAR_REQUIRED', 'اختر صورة شخصية أولاً.', 400, ctx.requestId, ctx.cors);
  const type = String(file.type || '').toLowerCase();
  if (type !== 'image/webp') return error('PROFILE_AVATAR_FORMAT_INVALID', 'يجب إرسال الصورة الشخصية بصيغة WebP محسّنة.', 415, ctx.requestId, ctx.cors);
  if (!Number.isFinite(file.size) || file.size <= 0 || file.size > PROFILE_AVATAR_MAX_BYTES) {
    return error('PROFILE_AVATAR_SIZE_INVALID', 'حجم الصورة الشخصية يجب ألا يتجاوز 512 كيلوبايت.', 413, ctx.requestId, ctx.cors);
  }
  const bytes = new Uint8Array(await file.arrayBuffer());
  if (bytes.length < 12 || new TextDecoder().decode(bytes.slice(0, 4)) !== 'RIFF' || new TextDecoder().decode(bytes.slice(8, 12)) !== 'WEBP') {
    return error('PROFILE_AVATAR_CONTENT_INVALID', 'محتوى الصورة لا يطابق صيغة WebP.', 400, ctx.requestId, ctx.cors);
  }

  // Resolve the current avatar and digest before reserving quota so a read or
  // hashing failure cannot leave an unused storage reservation behind.
  const old = await queryOne(ctx.env, 'SELECT profile_avatar_key FROM students WHERE id=? AND active=1 LIMIT 1', a.session.student_id);
  if (!old) return error('STUDENT_NOT_FOUND', 'حساب الطالب غير موجود أو غير فعال.', 404, ctx.requestId, ctx.cors);
  const oldKey = old.profile_avatar_key || null;
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  const sha = [...new Uint8Array(digest)].map(b => b.toString(16).padStart(2, '0')).join('');

  const month = currentQuotaMonth();
  const reserved = await ctx.env.DB.prepare(`
    UPDATE media_quota
       SET storage_bytes = storage_bytes + ?,
           class_a_used = CASE WHEN quota_month = ? THEN class_a_used + 1 ELSE 1 END,
           quota_month = ?, updated_at=CURRENT_TIMESTAMP
     WHERE id=1 AND storage_bytes + ? <= ?
       AND (CASE WHEN quota_month = ? THEN class_a_used ELSE 0 END) < ?
  `).bind(bytes.length, month, month, bytes.length, R2_MAX_STORAGE_BYTES, month, R2_MAX_CLASS_A_MONTHLY).run();
  if (!reserved.meta?.changes) return error('PROFILE_AVATAR_QUOTA_REACHED', 'تعذر حفظ الصورة بسبب بلوغ حد التخزين الآمن.', 429, ctx.requestId, ctx.cors);

  const key = `media/profile-avatars/${a.session.student_id}/${crypto.randomUUID()}.webp`;
  try {
    await ctx.env.MEDIA_BUCKET.put(key, bytes, {
      httpMetadata: { contentType: 'image/webp', cacheControl: 'public, max-age=86400, s-maxage=604800, immutable' },
      customMetadata: { sha256: sha, ownerType: 'student-avatar' },
    });
    await ctx.env.DB.batch([
      ctx.env.DB.prepare(`INSERT INTO media_assets (id, object_key, content_type, size_bytes, sha256, original_name, created_by, attached_at)
        VALUES (?,?,?,?,?,'student-avatar',NULL,CURRENT_TIMESTAMP)`)
        .bind(crypto.randomUUID(), key, 'image/webp', bytes.length, sha),
      ctx.env.DB.prepare('UPDATE students SET profile_avatar_key=?, updated_at=CURRENT_TIMESTAMP WHERE id=? AND active=1')
        .bind(key, a.session.student_id),
    ]);
    const confirmed = await queryOne(ctx.env, 'SELECT profile_avatar_key FROM students WHERE id=? AND active=1 LIMIT 1', a.session.student_id);
    if (confirmed?.profile_avatar_key !== key) throw new Error('Student avatar reference was not updated.');
  } catch (e) {
    // If the D1 batch committed but its follow-up confirmation failed, restore
    // the former pointer before cleaning the new object.
    try {
      await ctx.env.DB.prepare(`UPDATE students SET profile_avatar_key=?, updated_at=CURRENT_TIMESTAMP
        WHERE id=? AND profile_avatar_key=?`).bind(oldKey, a.session.student_id, key).run();
    } catch (_) {}
    let removedNewObject = false;
    try {
      await ctx.env.MEDIA_BUCKET.delete(key);
      removedNewObject = true;
    } catch (_) {}
    if (removedNewObject) {
      try { await ctx.env.DB.prepare('DELETE FROM media_assets WHERE object_key=?').bind(key).run(); } catch (_) {}
      await ctx.env.DB.prepare('UPDATE media_quota SET storage_bytes=MAX(0,storage_bytes-?),updated_at=CURRENT_TIMESTAMP WHERE id=1').bind(bytes.length).run();
    }
    throw e;
  }

  // The new object and DB pointer are in place before the previous avatar is removed.
  if (oldKey && oldKey !== key) {
    try {
      await ctx.env.MEDIA_BUCKET.delete(oldKey);
      const oldAsset = await queryOne(ctx.env, 'SELECT size_bytes FROM media_assets WHERE object_key=? LIMIT 1', oldKey);
      await ctx.env.DB.prepare('DELETE FROM media_assets WHERE object_key=?').bind(oldKey).run();
      if (oldAsset) {
        await ctx.env.DB.prepare('UPDATE media_quota SET storage_bytes=MAX(0,storage_bytes-?),updated_at=CURRENT_TIMESTAMP WHERE id=1')
          .bind(Number(oldAsset.size_bytes || 0)).run();
      }
    } catch (_) {
      // The new avatar remains active. A failed old-object cleanup does not roll
      // back a successful profile update; the asset row remains for later audit.
    }
  }

  const saved = await loadStudentProfileRow(ctx, a.session.student_id);
  return ok(ctx, serializeStudentProfile(ctx, saved, a.session.student_id));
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
