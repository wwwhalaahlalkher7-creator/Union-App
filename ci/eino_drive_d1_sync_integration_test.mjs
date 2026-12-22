import assert from 'node:assert/strict';
import { adminDriveSync } from '../services/api/src/drive.js';

const statements = [];
const syncUpdates = [];
const queues = [];
const activeDepartment = {
  id: 'dept-ee', name_ar: 'الهندسة الكهربائية والإلكترونية',
  name_en: 'Electrical and Electronic Engineering', code: 'ee', active: 1,
};
const activeSemester = {
  id: 'semester-1', name_ar: 'الفصل الأول', name_en: 'Semester 1', number: 1, active: 1,
};
const activeSemester2 = {
  id: 'semester-2-current', name_ar: 'الفصل الثاني', name_en: 'Semester 2', number: 2, active: 1,
};
const inactiveSemester = {
  id: 'semester-2-old', name_ar: 'الفصل الثاني القديم', name_en: 'Semester 2', number: 2, active: 0,
};
const session = {
  id: 'session-1', student_id: null, staff_user_id: 'staff-1', revoked_at: null,
  expires_at: '2999-01-01 00:00:00',
};
const staff = {
  staff_user_id: 'staff-1', staff_user_id_login: 'academic-manager',
  staff_email: 'manager@example.test', staff_display_name: 'Test Manager',
  staff_role_id: 'academic_manager', staff_role_name: 'Academic Manager', staff_active: 1,
};

const index = {
  success: true,
  generatedAt: '2026-10-27T09:00:00.000Z',
  sections: [{
    id: 'dep-folder-1', name: 'Electrical and Electronic Engineering',
    semesters: [
      { id: 'sem-folder-1', name: 'Semester 1' },
      { id: 'sem-folder-old', name: 'Semester 2' },
    ],
  }],
  folders: [
    {
      id: 'subject-folder-1', name: 'Circuits', parentId: 'sem-folder-1',
      sectionName: 'Electrical and Electronic Engineering', semesterName: 'Semester 1',
      sectionId: 'dep-folder-1', semesterId: 'sem-folder-1',
      modified: '2026-10-27T08:59:00.000Z',
    },
    {
      id: 'subject-folder-old', name: 'Old subject', parentId: 'sem-folder-old',
      sectionName: 'Electrical and Electronic Engineering', semesterName: 'Semester 2',
      sectionId: 'dep-folder-1', semesterId: 'sem-folder-old',
      modified: '2026-10-27T08:59:00.000Z',
    },
  ],
  files: [
    {
      id: 'file-study-1', name: 'Circuits.pdf', mimeType: 'application/pdf', description: 'study notes',
      link: 'https://drive.google.com/file/d/file-study-1/view',
      previewLink: 'https://drive.google.com/file/d/file-study-1/preview', size: 1234,
      modified: '2026-10-27T08:58:00.000Z', materialFolderId: 'subject-folder-1',
      sectionName: 'Electrical and Electronic Engineering', semesterName: 'Semester 1',
      sectionId: 'dep-folder-1', semesterId: 'sem-folder-1', materialName: 'Circuits', isExam: false,
    },
    {
      id: 'file-exam-1', name: 'Circuits-Final.pdf', mimeType: 'application/pdf', description: 'exam',
      link: 'https://drive.google.com/file/d/file-exam-1/view', size: 4321,
      modified: '2026-10-27T08:58:00.000Z', materialFolderId: 'subject-folder-1',
      sectionName: 'Electrical and Electronic Engineering', semesterName: 'Semester 1',
      sectionId: 'dep-folder-1', semesterId: 'sem-folder-1', materialName: 'Circuits', isExam: true,
    },
    {
      id: 'file-inactive-semester', name: 'Old Semester.pdf', mimeType: 'application/pdf',
      link: 'https://drive.google.com/file/d/file-inactive-semester/view', size: 2345,
      modified: '2026-10-27T08:58:00.000Z', materialFolderId: 'subject-folder-old',
      sectionName: 'Electrical and Electronic Engineering', semesterName: 'Semester 2',
      sectionId: 'dep-folder-1', semesterId: 'sem-folder-old', materialName: 'Old subject', isExam: false,
    },
  ],
  meta: { complete: true, sectionCount: 1, semesterCount: 2, folderCount: 2, fileCount: 3 },
};

