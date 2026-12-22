import assert from 'node:assert/strict';
import fs from 'node:fs';
import { materials } from '../services/api/src/academic.js';

const session = {
  id: 'session-student-1', student_id: 'student-1', staff_user_id: null,
  revoked_at: null, expires_at: '2999-01-01 00:00:00', current_semester_id: 'semester-1',
};
const student = {
  student_id: 'student-1', student_number: '1001', full_name: 'Test Student',
  department_id: 'dept-1', current_semester_id: 'semester-1', is_moderator: 0, student_active: 1,
};
const semester = { id: 'semester-1' };
const allRows = Array.from({ length: 101 }, (_, index) => ({
  id: `material-${String(index + 1).padStart(3, '0')}`,
  subject_id: 'subject-1', title: `Material ${index + 1}`,
  mime_type: 'application/pdf', size_bytes: 1000,
  pinned: 0, sort_order: index, subject_code: 'MATH-1',
  subject_name: 'Mathematics', subject_name_en: 'Mathematics',
  semester_id: 'semester-1', department_id: 'dept-1',
}));
const calls = [];
const env = {
  DB: {
    prepare(sql) {
      const statement = { sql, bindings: [] };
      statement.bind = (...values) => { statement.bindings = values; return statement; };
      statement.first = async () => {
        if (/FROM sessions WHERE access_token_hash/i.test(sql)) return session;
        if (/FROM students WHERE id =/i.test(sql)) return student;
        if (/SELECT id FROM semesters WHERE id = \?/i.test(sql)) return semester;
        return null;
      };
      statement.all = async () => {
        if (/FROM materials m JOIN subjects s/i.test(sql)) {
          calls.push({ sql, bindings: statement.bindings });
          const limit = statement.bindings.at(-2);
          const offset = statement.bindings.at(-1);
          return { results: allRows.slice(offset, offset + limit) };
        }
        return { results: [] };
      };
      return statement;
    },
  },
};

const requestHeaders = { authorization: 'Bearer student-access-token' };
async function fetchPage(offset) {
  const request = new Request(`https://api.example.test/api/v1/materials?semesterId=semester-1&limit=100&offset=${offset}`, {
    headers: requestHeaders,
  });
  const response = await materials({
    env, request, url: new URL(request.url), requestId: `pagination-${offset}`, cors: {},
  });
  assert.equal(response.status, 200);
  return response.json();
}

const first = await fetchPage(0);
const second = await fetchPage(100);
assert.equal(first.data.length, 100);
assert.equal(first.meta.hasMore, true);
assert.equal(first.meta.nextOffset, 100);
assert.equal(second.data.length, 1);
assert.equal(second.meta.hasMore, false);
assert.equal(second.meta.nextOffset, 101);
assert.deepEqual([...first.data, ...second.data].map(row => row.id), allRows.map(row => row.id));
assert.ok(calls.every(call => /ORDER BY[\s\S]*m\.id LIMIT \? OFFSET \?/i.test(call.sql) && call.bindings.at(-2) === 101),
  'material pages must use a deterministic tie-break order and offset window');

const repository = fs.readFileSync(new URL('../apps/student/lib/data/repositories/materials_repository.dart', import.meta.url), 'utf8');
assert.match(repository, /'offset': '\$offset'/, 'Flutter repository must request successive pages');
assert.match(repository, /meta\['hasMore'\]/, 'Flutter repository must honor hasMore');
assert.match(repository, /meta\['nextOffset'\]/, 'Flutter repository must follow nextOffset');

console.log('Materials pagination integration test passed: 101 rows returned over stable 100+1 pages, and Flutter repository follows the page cursor.');
