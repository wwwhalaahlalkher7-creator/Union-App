import {
  headers, json, ok, databaseErrorResponse, error, parseJson, clampInt, queryAll, queryOne, rowMap,
  parseJsonValue, currentQuotaMonth, bearer, sha256, token, pbkdf2Hash, timingSafeEqualHex, makeId, sqlValue, positiveInt,
  PUBLIC_MAX, AUTH_ACCESS_TTL, AUTH_REFRESH_TTL, AUTH_MAX_FAILED, AUTH_LOCK_SECONDS, AUTH_IP_WINDOW_SECONDS,
  AUTH_IP_LOGIN_LIMIT, AUTH_IP_REFRESH_LIMIT, PBKDF2_ITERATIONS, XP_DAILY_CAP, XP_LEVEL_BASE, PDF_MATERIAL_MAX_XP,
  EINO_MAX_MESSAGE, EINO_MAX_CONTEXT, EINO_WINDOW_SECONDS, EINO_WINDOW_LIMIT,
  EINO_STUDENT_DAILY_LIMIT_DEFAULT, EINO_GUEST_DAILY_LIMIT_DEFAULT, EINO_GLOBAL_DAILY_LIMIT_DEFAULT,
  R2_MAX_OBJECT_BYTES, R2_MAX_STORAGE_BYTES, R2_MAX_CLASS_A_MONTHLY, R2_MAX_UPLOAD_FILES_PER_REQUEST, R2_ALLOWED_TYPES,
} from './core.js';
import { studentAuth } from './auth.js';

const BADGE_DEFINITIONS = Object.freeze([
  Object.freeze({ id:'badge-first-step', name_ar:'البداية', description_ar:'ابدأ أول تقدم دراسي موثق.', icon_url:null, rule_type:'progress_events', rule_value:1, active:1, sort_order:10 }),
  Object.freeze({ id:'badge-first-complete', name_ar:'أول إنجاز', description_ar:'أكمل أول ملف دراسي.', icon_url:null, rule_type:'completed_materials', rule_value:1, active:1, sort_order:20 }),
  Object.freeze({ id:'badge-five-complete', name_ar:'خمسة ملفات', description_ar:'أكمل 5 ملفات دراسية.', icon_url:null, rule_type:'completed_materials', rule_value:5, active:1, sort_order:30 }),
  Object.freeze({ id:'badge-ten-complete', name_ar:'عشرة ملفات', description_ar:'أكمل 10 ملفات دراسية.', icon_url:null, rule_type:'completed_materials', rule_value:10, active:1, sort_order:40 }),
  Object.freeze({ id:'badge-level-5', name_ar:'المستوى 5', description_ar:'وصل إلى المستوى الخامس.', icon_url:null, rule_type:'level', rule_value:5, active:1, sort_order:50 }),
  Object.freeze({ id:'badge-500-xp', name_ar:'500 XP', description_ar:'اجمع 500 XP من أنشطتك الدراسية.', icon_url:null, rule_type:'xp_total', rule_value:500, active:1, sort_order:60 }),
]);

export async function semesters(ctx) { const rows = await queryAll(ctx.env, 'SELECT * FROM semesters WHERE active = 1 ORDER BY academic_year DESC, number'); return ok(ctx, rows); }

export async function departments(ctx) { const rows = await queryAll(ctx.env, 'SELECT * FROM departments WHERE active = 1 ORDER BY sort_order, name_ar'); return ok(ctx, rows); }

export async function subjects(ctx) {
  const semesterId = ctx.url.searchParams.get('semesterId'); const departmentId = ctx.url.searchParams.get('departmentId');
  const a = await studentAuth(ctx, false);
  if (a?.response) return a.response;
  const effectiveDepartment = a?.session?.department_id || departmentId;
  if (!effectiveDepartment) return error('DEPARTMENT_REQUIRED', 'التخصص مطلوب.', 400, ctx.requestId, ctx.cors);
  const rows = await queryAll(ctx.env, 'SELECT * FROM subjects WHERE active = 1 AND department_id = ? AND (? IS NULL OR semester_id = ?) ORDER BY sort_order, name_ar', effectiveDepartment, semesterId, semesterId);
  return ok(ctx, rows);
}

