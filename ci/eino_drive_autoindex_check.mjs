import fs from 'node:fs';
import assert from 'node:assert/strict';
const drive = fs.readFileSync(new URL('../services/api/src/drive.js', import.meta.url), 'utf8');
const eino = fs.readFileSync(new URL('../services/api/src/eino.js', import.meta.url), 'utf8');
const index = fs.readFileSync(new URL('../services/api/src/index.js', import.meta.url), 'utf8');
const appsScript = fs.readFileSync(new URL('../services/api/App Script/TRINEX Drive.gs', import.meta.url), 'utf8');
const migration = fs.readFileSync(new URL('../services/api/migrations/0033_eino_index_queue.sql', import.meta.url), 'utf8');
const checks = [
  ['queue schema includes retries and states', /status TEXT NOT NULL DEFAULT 'queued'/.test(migration) && /attempts INTEGER NOT NULL DEFAULT 0/.test(migration)],
  ['Drive sync queues new and changed PDFs', /needsIndex = !existingChunks/.test(drive) && /INSERT INTO eino_material_index_queue/.test(drive)],
  ['direct PDF upload queues indexing atomically with D1 material registration', /export async function adminDriveUploadPdf[\s\S]*?ctx\.env\.DB\.batch\(\[[\s\S]*?INSERT INTO eino_material_index_queue/.test(drive)],
  ['removed PDFs lose stale chunks', /DELETE FROM eino_material_chunks WHERE material_id=\?/.test(drive)],
  ['cron indexing is bounded to one PDF per run', /Math\.min\(limits\.batchSize, Number\(limit\)/.test(eino) && /processPendingEinoMaterialIndexes\(env, 1\)/.test(index)],
  ['interrupted jobs recover after timeout', /updated_at < datetime\('now','-10 minutes'\)/.test(eino)],
  ['academic folder moves trigger re-indexing', /previous\.subject_id !== subjectId/.test(drive)],
  ['automatic queue processor runs on scheduled trigger', /processPendingEinoMaterialIndexes\(env, 1\)/.test(index)],
  ['queue retries are capped at three attempts', /attempts\+1 >= 3/.test(eino)],
  ['manual endpoint remains protected', /if \(!internalWorker\)/.test(eino)],
  ['exam PDFs excluded from regular material sync', /if \(!file \|\| file\.isExam === true\) return false/.test(drive) && /activeFiles\.filter\(isSupportedStudyPdf\)/.test(drive) && appsScript.includes('isExam: !!examMode')],
  ['manual sync bypasses Apps Script cache', /fetchAppsScriptIndex\(ctx, true\)/.test(drive) && /url\.searchParams\.set\('nocache', '1'\)/.test(drive)],
  ['inactive semesters are omitted from active Drive snapshot', /Number\(sem\.active\) !== 1/.test(drive) && /DELETE FROM drive_folder_index[\s\S]*?semesters WHERE active<>1/.test(drive)],
  ['empty Drive snapshot cannot deactivate existing materials', /أعاد Google Drive فهرساً فارغاً بينما توجد مواد مسجلة/.test(drive)],
  ['Apps Script index includes completeness counts', /complete: true/.test(appsScript) && /semesterCount: semesterCount/.test(appsScript) && /folderCount: folders\.length/.test(appsScript)],
];
for (const [name, pass] of checks) console.log(`${pass ? 'PASS' : 'FAIL'} ${name}`);
assert.ok(checks.every(([, pass]) => pass), 'Eino Drive auto-index checks failed');
console.log(`EINO DRIVE AUTO-INDEX CHECK PASSED: ${checks.length} checks`);