let currentIndex = index;
let existingDriveMaterialCount = 0;
let existingDriveMaterials = [
  { id: 'drive-material-file-study-1', drive_file_id: 'file-study-1', semester_id: 'semester-1' },
  { id: 'drive-material-stale-active', drive_file_id: 'file-stale-active', semester_id: 'semester-1' },
  { id: 'drive-material-stale-inactive', drive_file_id: 'file-stale-inactive', semester_id: 'semester-2-old' },
];
function prepare(sql) {
  const item = { sql, bindings: [] };
  item.bind = (...values) => { item.bindings = values; return item; };
  item.first = async () => {
    statements.push({ ...item, kind: 'first' });
    if (/FROM sessions WHERE access_token_hash/i.test(sql)) return session;
    if (/FROM staff_users\s+su\s+JOIN roles/i.test(sql)) return staff;
    if (/SELECT id, subject_id, drive_modified_at, active FROM materials/i.test(sql)) return null;
    if (/SELECT COUNT\(\*\) AS count FROM eino_material_chunks/i.test(sql)) return { count: 0 };
    if (/SELECT COUNT\(\*\) AS count FROM materials m JOIN subjects s/i.test(sql)) return { count: existingDriveMaterialCount };
    return null;
  };
  item.all = async () => {
    statements.push({ ...item, kind: 'all' });
    if (/SELECT \* FROM departments$/i.test(sql)) return { results: [activeDepartment] };
    if (/SELECT \* FROM semesters$/i.test(sql)) return { results: [activeSemester, activeSemester2, inactiveSemester] };
    if (/SELECT id,department_id FROM drive_folder_index/i.test(sql)) return { results: [] };
    if (/SELECT id,semester_id FROM drive_folder_index/i.test(sql)) return { results: [] };
    if (/SELECT m\.id,m\.drive_file_id FROM materials m JOIN subjects s/i.test(sql)) {
      const scope = new Set(item.bindings);
      return { results: existingDriveMaterials.filter(row => scope.has(row.semester_id)) };
    }
    return { results: [] };
  };
  item.run = async () => {
    statements.push({ ...item, kind: 'run' });
    if (/INSERT INTO eino_material_index_queue/i.test(sql)) queues.push({ ...item, kind: 'queue' });
    if (/UPDATE drive_sync_runs SET status='success'/i.test(sql)) syncUpdates.push({ ...item });
    return { success: true, meta: { changes: 1 } };
  };
  return item;
}

const env = {
  GOOGLE_APPS_SCRIPT_DRIVE_URL: 'https://apps-script.example.test/exec',
  GOOGLE_APPS_SCRIPT_DRIVE_TOKEN: 'test-token',
  DB: {
    prepare,
    batch: async (items) => {
      for (const item of items) await item.run();
      return [];
    },
  },
};
const previousFetch = globalThis.fetch;
globalThis.fetch = async (input, init = {}) => {
  const url = new URL(String(input));
  assert.equal(url.origin + url.pathname, env.GOOGLE_APPS_SCRIPT_DRIVE_URL);
  assert.equal(url.searchParams.get('action'), 'index');
  assert.equal(url.searchParams.get('token'), 'test-token');
  assert.equal(url.searchParams.get('nocache'), '1', 'manual sync must bypass the Apps Script cache');
  assert.equal(init.method || 'GET', 'GET');
  return new Response(JSON.stringify(currentIndex), {
    status: 200,
    headers: { 'content-type': 'application/json' },
  });
};

async function runSync(label) {
  const request = new Request('https://worker.example.test/api/v1/admin/drive/sync', {
    headers: { authorization: 'Bearer test-session' },
  });
  const response = await adminDriveSync({
    env, request, url: new URL(request.url), requestId: `drive-sync-${label}`, cors: {},
  });
  return { response, body: await response.json() };
}