export async function effectiveStudentSemester(ctx, session, requested) {
  if (requested) {
    const row = await queryOne(ctx.env, 'SELECT id FROM semesters WHERE id = ? AND active = 1', requested);
    if (!row) return { error: error('SEMESTER_NOT_FOUND', 'الفصل الدراسي غير موجود.', 404, ctx.requestId, ctx.cors) };
    return { id: requested };
  }
  if (session.current_semester_id) {
    const row = await queryOne(ctx.env, 'SELECT id FROM semesters WHERE id = ? AND active = 1', session.current_semester_id);
    if (row) return { id: row.id };
  }
  const current = await queryOne(ctx.env, 'SELECT id FROM semesters WHERE active = 1 ORDER BY is_current DESC, academic_year DESC, number DESC LIMIT 1');
  return { id: current?.id || null };
}

export async function effectiveMaterialSemester(ctx, session, requested) {
  if (requested) {
    // Materials intentionally allow browsing historical semesters. A previous
    // semester may be archived/inactive while its study files remain useful.
    const row = await queryOne(ctx.env, 'SELECT id FROM semesters WHERE id = ?', requested);
    if (!row) return { error: error('SEMESTER_NOT_FOUND', 'الفصل الدراسي غير موجود.', 404, ctx.requestId, ctx.cors) };
    return { id: requested };
  }
  if (session.current_semester_id) {
    const row = await queryOne(ctx.env, 'SELECT id FROM semesters WHERE id = ?', session.current_semester_id);
    if (row) return { id: row.id };
  }
  const current = await queryOne(ctx.env, 'SELECT id FROM semesters WHERE active = 1 ORDER BY is_current DESC, academic_year DESC, number DESC LIMIT 1');
  return { id: current?.id || null };
}

export async function materials(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const requestedSemester = ctx.url.searchParams.get('semesterId');
  const subjectId = ctx.url.searchParams.get('subjectId');
  const limit = clampInt(ctx.url.searchParams.get('limit'), 50, 1, 100);
  const offset = clampInt(ctx.url.searchParams.get('offset'), 0, 0, 100000);
  const semester = await effectiveMaterialSemester(ctx, a.session, requestedSemester);
  if (semester.error) return semester.error;
  const rows = await queryAll(ctx.env, `SELECT m.id, m.subject_id, m.title, m.description, m.mime_type, m.size_bytes, m.pinned, m.sort_order, m.created_at, m.updated_at, m.drive_modified_at, COALESCE(m.drive_modified_at, m.updated_at, m.created_at) AS modified_at, s.code AS subject_code, s.name_ar AS subject_name, s.name_en AS subject_name_en, s.semester_id, s.department_id
    FROM materials m JOIN subjects s ON s.id = m.subject_id
    WHERE m.active = 1 AND lower(trim(COALESCE(m.mime_type, ''))) = 'application/pdf'
      AND COALESCE(m.content_type, 'material') = 'material' AND s.active = 1 AND s.department_id = ?
      AND (? IS NULL OR s.semester_id = ?)
      AND (? IS NULL OR m.subject_id = ?)
    ORDER BY m.pinned DESC, s.sort_order, s.name_ar, m.sort_order, m.title, m.id LIMIT ? OFFSET ?`,
    a.session.department_id, semester.id, semester.id, subjectId, subjectId, limit + 1, offset);
  const hasMore = rows.length > limit;
  const pageRows = hasMore ? rows.slice(0, limit) : rows;
  const data = pageRows.map(row => ({
    ...row,
    file_url: `/api/v1/materials/${encodeURIComponent(row.id)}/file`,
  }));
  return ok(ctx, data, {
    semesterId: semester.id,
    departmentId: a.session.department_id,
    count: data.length,
    limit,
    offset,
    hasMore,
    nextOffset: offset + data.length,
  });
}


