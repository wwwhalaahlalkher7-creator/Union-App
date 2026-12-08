import assert from 'node:assert/strict';
import { webcrypto } from 'node:crypto';
import { adminImportPreview, adminImportCommit } from '../services/api/src/admin_imports.js';

globalThis.crypto ??= webcrypto;

class FakeStatement {
  constructor(db, sql) { this.db = db; this.sql = sql; this.values = []; }
  bind(...values) { this.values = values; return this; }
  async first() { return this.db.first(this.sql, this.values); }
  async all() { return { results: await this.db.all(this.sql, this.values) }; }
  async run() { return { success: true, meta: { changes: 1 } }; }
}

class FakeD1 {
  constructor(role = 'academic_manager', batchError = null) { this.role = role; this.batchError = batchError; this.batches = []; }
  prepare(sql) { return new FakeStatement(this, sql); }
  async first(sql, values) {
    if (sql.includes('FROM sessions WHERE access_token_hash')) {
      return { id: 'session-1', staff_user_id: 'staff-1', student_id: null };
    }
    if (sql.includes('FROM staff_users su JOIN roles')) {
      return { staff_user_id: 'staff-1', staff_active: 1, staff_role_id: this.role, staff_role_name: this.role };
    }
    return null;
  }
  async all(sql, values) {
    if (sql.includes('FROM departments')) return [
      { id: 'dep-1', name_ar: 'الهندسة المدنية', code: 'CIV', active: 1 },
      { id: 'dep-off', name_ar: 'قسم موقوف', code: 'OFF', active: 0 },
    ];
    if (sql.includes('FROM semesters')) return [
      { id: 'sem-1', name_ar: 'الفصل الأول', academic_year: '2026', number: 1, active: 1 },
    ];
    if (sql.includes('FROM subjects')) return [
      { id: 'sub-1', name_ar: 'رياضيات', name_en: 'Mathematics', code: 'MTH101', department_id: 'dep-1', semester_id: 'sem-1', active: 1 },
    ];
    if (sql.includes('FROM students WHERE student_number IN')) {
      return values.includes('1002') ? [{ student_number: '1002' }] : [];
    }
    if (sql.includes('FROM students WHERE lower(email) IN')) {
      return values.includes('used@example.com') ? [{ email: 'used@example.com' }] : [];
    }
    if (sql.includes('FROM schedules s JOIN semesters sem')) return [
      { id: 'sch-old', semester_id: 'sem-1', department_id: 'dep-1', subject_id: 'sub-1', day_of_week: 0, start_time: '09:00', end_time: '10:00', room: 'A1', lecturer: 'Dr A' },
    ];
    return [];
  }
  async batch(statements) { this.batches.push(statements); if (this.batchError) throw this.batchError; return statements.map(() => ({ success: true })); }
}

function context(db, path, payload) {
  const request = new Request(`https://api.example${path}`, {
    method: 'POST',
    headers: { authorization: 'Bearer test-token', 'content-type': 'application/json' },
    body: JSON.stringify(payload),
  });
  return { request, path, url: new URL(request.url), env: { DB: db }, requestId: 'request-test', cors: {} };
}

function body(response) { return response.json(); }

// Student preview: valid, database duplicate, invalid department, and repeated file number.
{
  const db = new FakeD1();
  const result = await adminImportPreview(context(db, '/admin/imports/students/preview', {
    rows: [
      { rowNumber: 2, student_number: '1001', full_name: 'طالب أول', department_id: 'dep-1' },
      { rowNumber: 3, student_number: '1002', full_name: 'طالب موجود', department_id: 'dep-1' },
      { rowNumber: 4, student_number: '1003', full_name: 'قسم غير صالح', department_id: 'dep-off' },
      { rowNumber: 5, student_number: '1001', full_name: 'تكرار داخل الملف', department_id: 'dep-1' },
    ],
  }), 'students');
  const payload = await body(result);
  assert.equal(result.status, 200);
  assert.deepEqual(payload.data.summary, { total: 4, ready: 1, duplicate: 2, conflict: 0, invalid: 1 });
  assert.equal(payload.data.rows[0].status, 'ready');
  assert.equal(payload.data.rows[1].status, 'duplicate');
  assert.equal(payload.data.rows[2].status, 'invalid');
  assert.equal(payload.data.rows[3].status, 'duplicate');
}

// Student numbers entered with Arabic-Indic or Persian digits normalize to canonical ASCII digits.
{
  const db = new FakeD1();
  const result = await adminImportPreview(context(db, '/admin/imports/students/preview', {
    rows: [
      { student_number: '٢٠٢٦٠٠١', full_name: 'طالب بالأرقام العربية', department_id: 'dep-1' },
      { student_number: '۲۰۲۶۰۰۲', full_name: 'طالب بالأرقام الفارسية', department_id: 'dep-1' },
    ],
  }), 'students');
  const payload = await body(result);
  assert.deepEqual(payload.data.rows.map((row) => row.data.student_number), ['2026001', '2026002']);
  assert.deepEqual(payload.data.rows.map((row) => row.status), ['ready', 'ready']);
}