try {
  // Active semester is synced; an inactive semester is omitted from the Drive
  // index and cannot poison the active department's synchronization.
  const result = await runSync('active-and-inactive');
  assert.equal(result.response.status, 200, `sync failed: ${JSON.stringify(result.body)}`);
  assert.equal(result.body.success, true);
  assert.equal(result.body.data.materialsUpserted, 1);
  assert.equal(result.body.data.materialsDeactivated, 1, 'only stale material in the active semester should be deactivated');
  assert.equal(result.body.data.ignoredSemesters, 1);
  assert.equal(result.body.data.ignoredFiles, 1);
  assert.ok(statements.some((s) => /INSERT INTO subjects/i.test(s.sql) && s.bindings.includes('drive-subject-subject-folder-1')),
    'active subject folder should reconcile to a stable D1 subject id');
  assert.ok(statements.some((s) => /INSERT INTO materials/i.test(s.sql) && s.bindings.includes('drive-material-file-study-1')),
    'active study PDF should be stored as a D1 material');
  assert.equal(queues.length, 1, 'new active study PDF should be queued for Eino indexing');
  assert.equal(queues[0].bindings[0], 'drive-material-file-study-1');
  assert.ok(!statements.some((s) => s.bindings.includes('drive-material-file-exam-1')),
    'exam PDFs must not enter ordinary materials or Eino indexing');
  assert.ok(!statements.some((s) => s.bindings.includes('drive-material-file-inactive-semester')),
    'inactive-semester files must not be written into the active sync index');
  assert.ok(statements.some((s) => /UPDATE materials SET active=0/.test(s.sql) && s.bindings.includes('drive-material-stale-active')),
    'stale material in an active semester should be removed from the active catalogue');
  assert.ok(!statements.some((s) => /UPDATE materials SET active=0/.test(s.sql) && s.bindings.includes('drive-material-stale-inactive')),
    'inactive-semester D1 materials must remain untouched');
  assert.ok(statements.some((s) => /DELETE FROM drive_folder_index[\s\S]*semesters WHERE active<>1/i.test(s.sql)),
    'inactive-semester folder-index entries must be physically removed');
  assert.equal(syncUpdates.length, 1, 'successful complete index should mark the sync as successful');

  // A fully empty Drive response while live materials exist is rejected before
  // any academic/material reconciliation writes can happen.
  statements.length = 0;
  currentIndex = {
    success: true,
    generatedAt: '2026-10-27T10:00:00.000Z',
    sections: [], folders: [], files: [],
    meta: { complete: true, sectionCount: 0, semesterCount: 0, folderCount: 0, fileCount: 0 },
  };
  existingDriveMaterialCount = 4;
  const emptyResult = await runSync('empty-snapshot');
  assert.equal(emptyResult.response.status, 502, 'empty snapshot must be rejected when D1 contains live Drive materials');
  assert.match(emptyResult.body.error?.details || '', /فهرساً فارغاً/);
  assert.ok(!statements.some((s) => /INSERT INTO subjects|INSERT INTO materials|UPDATE subjects SET active=0|UPDATE materials SET active=0|DELETE FROM drive_folder_index/i.test(s.sql)),
    'empty snapshot rejection must happen before any material or folder-index mutation');

  // Legacy or partially deployed Apps Script endpoints without an explicit
  // completeness contract are rejected before any D1 catalogue mutation.
  statements.length = 0;
  currentIndex = {
    success: true,
    generatedAt: '2026-10-27T10:05:00.000Z',
    sections: [], folders: [], files: [],
    meta: { fileCount: 0 },
  };
  const incompleteResult = await runSync('missing-completeness-contract');
  assert.equal(incompleteResult.response.status, 502);
  assert.match(incompleteResult.body.error?.details || '', /لا يثبت اكتماله/);
  assert.ok(!statements.some((s) => /INSERT INTO subjects|INSERT INTO materials|UPDATE subjects SET active=0|UPDATE materials SET active=0|DELETE FROM drive_folder_index/i.test(s.sql)),
    'index without explicit completeness metadata must be rejected before D1 writes');

  console.log('Drive ↔ D1 sync integration tests passed: forced fresh index, strict completeness validation, inactive semester exclusion, exam isolation, Eino queueing and empty-index deletion guard.');
} finally {
  globalThis.fetch = previousFetch;
}