export async function exams(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const semester = await effectiveMaterialSemester(ctx, a.session, ctx.url.searchParams.get('semesterId'));
  if (semester.error) return semester.error;
  const subjectId = ctx.url.searchParams.get('subjectId');
  const limit = clampInt(ctx.url.searchParams.get('limit'), 100, 1, 500);
  const rows = await queryAll(ctx.env, `SELECT m.id, m.subject_id, m.title, m.description, m.mime_type, m.size_bytes,
      m.created_at, m.updated_at, m.drive_modified_at, COALESCE(m.drive_modified_at, m.updated_at, m.created_at) AS modified_at,
      s.code AS subject_code, s.name_ar AS subject_name, s.name_en AS subject_name_en, s.semester_id, s.department_id
    FROM materials m JOIN subjects s ON s.id=m.subject_id
    WHERE m.active=1 AND lower(trim(COALESCE(m.mime_type,'')))='application/pdf'
      AND COALESCE(m.content_type,'material')='exam' AND s.active=1 AND s.department_id=?
      AND (? IS NULL OR s.semester_id=?) AND (? IS NULL OR m.subject_id=?)
    ORDER BY s.sort_order, s.name_ar, m.sort_order, m.title LIMIT ?`,
    a.session.department_id, semester.id, semester.id, subjectId, subjectId, limit);
  return ok(ctx, rows.map(row => ({ ...row, file_url: `/api/v1/materials/${encodeURIComponent(row.id)}/file` })),
    { semesterId: semester.id, departmentId: a.session.department_id, count: rows.length, limit });
}

export async function materialById(ctx, id) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const row = await queryOne(ctx.env, `SELECT m.*, s.name_ar AS subject_name, s.name_en AS subject_name_en, s.code AS subject_code, s.semester_id, s.department_id FROM materials m JOIN subjects s ON s.id = m.subject_id WHERE m.id = ? AND m.active = 1 AND lower(trim(COALESCE(m.mime_type, ''))) = 'application/pdf' AND s.active = 1 AND s.department_id = ?`, id, a.session.department_id);
  if (!row) return error('MATERIAL_NOT_FOUND', 'المادة غير موجودة أو غير متاحة لهذا الطالب.', 404, ctx.requestId, ctx.cors);
  delete row.drive_file_id;
  delete row.drive_url;
  delete row.drive_web_view_url;
  row.file_url = `/api/v1/materials/${encodeURIComponent(row.id)}/file`;
  return ok(ctx, row);
}

export async function materialFile(ctx, id) {
  const a = await studentAuth(ctx);
  if (a.response) return a.response;

  const row = await queryOne(ctx.env, `
    SELECT m.id, m.drive_file_id, m.drive_url, m.mime_type, m.size_bytes
    FROM materials m
    JOIN subjects s ON s.id = m.subject_id
    WHERE m.id = ? AND m.active = 1 AND s.active = 1 AND s.department_id = ?
  `, id, a.session.department_id);

  if (!row) return error('MATERIAL_NOT_FOUND', 'الملف غير موجود أو غير متاح لهذا الطالب.', 404, ctx.requestId, ctx.cors);
  if (String(row.mime_type || '').trim().toLowerCase() !== 'application/pdf') {
    return error('MATERIAL_FORMAT_UNSUPPORTED', 'يدعم تطبيق الطلاب ملفات PDF فقط.', 415, ctx.requestId, ctx.cors);
  }

  let upstreamUrl = null;
  const driveFileId = row.drive_file_id ? encodeURIComponent(row.drive_file_id) : null;
  if (driveFileId) {
    // The student never receives this URL. The Worker is the only component
    // that talks to the upstream storage provider.
    upstreamUrl = `https://drive.google.com/uc?export=download&id=${driveFileId}`;
  } else if (row.drive_url) {
    try {
      const candidate = new URL(row.drive_url);
      if (candidate.hostname === 'drive.google.com' || candidate.hostname.endsWith('.googleusercontent.com')) {
        upstreamUrl = candidate.toString();
      }
    } catch (_) {}
  }

  if (!upstreamUrl) {
    return error('MATERIAL_FILE_UNAVAILABLE', 'ملف المادة غير متاح حاليًا.', 404, ctx.requestId, ctx.cors);
  }

  const upstreamHeaders = new Headers();
  const range = ctx.request.headers.get('Range');
  if (range) upstreamHeaders.set('Range', range);
  const ifRange = ctx.request.headers.get('If-Range');
  if (ifRange) upstreamHeaders.set('If-Range', ifRange);
  upstreamHeaders.set('Accept', 'application/pdf');

  const upstream = await fetch(upstreamUrl, {
    method: 'GET',
    headers: upstreamHeaders,
    redirect: 'follow',
  });

  // Preserve Range Not Satisfiable so the client can discard an obsolete
  // partial download and restart from byte zero instead of receiving a 502.
  if (upstream.status === 416) {
    const rangeHeaders = { ...ctx.cors, 'cache-control': 'no-store' };
    for (const name of ['content-range', 'etag', 'last-modified', 'accept-ranges']) {
      const value = upstream.headers.get(name);
      if (value) rangeHeaders[name] = value;
    }
    return new Response(null, { status: 416, headers: rangeHeaders });
  }

  const upstreamContentType = (upstream.headers.get('content-type') || '').toLowerCase();
  const storedMimeType = String(row.mime_type || '').toLowerCase();
  const contentType = upstreamContentType || storedMimeType || 'application/pdf';
  const upstreamLooksPdf = upstreamContentType.includes('pdf') ||
    (!upstreamContentType || upstreamContentType.includes('octet-stream')) && storedMimeType.includes('pdf');
  if (!upstream.ok || !upstreamLooksPdf) {
    console.error(`[${ctx.requestId}] material file upstream failed`, {
      materialId: id,
      status: upstream.status,
      contentType,
    });
    return error('MATERIAL_FILE_UNAVAILABLE', 'تعذر تحميل ملف المادة حاليًا.', 502, ctx.requestId, ctx.cors);
  }

  const headers = {
    ...ctx.cors,
    'content-type': 'application/pdf',
    'content-disposition': 'inline',
    'cache-control': 'private, max-age=300',
    'x-content-type-options': 'nosniff',
    'accept-ranges': upstream.headers.get('accept-ranges') || 'bytes',
  };

  for (const name of ['content-length', 'content-range', 'etag', 'last-modified']) {
    const value = upstream.headers.get(name);
    if (value) headers[name] = value;
  }

  return new Response(upstream.body, {
    status: upstream.status,
    headers,
  });
}