// Student commit: only revalidated ready rows and an audit insert are batched.
{
  const db = new FakeD1();
  const result = await adminImportCommit(context(db, '/admin/imports/students/commit', {
    rows: [{ rowNumber: 2, student_number: '2001', full_name: 'طالب جديد', department_id: 'dep-1', current_semester_id: 'sem-1' }],
  }), 'students');
  const payload = await body(result);
  assert.equal(result.status, 201);
  assert.equal(payload.data.inserted, 1);
  assert.equal(db.batches.length, 1);
  assert.equal(db.batches[0].length, 2, 'student row and audit row must commit together');
  assert.match(db.batches[0][0].sql, /INSERT INTO students/);
  assert.match(db.batches[0][1].sql, /INSERT INTO audit_logs/);
}

// A transactional uniqueness race is reported as a conflict, not a generic server error.
{
  const db = new FakeD1('academic_manager', new Error('UNIQUE constraint failed: students.student_number'));
  const result = await adminImportCommit(context(db, '/admin/imports/students/commit', {
    rows: [{ student_number: '2999', full_name: 'طالب متزامن', department_id: 'dep-1' }],
  }), 'students');
  const payload = await body(result);
  assert.equal(result.status, 409);
  assert.equal(payload.error.code, 'IMPORT_COMMIT_CONFLICT');
}

// Unexpected database failures stay distinguishable from data conflicts.
{
  const db = new FakeD1('academic_manager', new Error('temporary database unavailable'));
  const result = await adminImportCommit(context(db, '/admin/imports/students/commit', {
    rows: [{ student_number: '2998', full_name: 'طالب قاعدة بيانات', department_id: 'dep-1' }],
  }), 'students');
  const payload = await body(result);
  assert.equal(result.status, 500);
  assert.equal(payload.error.code, 'IMPORT_COMMIT_FAILED');
}

// Schedule preview detects cohort/room/lecturer overlap and does not accept invalid relations.
{
  const db = new FakeD1();
  const result = await adminImportPreview(context(db, '/admin/imports/schedules/preview', {
    rows: [
      { rowNumber: 2, semester_id: 'sem-1', department_id: 'dep-1', subject_id: 'sub-1', day_of_week: 0, start_time: '09:30', end_time: '10:30', room: 'B2', lecturer: 'Dr B' },
      { rowNumber: 3, semester_id: 'sem-1', department_id: 'dep-1', subject_id: 'sub-1', day_of_week: 1, start_time: '10:00', end_time: '11:00', room: 'B2', lecturer: 'Dr B' },
      { rowNumber: 4, semester_id: 'sem-1', department_id: 'dep-1', subject_id: 'sub-unknown', day_of_week: 2, start_time: '10:00', end_time: '11:00' },
    ],
  }), 'schedules');
  const payload = await body(result);
  assert.equal(result.status, 200);
  assert.equal(payload.data.rows[0].status, 'conflict');
  assert.match(payload.data.rows[0].issues[0].message, /تعارض/);
  assert.equal(payload.data.rows[1].status, 'ready');
  assert.equal(payload.data.rows[2].status, 'invalid');
}

// Missing day values must not be coerced to Sunday; Arabic-Indic digits are normalized.
{
  const db = new FakeD1();
  const result = await adminImportPreview(context(db, '/admin/imports/schedules/preview', {
    rows: [
      { semester_id: 'sem-1', department_id: 'dep-1', subject_id: 'sub-1', start_time: '٠٩:٠٠', end_time: '١٠:٠٠' },
      { semester_id: 'sem-1', department_id: 'dep-1', subject_id: 'sub-1', day_of_week: '٠', start_time: '٠٩:٠٠', end_time: '١٠:٠٠' },
    ],
  }), 'schedules');
  const payload = await body(result);
  assert.equal(payload.data.rows[0].status, 'invalid');
  assert.equal(payload.data.rows[1].status, 'duplicate');
  assert.equal(payload.data.rows[1].data.day_of_week, 0);
}

// Least privilege: content managers cannot use academic bulk import endpoints.
{
  const db = new FakeD1('content_manager');
  const result = await adminImportPreview(context(db, '/admin/imports/students/preview', { rows: [{}] }), 'students');
  const payload = await body(result);
  assert.equal(result.status, 403);
  assert.equal(payload.error.code, 'FORBIDDEN');
}

// Guard rails: empty and oversized requests are rejected before database writes.
{
  const db = new FakeD1();
  const empty = await adminImportPreview(context(db, '/admin/imports/students/preview', { rows: [] }), 'students');
  assert.equal(empty.status, 400);
  const oversized = await adminImportPreview(context(db, '/admin/imports/students/preview', { rows: Array.from({ length: 251 }, () => ({})) }), 'students');
  assert.equal(oversized.status, 413);
}

console.log('Admin import integration tests passed.');
