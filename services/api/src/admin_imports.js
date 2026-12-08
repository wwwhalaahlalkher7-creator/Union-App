import {
  error, ok, parseJson, queryAll, queryOne, makeId, normalizeEmail, isValidEmail,
} from './core.js';
import { requireAdminPermission } from './admin.js';

const MAX_IMPORT_ROWS = 250;
const MAX_IMPORT_TEXT = 180;
const STUDENT_NUMBER_PATTERN = /^[0-9]+(?:-[0-9]+)?$/;
const TIME_PATTERN = /^(?:[01]\d|2[0-3]):[0-5]\d$/;

function normalizeDigits(value) {
  return String(value ?? '').replace(/[٠-٩۰-۹]/g, (digit) => {
    const code = digit.codePointAt(0);
    return String(code >= 0x06f0 ? code - 0x06f0 : code - 0x0660);
  });
}

function cleanText(value, max = MAX_IMPORT_TEXT) {
  if (value == null) return '';
  return String(value).replace(/[\u0000-\u001f\u007f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, max);
}

function firstValue(row, keys) {
  for (const key of keys) {
    if (row && Object.prototype.hasOwnProperty.call(row, key) && row[key] != null && String(row[key]).trim() !== '') return row[key];
  }
  return null;
}

function normalizeImportRow(kind, source) {
  const row = source && typeof source === 'object' && !Array.isArray(source) ? source : {};
  if (kind === 'students') {
    return {
      student_number: normalizeDigits(cleanText(firstValue(row, ['student_number', 'studentNumber', 'studentId', 'student_id']), 40)),
      full_name: cleanText(firstValue(row, ['full_name', 'fullName', 'name']), 160),
      email: cleanText(firstValue(row, ['email', 'emailAddress']), 180).toLowerCase() || null,
      department_id: cleanText(firstValue(row, ['department_id', 'departmentId', 'department']), 100),
      current_semester_id: cleanText(firstValue(row, ['current_semester_id', 'currentSemesterId', 'semester_id', 'semesterId', 'semester']), 100) || null,
    };
  }
  return {
    semester_id: cleanText(firstValue(row, ['semester_id', 'semesterId', 'semester']), 100),
    department_id: cleanText(firstValue(row, ['department_id', 'departmentId', 'department']), 100),
    subject_id: cleanText(firstValue(row, ['subject_id', 'subjectId', 'subject']), 100),
    day_of_week: normalizeDigits(firstValue(row, ['day_of_week', 'dayOfWeek', 'day'])),
    start_time: normalizeDigits(cleanText(firstValue(row, ['start_time', 'startTime']), 20)),
    end_time: normalizeDigits(cleanText(firstValue(row, ['end_time', 'endTime']), 20)),
    room: cleanText(firstValue(row, ['room', 'classroom']), 100) || null,
    lecturer: cleanText(firstValue(row, ['lecturer', 'instructor']), 120) || null,
  };
}

function rowNumber(source, index) {
  const n = Number(source?.rowNumber ?? source?.row_number ?? index + 2);
  return Number.isInteger(n) && n > 0 ? n : index + 2;
}

function makeResult(source, index, data, status = 'ready', issues = []) {
  return {
    rowNumber: rowNumber(source, index),
    status,
    issues,
    label: data.full_name || data.student_number || data.subject_id || `السجل ${index + 1}`,
    data,
  };
}

function statusFromIssues(issues) {
  if (issues.some((item) => item.kind === 'invalid')) return 'invalid';
  if (issues.some((item) => item.kind === 'conflict')) return 'conflict';
  if (issues.some((item) => item.kind === 'duplicate')) return 'duplicate';
  return 'ready';
}

function rangesOverlap(aStart, aEnd, bStart, bEnd) {
  return aStart < bEnd && bStart < aEnd;
}

function normalizedComparable(value) {
  return cleanText(value, 180).toLowerCase().replace(/[أإآ]/g, 'ا').replace(/ى/g, 'ي');
}

async function previewStudents(ctx, rows) {
  const [departments, semesters] = await Promise.all([
    queryAll(ctx.env, 'SELECT id, name_ar, code, active FROM departments'),
    queryAll(ctx.env, 'SELECT id, name_ar, academic_year, number, active FROM semesters'),
  ]);
  const departmentIds = new Set(departments.filter((r) => Number(r.active) === 1).map((r) => String(r.id)));
  const semesterIds = new Set(semesters.filter((r) => Number(r.active) === 1).map((r) => String(r.id)));
  const normalized = rows.map((source) => normalizeImportRow('students', source));
  const numbers = [...new Set(normalized.map((row) => row.student_number).filter(Boolean))];
  const emails = [...new Set(normalized.map((row) => row.email ? normalizeEmail(row.email) : null).filter(Boolean))];
  const existingNumbers = new Set();
  const existingEmails = new Set();
  // Query in small IN batches to avoid a query per input row and stay below
  // conservative SQLite/D1 bind-parameter limits.
  for (let offset = 0; offset < numbers.length; offset += 50) {
    const chunk = numbers.slice(offset, offset + 50);
    const found = await queryAll(ctx.env,
      `SELECT student_number FROM students WHERE student_number IN (${chunk.map(() => '?').join(',')})`, ...chunk);
    for (const row of found) existingNumbers.add(String(row.student_number));
  }
  for (let offset = 0; offset < emails.length; offset += 50) {
    const chunk = emails.slice(offset, offset + 50);
    const found = await queryAll(ctx.env,
      `SELECT lower(email) AS email FROM students WHERE lower(email) IN (${chunk.map(() => '?').join(',')})`, ...chunk);
    for (const row of found) existingEmails.add(String(row.email));
  }

  const seenNumbers = new Map();
  const seenEmails = new Map();
  const results = [];
  for (let index = 0; index < rows.length; index++) {
    const source = rows[index];
    const data = normalized[index];
    const issues = [];
    const number = data.student_number;
    const email = data.email ? normalizeEmail(data.email) : null;

    if (!number || !data.full_name || !data.department_id) {
      issues.push({ kind: 'invalid', code: 'REQUIRED_FIELDS', message: 'الرقم الجامعي والاسم والقسم حقول مطلوبة.' });
    }
    if (number && !STUDENT_NUMBER_PATTERN.test(number)) {
      issues.push({ kind: 'invalid', code: 'STUDENT_NUMBER_INVALID', message: 'صيغة الرقم الجامعي غير صحيحة.' });
    }
    if (email && !isValidEmail(email)) {
      issues.push({ kind: 'invalid', code: 'EMAIL_INVALID', message: 'البريد الإلكتروني غير صالح.' });
    }
    if (data.department_id && !departmentIds.has(data.department_id)) {
      issues.push({ kind: 'invalid', code: 'DEPARTMENT_NOT_FOUND', message: 'القسم غير موجود أو غير نشط. استخدم معرّف القسم أو رمزه.' });
    }
    if (data.current_semester_id && !semesterIds.has(data.current_semester_id)) {
      issues.push({ kind: 'invalid', code: 'SEMESTER_NOT_FOUND', message: 'الفصل الدراسي غير موجود أو غير نشط.' });
    }

    if (number) {
      if (seenNumbers.has(number)) {
        issues.push({ kind: 'duplicate', code: 'DUPLICATE_IN_FILE', message: `الرقم الجامعي مكرر في الصف ${seenNumbers.get(number)} من الملف.` });
      } else {
        seenNumbers.set(number, rowNumber(source, index));
        if (existingNumbers.has(number)) issues.push({ kind: 'duplicate', code: 'STUDENT_EXISTS', message: 'الرقم الجامعي مسجل مسبقاً.' });
      }
    }
    if (email) {
      if (seenEmails.has(email)) {
        issues.push({ kind: 'conflict', code: 'EMAIL_DUPLICATE_IN_FILE', message: `البريد الإلكتروني مكرر في الصف ${seenEmails.get(email)} من الملف.` });
      } else {
        seenEmails.set(email, rowNumber(source, index));
        if (existingEmails.has(email)) issues.push({ kind: 'conflict', code: 'EMAIL_EXISTS', message: 'البريد الإلكتروني مستخدم في حساب آخر.' });
      }
    }
    results.push(makeResult(source, index, data, statusFromIssues(issues), issues));
  }
  return results;
}
async function previewSchedules(ctx, rows) {
  const [departments, semesters, subjects] = await Promise.all([
    queryAll(ctx.env, 'SELECT id, name_ar, code, active FROM departments'),
    queryAll(ctx.env, 'SELECT id, name_ar, active FROM semesters'),
    queryAll(ctx.env, 'SELECT id, name_ar, name_en, code, department_id, semester_id, active FROM subjects'),
  ]);
  const departmentIds = new Set(departments.filter((r) => Number(r.active) === 1).map((r) => String(r.id)));
  const semesterIds = new Set(semesters.filter((r) => Number(r.active) === 1).map((r) => String(r.id)));
  const subjectById = new Map(subjects.map((r) => [String(r.id), r]));
  const days = [...new Set(rows.map((r) => Number(normalizeImportRow('schedules', r).day_of_week)).filter((d) => Number.isInteger(d) && d >= 0 && d <= 6))];
  const existingSchedules = days.length
    ? await queryAll(ctx.env,
      `SELECT s.id, s.semester_id, s.department_id, s.subject_id, s.day_of_week, s.start_time, s.end_time, s.room, s.lecturer
       FROM schedules s JOIN semesters sem ON sem.id=s.semester_id
       WHERE s.active=1 AND sem.active=1 AND s.day_of_week IN (${days.map(() => '?').join(',')})`,
      ...days)
    : [];
  const seenExact = new Map();
  const acceptedInFile = [];
  const results = [];

  for (let index = 0; index < rows.length; index++) {
    const source = rows[index];
    const data = normalizeImportRow('schedules', source);
    const issues = [];
    const rawDay = data.day_of_week;
    const hasDay = rawDay != null && String(rawDay).trim() !== '';
    const day = hasDay ? Number(rawDay) : Number.NaN;
    data.day_of_week = hasDay && Number.isInteger(day) ? day : rawDay;
    const start = data.start_time;
    const end = data.end_time;

    if (!data.semester_id || !data.department_id || !data.subject_id || !hasDay || !start || !end) {
      issues.push({ kind: 'invalid', code: 'REQUIRED_FIELDS', message: 'الفصل والقسم والمادة واليوم ووقتا البداية والنهاية مطلوبة.' });
    }
    if (data.department_id && !departmentIds.has(data.department_id)) {
      issues.push({ kind: 'invalid', code: 'DEPARTMENT_NOT_FOUND', message: 'القسم غير موجود أو غير نشط.' });
    }
    if (data.semester_id && !semesterIds.has(data.semester_id)) {
      issues.push({ kind: 'invalid', code: 'SEMESTER_NOT_FOUND', message: 'الفصل الدراسي غير موجود أو غير نشط.' });
    }
    const subject = subjectById.get(data.subject_id);
    if (data.subject_id && (!subject || Number(subject.active) !== 1)) {
      issues.push({ kind: 'invalid', code: 'SUBJECT_NOT_FOUND', message: 'المادة غير موجودة أو غير نشطة.' });
    } else if (subject && (String(subject.department_id) !== data.department_id || String(subject.semester_id) !== data.semester_id)) {
      issues.push({ kind: 'invalid', code: 'SUBJECT_SCOPE_MISMATCH', message: 'المادة لا تنتمي إلى القسم والفصل المحددين.' });
    }
    if (!hasDay || !Number.isInteger(day) || day < 0 || day > 6) {
      issues.push({ kind: 'invalid', code: 'DAY_INVALID', message: 'اليوم يجب أن يكون رقماً من 0 إلى 6.' });
    }
    if (!TIME_PATTERN.test(start) || !TIME_PATTERN.test(end) || start >= end) {
      issues.push({ kind: 'invalid', code: 'TIME_INVALID', message: 'الوقت يجب أن يكون HH:MM وأن تسبق البداية النهاية.' });
    }

    if (!issues.some((item) => item.kind === 'invalid')) {
      const exactKey = [data.department_id, data.semester_id, data.subject_id, day, start, end].join('|');
      if (seenExact.has(exactKey)) {
        issues.push({ kind: 'duplicate', code: 'DUPLICATE_IN_FILE', message: `هذا الموعد مكرر في الصف ${seenExact.get(exactKey)} من الملف.` });
      } else {
        seenExact.set(exactKey, rowNumber(source, index));
        const exactExisting = existingSchedules.find((item) =>
          String(item.department_id) === data.department_id && String(item.semester_id) === data.semester_id &&
          String(item.subject_id) === data.subject_id && Number(item.day_of_week) === day &&
          String(item.start_time).slice(0, 5) === start && String(item.end_time).slice(0, 5) === end);
        if (exactExisting) issues.push({ kind: 'duplicate', code: 'SCHEDULE_EXISTS', message: 'هذا الموعد مسجل مسبقاً.' });
      }

      const relevant = statusFromIssues(issues) === 'duplicate' ? [] : [...existingSchedules, ...acceptedInFile];
      for (const item of relevant) {
        if (Number(item.day_of_week) !== day) continue;
        const itemStart = String(item.start_time || '').slice(0, 5);
        const itemEnd = String(item.end_time || '').slice(0, 5);
        if (!TIME_PATTERN.test(itemStart) || !TIME_PATTERN.test(itemEnd) || !rangesOverlap(start, end, itemStart, itemEnd)) continue;
        const sameCohort = String(item.department_id) === data.department_id && String(item.semester_id) === data.semester_id;
        const sameRoom = data.room && item.room && normalizedComparable(data.room) === normalizedComparable(item.room);
        const sameLecturer = data.lecturer && item.lecturer && normalizedComparable(data.lecturer) === normalizedComparable(item.lecturer);
        if (sameCohort || sameRoom || sameLecturer) {
          const reasons = [];
          if (sameCohort) reasons.push('تعارض مع موعد آخر للقسم والفصل نفسيهما');
          if (sameRoom) reasons.push('القاعة محجوزة في الوقت نفسه');
          if (sameLecturer) reasons.push('المحاضر لديه موعد آخر في الوقت نفسه');
          issues.push({ kind: 'conflict', code: 'SCHEDULE_TIME_CONFLICT', message: reasons.join('، ') });
          break;
        }
      }
      if (statusFromIssues(issues) === 'ready') {
        acceptedInFile.push({ ...data, day_of_week: day });
      }
    }
    results.push(makeResult(source, index, data, statusFromIssues(issues), issues));
  }
  return results;
}

export async function adminImportPreview(ctx, kind) {
  const auth = await requireAdminPermission(ctx, 'academic.write');
  if (auth.response) return auth.response;
  if (!['students', 'schedules'].includes(kind)) return error('IMPORT_TYPE_INVALID', 'نوع الاستيراد غير مدعوم.', 404, ctx.requestId, ctx.cors);
  const body = await parseJson(ctx.request) || {};
  if (!Array.isArray(body.rows) || body.rows.length === 0) return error('IMPORT_ROWS_REQUIRED', 'أرسل صفوف الملف المراد معاينتها.', 400, ctx.requestId, ctx.cors);
  if (body.rows.length > MAX_IMPORT_ROWS) return error('IMPORT_TOO_MANY_ROWS', `الحد الأقصى ${MAX_IMPORT_ROWS} صفاً في العملية الواحدة. قسّم الملف إلى دفعات.`, 413, ctx.requestId, ctx.cors);
  const rows = kind === 'students' ? await previewStudents(ctx, body.rows) : await previewSchedules(ctx, body.rows);
  const summary = {
    total: rows.length,
    ready: rows.filter((row) => row.status === 'ready').length,
    duplicate: rows.filter((row) => row.status === 'duplicate').length,
    conflict: rows.filter((row) => row.status === 'conflict').length,
    invalid: rows.filter((row) => row.status === 'invalid').length,
  };
  return ok(ctx, { kind, summary, rows, maxRows: MAX_IMPORT_ROWS });
}

export async function adminImportCommit(ctx, kind) {
  const auth = await requireAdminPermission(ctx, 'academic.write');
  if (auth.response) return auth.response;
  if (!['students', 'schedules'].includes(kind)) return error('IMPORT_TYPE_INVALID', 'نوع الاستيراد غير مدعوم.', 404, ctx.requestId, ctx.cors);
  const body = await parseJson(ctx.request) || {};
  if (!Array.isArray(body.rows) || body.rows.length === 0) return error('IMPORT_ROWS_REQUIRED', 'أرسل صفوف الملف المراد استيرادها.', 400, ctx.requestId, ctx.cors);
  if (body.rows.length > MAX_IMPORT_ROWS) return error('IMPORT_TOO_MANY_ROWS', `الحد الأقصى ${MAX_IMPORT_ROWS} صفاً في العملية الواحدة.`, 413, ctx.requestId, ctx.cors);

  // Revalidate against the live database at commit time; preview results are never trusted.
  const validated = kind === 'students' ? await previewStudents(ctx, body.rows) : await previewSchedules(ctx, body.rows);
  const ready = validated.filter((row) => row.status === 'ready');
  if (!ready.length) {
    return ok(ctx, { kind, inserted: 0, skipped: validated.length, summary: countStatuses(validated), rows: validated });
  }

  const actorId = auth.session.staff_user_id;
  const statements = ready.map((row) => {
    const data = row.data;
    if (kind === 'students') {
      return ctx.env.DB.prepare(`INSERT INTO students
        (id, student_number, full_name, email, department_id, current_semester_id, active)
        VALUES (?, ?, ?, ?, ?, ?, 1)`)
        .bind(makeId('student'), data.student_number, data.full_name, data.email, data.department_id, data.current_semester_id);
    }
    return ctx.env.DB.prepare(`INSERT INTO schedules
      (id, semester_id, department_id, subject_id, day_of_week, start_time, end_time, room, lecturer, active, created_by, updated_by)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)`)
      .bind(makeId('schedule'), data.semester_id, data.department_id, data.subject_id, Number(data.day_of_week), data.start_time, data.end_time, data.room, data.lecturer, actorId, actorId);
  });

  const summary = countStatuses(validated);
  const auditStatement = ctx.env.DB.prepare(`INSERT INTO audit_logs
    (id, actor_type, actor_id, action, resource_type, resource_id, metadata_json)
    VALUES (?, 'staff', ?, 'bulk_import', ?, NULL, ?)`)
    .bind(makeId('audit'), actorId, kind, JSON.stringify({
      total: validated.length,
      inserted: ready.length,
      duplicate: summary.duplicate,
      conflict: summary.conflict,
      invalid: summary.invalid,
    }));
  try {
    // D1 batch is transactional: records and their audit entry commit together.
    await ctx.env.DB.batch([...statements, auditStatement]);
  } catch (cause) {
    // D1 batch is atomic. Distinguish a genuine data race from infrastructure or
    // schema failures so the UI does not misreport every database problem as a conflict.
    const detail = String(cause?.message || cause || '');
    if (/UNIQUE constraint failed|FOREIGN KEY constraint failed|CHECK constraint failed/i.test(detail)) {
      return error('IMPORT_COMMIT_CONFLICT', 'تغيرت البيانات أثناء الاستيراد أو ظهر تعارض مع سجل موجود. لم يُعتمد أي صف؛ أعد المعاينة ثم حاول مجدداً.', 409, ctx.requestId, ctx.cors);
    }
    return error('IMPORT_COMMIT_FAILED', 'تعذر حفظ دفعة الاستيراد. لم يُعتمد أي صف؛ تحقق من حالة قاعدة البيانات ثم أعد المعاينة والمحاولة.', 500, ctx.requestId, ctx.cors);
  }

  return ok(ctx, { kind, inserted: ready.length, skipped: validated.length - ready.length, summary }, null, 201);
}

function countStatuses(rows) {
  return {
    total: rows.length,
    ready: rows.filter((row) => row.status === 'ready').length,
    duplicate: rows.filter((row) => row.status === 'duplicate').length,
    conflict: rows.filter((row) => row.status === 'conflict').length,
    invalid: rows.filter((row) => row.status === 'invalid').length,
  };
}