export async function schedule(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const requestedSemester = ctx.url.searchParams.get('semesterId');
  const effective = await effectiveStudentSemester(ctx, a.session, requestedSemester);
  if (effective.error) return effective.error;
  if (!effective.id) return ok(ctx, { semester: null, department: null, items: [], days: [] });

  // These three independent reads do not depend on each other. Run them
  // together so schedule latency is bounded by the slowest query, not their sum.
  const [semester, department, rows] = await Promise.all([
    queryOne(ctx.env,
      'SELECT id, name_ar, name_en, academic_year, number FROM semesters WHERE id = ? AND active = 1',
      effective.id),
    queryOne(ctx.env,
      'SELECT id, name_ar, name_en, code FROM departments WHERE id = ? AND active = 1',
      a.session.department_id),
    queryAll(ctx.env, `
    SELECT sch.id, sch.semester_id, sch.department_id, sch.subject_id,
           sch.day_of_week, sch.start_time, sch.end_time, sch.room, sch.lecturer,
           s.code AS subject_code, s.name_ar AS subject_name, s.name_en AS subject_name_en
    FROM schedules sch
    LEFT JOIN subjects s ON s.id = sch.subject_id
    WHERE sch.active = 1 AND sch.department_id = ? AND sch.semester_id = ?
    ORDER BY sch.day_of_week, sch.start_time, sch.end_time, s.sort_order, s.name_ar`,
    a.session.department_id, effective.id),
  ]);

  const items = rows.map(row => ({
    id: row.id, semesterId: row.semester_id, departmentId: row.department_id,
    subjectId: row.subject_id, subjectCode: row.subject_code,
    subjectName: row.subject_name || 'مادة غير محددة', subjectNameEn: row.subject_name_en || 'Unassigned subject',
    dayOfWeek: row.day_of_week, startTime: row.start_time, endTime: row.end_time,
    room: row.room, lecturer: row.lecturer,
  }));
  const days = [...new Set(items.map(item => item.dayOfWeek))].sort((a, b) => a - b);
  return ok(ctx, { semester, department, items, days }, {
    semesterId: effective.id, departmentId: a.session.department_id, count: items.length,
  });
}

export async function progress(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const rows = await queryAll(ctx.env, `SELECT mp.*, m.title AS material_title, s.name_ar AS subject_name
    FROM material_progress mp
    JOIN materials m ON m.id = mp.material_id
    JOIN subjects s ON s.id = m.subject_id
    WHERE mp.student_id = ? AND m.active = 1 AND s.active = 1
      AND lower(trim(COALESCE(m.mime_type, ''))) = 'application/pdf'
    ORDER BY mp.last_opened_at DESC LIMIT 100`, a.session.student_id);
  const summary = await queryOne(ctx.env, `SELECT
      COUNT(*) AS started,
      SUM(CASE WHEN progress_percent >= 100 THEN 1 ELSE 0 END) AS completed,
      0 AS active_seconds,
      COALESCE(MAX(progress_percent), 0) AS max_progress
    FROM material_progress mp
    JOIN materials m ON m.id = mp.material_id
    JOIN subjects s ON s.id = m.subject_id
    WHERE mp.student_id = ? AND m.active = 1 AND s.active = 1
      AND lower(trim(COALESCE(m.mime_type, ''))) = 'application/pdf'`, a.session.student_id);
  return ok(ctx, rows, { summary: summary || { started: 0, completed: 0, active_seconds: 0, max_progress: 0 } });
}

export async function xp(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  // xp_events is the source of truth. student_stats is a cached aggregate and
  // may be missing for older students or after a partial migration. Rebuild it
  // on read so the XP screen cannot silently stay at zero.
  const [events, aggregate] = await Promise.all([
    queryAll(ctx.env, 'SELECT event_type, source_id, xp, created_at FROM xp_events WHERE student_id = ? ORDER BY created_at DESC LIMIT 100', a.session.student_id),
    queryOne(ctx.env, 'SELECT COALESCE(SUM(xp), 0) AS xp_total FROM xp_events WHERE student_id = ?', a.session.student_id),
  ]);
  const total = Math.max(0, Number(aggregate?.xp_total || 0));
  const level = calculateLevel(total);
  await ctx.env.DB.prepare(`
    INSERT INTO student_stats (student_id, xp_total, level)
    VALUES (?, ?, ?)
    ON CONFLICT(student_id) DO UPDATE SET
      xp_total = excluded.xp_total,
      level = excluded.level,
      updated_at = CURRENT_TIMESTAMP
  `).bind(a.session.student_id, total, level).run();
  const levelStartXp = XP_LEVEL_BASE * (level - 1);
  const levelXp = Math.max(0, total - levelStartXp);
  return ok(ctx, {
    stats: { xp_total: total, level, level_xp: levelXp, next_level_xp: XP_LEVEL_BASE, level_start_xp: levelStartXp },
    events,
  });
}

export async function badges(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;

  // Badge eligibility is derived from immutable activity metrics. The catalogue
  // read and the award write are deliberately independent so a single stale
  // student_badges row/table cannot make the whole profile/system screen fail.
  // The catalogue is versioned with the backend code. Existing DB tables are
  // retained for historical award timestamps, never as editable definitions.
  const definitions = BADGE_DEFINITIONS;

  const metrics = await queryOne(ctx.env, `
    SELECT
      (SELECT COALESCE(SUM(xp),0) FROM xp_events WHERE student_id=?) AS xp_total,
      (SELECT COUNT(*) FROM material_progress_events e JOIN materials m ON m.id=e.material_id JOIN subjects s ON s.id=m.subject_id WHERE e.student_id=? AND m.active=1 AND s.active=1 AND lower(trim(COALESCE(m.mime_type,'')))='application/pdf') AS progress_events,
      (SELECT COUNT(*) FROM material_progress mp JOIN materials m ON m.id=mp.material_id JOIN subjects s ON s.id=m.subject_id WHERE mp.student_id=? AND mp.progress_percent>=100 AND m.active=1 AND s.active=1 AND lower(trim(COALESCE(m.mime_type,'')))='application/pdf') AS completed_materials
  `, a.session.student_id, a.session.student_id, a.session.student_id);
  const xpTotal = Number(metrics?.xp_total || 0);
  const values = {
    xp_total: xpTotal,
    level: calculateLevel(xpTotal),
    progress_events: Number(metrics?.progress_events || 0),
    completed_materials: Number(metrics?.completed_materials || 0),
  };

  const eligible = definitions.filter((badge) => {
    const current = Number(values[badge.rule_type] || 0);
    return Number(badge.rule_value || 0) > 0 && current >= Number(badge.rule_value);
  });

  let awardedRows = [];
  try {
    if (eligible.length) {
      const results = await ctx.env.DB.batch(eligible.map((badge) =>
        ctx.env.DB.prepare('INSERT INTO student_badges(student_id,badge_id) VALUES(?,?) ON CONFLICT(student_id,badge_id) DO NOTHING').bind(a.session.student_id, badge.id)
      ));
      awardedRows = eligible.filter((_, i) => Number(results[i]?.meta?.changes || 0) > 0).map((badge) => badge.id);
    }
  } catch (e) {
    console.error(`[${ctx.requestId}] badge award write failed`, e);
  }

  let awardedAt = new Map();
  try {
    const rows = await queryAll(ctx.env, 'SELECT badge_id, awarded_at FROM student_badges WHERE student_id=?', a.session.student_id);
    awardedAt = new Map(rows.map(row => [String(row.badge_id), row.awarded_at]));
  } catch (e) {
    console.error(`[${ctx.requestId}] badge award read failed`, e);
  }

  const rows = definitions.map((badge) => ({
    ...badge,
    earned: eligible.some((item) => item.id === badge.id) || awardedAt.has(String(badge.id)),
    awarded_at: awardedAt.get(String(badge.id)) || null,
  }));
  return ok(ctx, {
    badges: rows,
    earnedCount: rows.filter(r => r.earned).length,
    totalCount: rows.length,
    newlyAwarded: awardedRows,
  });
}

export async function materialProgress(ctx, materialId) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const body = await parseJson(ctx.request) || {};
  const eventType = String(body.eventType || 'progress').trim().toLowerCase();
  if (!['open', 'progress', 'complete'].includes(eventType)) {
    return error('PROGRESS_EVENT_INVALID', 'نوع تقدم غير صالح.', 400, ctx.requestId, ctx.cors);
  }
  const requestedPage = Number.parseInt(body.pageNumber, 10);
  const requestedPageCount = Number.parseInt(body.pageCount, 10);
  let percent = 0;
  if (eventType !== 'open') {
    if (!Number.isFinite(requestedPage) || !Number.isFinite(requestedPageCount) || requestedPageCount < 1 || requestedPage < 1) {
      return error('PROGRESS_PDF_PAGES_REQUIRED', 'يلزم إرسال رقم الصفحة وعدد صفحات ملف PDF.', 400, ctx.requestId, ctx.cors);
    }
    percent = Math.round((Math.min(requestedPage, requestedPageCount) / requestedPageCount) * 100);
  }
  // Fetch material authorization and this student's progress in one indexed
  // read instead of two sequential D1 round-trips.
  const material = await queryOne(ctx.env, `SELECT m.id,
      mp.id AS progress_id, mp.progress_percent, mp.first_opened_at,
      mp.last_opened_at, mp.completed_at, mp.active_seconds, mp.last_progress_at
    FROM materials m
    JOIN subjects s ON s.id = m.subject_id
    LEFT JOIN material_progress mp ON mp.material_id = m.id AND mp.student_id = ?
    WHERE m.id = ? AND m.active = 1 AND s.active = 1 AND s.department_id = ?
      AND lower(trim(COALESCE(m.mime_type, ''))) = 'application/pdf'
    LIMIT 1`, a.session.student_id, materialId, a.session.department_id);
  if (!material) return error('MATERIAL_NOT_FOUND', 'المادة غير موجودة أو غير متاحة لهذا الطالب.', 404, ctx.requestId, ctx.cors);

  const existing = material.progress_id ? {
    id: material.progress_id,
    progress_percent: material.progress_percent,
    first_opened_at: material.first_opened_at,
    last_opened_at: material.last_opened_at,
    completed_at: material.completed_at,
    active_seconds: material.active_seconds,
    last_progress_at: material.last_progress_at,
  } : null;
  const now = Date.now();
  const lastProgress = existing?.last_progress_at ? new Date(existing.last_progress_at).getTime() : null;

  if (eventType !== 'open' && !existing) {
    return error('PROGRESS_OPEN_REQUIRED', 'افتح الملف أولًا قبل تسجيل التقدم.', 409, ctx.requestId, ctx.cors);
  }

  if (eventType !== 'open' && lastProgress && now - lastProgress < 15000) {
    return error('PROGRESS_RATE_LIMITED', 'انتظر قليلًا قبل تسجيل تقدم جديد.', 429, ctx.requestId, ctx.cors);
  }

  let nextPercent = existing?.progress_percent || 0;
  if (eventType === 'open') {
    nextPercent = nextPercent;
  } else {
    if (percent < nextPercent) {
      return ok(ctx, { materialId, progressPercent: nextPercent, completed: nextPercent >= 100, activeSeconds: 0, accepted: false, reason: 'progress_cannot_decrease', xpAwarded: 0 });
    }
    // Completion and XP are based only on the highest verified PDF page reached,
    // never on elapsed reading time or a caller-supplied percentage.
    nextPercent = Math.max(nextPercent, percent);
  }

  // Reading progress and XP are page-based only. Keep the legacy column at zero
  // so elapsed time cannot influence completion, rewards, or progress summaries.
  const activeSeconds = 0;
  const completed = nextPercent >= 100;
  if (existing) {
    await ctx.env.DB.prepare(`UPDATE material_progress SET progress_percent = ?, active_seconds = ?, last_opened_at = CURRENT_TIMESTAMP,
      last_progress_at = CASE WHEN ? = 1 THEN CURRENT_TIMESTAMP ELSE last_progress_at END,
      completed_at = CASE WHEN ? = 1 THEN COALESCE(completed_at, CURRENT_TIMESTAMP) ELSE completed_at END
      WHERE student_id = ? AND material_id = ?`)
      .bind(nextPercent, activeSeconds, eventType === 'open' ? 0 : 1, completed ? 1 : 0, a.session.student_id, materialId).run();
  } else {
    await ctx.env.DB.prepare(`INSERT INTO material_progress
      (id, student_id, material_id, progress_percent, first_opened_at, last_opened_at, completed_at, active_seconds, last_progress_at)
      VALUES (?, ?, ?, ?, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, ?, ?, ?)`)
      .bind(crypto.randomUUID(), a.session.student_id, materialId, nextPercent, completed ? new Date().toISOString() : null, activeSeconds, eventType === 'open' ? null : new Date().toISOString()).run();
  }

  await ctx.env.DB.prepare(`INSERT INTO material_progress_events
    (id, student_id, material_id, event_type, progress_percent, active_seconds)
    VALUES (?, ?, ?, ?, ?, ?)`)
    .bind(crypto.randomUUID(), a.session.student_id, materialId, eventType, nextPercent, 0).run();

  // Repeated opens and duplicate page reports still update the event/history
  // record, but they do not change XP or badge eligibility. Skip those expensive
  // aggregate reads/writes unless this request creates or advances progress.
  const progressChanged = !existing || nextPercent > Number(existing.progress_percent || 0);
  const xpAwarded = progressChanged
    ? await awardProgressXp(ctx, a.session.student_id, materialId, nextPercent)
    : 0;
  const newlyAwardedBadges = progressChanged
    ? await evaluateBadges(ctx, a.session.student_id)
    : [];
  return ok(ctx, { materialId, progressPercent: nextPercent, completed, activeSeconds, accepted: true, xpAwarded, newlyAwardedBadges });
}

export function calculateLevel(totalXp) {
  const safe = Math.max(0, Number(totalXp) || 0);
  return Math.floor(safe / XP_LEVEL_BASE) + 1;
}

export function calculateMaterialXpTarget(progressPercent) {
  const percent = Math.min(100, Math.max(0, Number(progressPercent) || 0));
  return Math.floor((percent * PDF_MATERIAL_MAX_XP) / 100);
}

export async function awardProgressXp(ctx, studentId, materialId, nextPercent) {

  // Keep the historical per-PDF maximum (60 XP), but award it proportionally
  // to verified page progress instead of four coarse reading milestones.
  // Existing milestone awards are deducted from the new target so students
  // never receive duplicate XP during this transition.
  const targetTotalXp = calculateMaterialXpTarget(nextPercent);
  if (targetTotalXp <= 0) return 0;
  const legacyAwards = await queryOne(ctx.env, `
    SELECT COALESCE(SUM(xp), 0) AS xp_total
      FROM xp_events
     WHERE student_id = ? AND source_id = ?
       AND event_type IN ('material_progress_25', 'material_progress_50', 'material_progress_75', 'material_complete')
  `, studentId, materialId);
  const desiredProgressXp = Math.max(0, targetTotalXp - Number(legacyAwards?.xp_total || 0));
  if (desiredProgressXp <= 0) return 0;

  const eventType = 'material_reading_progress';
  const existingAward = await queryOne(ctx.env,
    'SELECT xp FROM xp_events WHERE student_id=? AND event_type=? AND source_id=?',
    studentId, eventType, materialId);
  const previousProgressXp = Math.max(0, Number(existingAward?.xp || 0));
  if (desiredProgressXp <= previousProgressXp) return 0;

  // This upsert is monotonic and idempotent. The daily cap charges only the
  // difference from the current per-material award; a later page update can
  // retry any increase that was blocked by the cap earlier in the day.
  await ctx.env.DB.prepare(`
    INSERT INTO xp_events (id, student_id, event_type, source_id, xp)
    SELECT ?, ?, ?, ?, ?
     WHERE (
       SELECT COALESCE(SUM(xp), 0) FROM xp_events
        WHERE student_id = ? AND created_at >= date('now')
     ) + MAX(0, ? - COALESCE((
       SELECT xp FROM xp_events
        WHERE student_id = ? AND event_type = ? AND source_id = ?
     ), 0)) <= ?
    ON CONFLICT(student_id, event_type, source_id)
    DO UPDATE SET xp = MAX(xp, excluded.xp)
  `).bind(
    crypto.randomUUID(), studentId, eventType, materialId, desiredProgressXp,
    studentId, desiredProgressXp, studentId, eventType, materialId, XP_DAILY_CAP,
  ).run();

  const updatedAward = await queryOne(ctx.env,
    'SELECT xp FROM xp_events WHERE student_id=? AND event_type=? AND source_id=?',
    studentId, eventType, materialId);
  const awarded = Math.max(0, Number(updatedAward?.xp || 0) - previousProgressXp);
  if (awarded <= 0) return 0;

  const total = await queryOne(ctx.env, 'SELECT COALESCE(SUM(xp),0) AS xp_total FROM xp_events WHERE student_id=?', studentId);
  const totalXp = Number(total?.xp_total || 0);
  await ctx.env.DB.prepare(`
    INSERT INTO student_stats (student_id, xp_total, level)
    VALUES (?, ?, ?)
    ON CONFLICT(student_id) DO UPDATE SET
      xp_total = excluded.xp_total,
      level = excluded.level,
      updated_at = CURRENT_TIMESTAMP
  `).bind(studentId, totalXp, calculateLevel(totalXp)).run();

  return awarded;
}

export async function evaluateBadges(ctx, studentId) {
  const badgeRows = BADGE_DEFINITIONS;

  const valuesRow = await queryOne(ctx.env, `
    SELECT
      COALESCE((SELECT xp_total FROM student_stats WHERE student_id=?), 0) AS xp_total,
      COALESCE((SELECT level FROM student_stats WHERE student_id=?), 0) AS level,
      (SELECT COUNT(*) FROM material_progress_events e JOIN materials m ON m.id=e.material_id JOIN subjects s ON s.id=m.subject_id WHERE e.student_id=? AND m.active=1 AND s.active=1 AND lower(trim(COALESCE(m.mime_type,'')))='application/pdf') AS progress_events,
      (SELECT COUNT(*) FROM material_progress mp JOIN materials m ON m.id=mp.material_id JOIN subjects s ON s.id=m.subject_id WHERE mp.student_id=? AND mp.progress_percent>=100 AND m.active=1 AND s.active=1 AND lower(trim(COALESCE(m.mime_type,'')))='application/pdf') AS completed_materials
  `, studentId, studentId, studentId, studentId);
  const xpTotal = Number(valuesRow?.xp_total || 0);
  const values = {
    xp_total: xpTotal,
    level: Number(valuesRow?.level || calculateLevel(xpTotal)),
    progress_events: Number(valuesRow?.progress_events || 0),
    completed_materials: Number(valuesRow?.completed_materials || 0),
  };

  const eligible = badgeRows.filter((badge) => {
    const current = Number(values[badge.rule_type] || 0);
    const threshold = Number(badge.rule_value || 0);
    return threshold > 0 && current >= threshold;
  });
  if (!eligible.length) return [];

  const results = await ctx.env.DB.batch(
    eligible.map((badge) => ctx.env.DB.prepare(
      'INSERT INTO student_badges(student_id,badge_id) VALUES(?,?) ON CONFLICT(student_id,badge_id) DO NOTHING'
    ).bind(studentId, badge.id))
  );
  return eligible.filter((_, index) => Number(results[index]?.meta?.changes || 0) > 0).map((badge) => badge.id);
}
