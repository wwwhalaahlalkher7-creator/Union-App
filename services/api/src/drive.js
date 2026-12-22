import {
  headers, json, ok, databaseErrorResponse, error, parseJson, clampInt, queryAll, queryOne, rowMap,
  parseJsonValue, currentQuotaMonth, bearer, sha256, token, pbkdf2Hash, timingSafeEqualHex, makeId, sqlValue, positiveInt,
  PUBLIC_MAX, AUTH_ACCESS_TTL, AUTH_REFRESH_TTL, AUTH_MAX_FAILED, AUTH_LOCK_SECONDS, AUTH_IP_WINDOW_SECONDS,
  AUTH_IP_LOGIN_LIMIT, AUTH_IP_REFRESH_LIMIT, PBKDF2_ITERATIONS, XP_DAILY_CAP, XP_LEVEL_BASE,
  EINO_MAX_MESSAGE, EINO_MAX_CONTEXT, EINO_WINDOW_SECONDS, EINO_WINDOW_LIMIT,
  EINO_STUDENT_DAILY_LIMIT_DEFAULT, EINO_GUEST_DAILY_LIMIT_DEFAULT, EINO_GLOBAL_DAILY_LIMIT_DEFAULT,
  R2_MAX_OBJECT_BYTES, R2_MAX_STORAGE_BYTES, R2_MAX_CLASS_A_MONTHLY, R2_MAX_UPLOAD_FILES_PER_REQUEST, R2_ALLOWED_TYPES,
  logEvent,
} from './core.js';
import { staffAuth } from './auth.js';
import { materials, subjects } from './academic.js';
import { writeAudit } from './admin.js';
import { enqueueEinoMaterialIndex, einoPdfIndexLimits } from './eino_index_queue.js';
export async function adminDriveAuth(ctx) {
  const a = await staffAuth(ctx);
  if (a.response) return a.response;
  if (!a.session.staff_user_id || a.session.staff_active !== 1) return error('STAFF_AUTH_REQUIRED', 'جلسة موظف الإدارة مطلوبة.', 403, ctx.requestId, ctx.cors);
  const role = a.session.staff_role_id;
  if (!['super_admin', 'academic_manager'].includes(role)) return error('FORBIDDEN', 'صلاحية إدارة المواد الأكاديمية مطلوبة.', 403, ctx.requestId, ctx.cors);
  return a;
}

export function normalizeDriveName(name) {
  return String(name || '')
    .trim()
    .replace(/[ًٌٍَُِّْـ]/g, '')
    .replace(/[إأآٱ]/g, 'ا')
    .replace(/ى/g, 'ي')
    .replace(/ة/g, 'ه')
    .replace(/\s+/g, ' ')
    .toLowerCase();
}

export function departmentAliases(department) {
  const aliases = [department?.name_ar, department?.name_en, department?.code];
  const code = normalizeDriveName(department?.code);
  if (code === 'ee') aliases.push('الهندسة الكهربائية الإلكترونية', 'الهندسة الكهربائية والالكترونية', 'كهرباء إلكترونية', 'كهرباء الكترونية');
  if (code === 'ce') aliases.push('الهندسة المدنية', 'مدنية');
  if (code === 'arch') aliases.push('هندسة العمارة', 'الهندسة المعمارية', 'معمار');
  return aliases.filter(Boolean);
}

export function semesterNumberFromName(name) {
  const value = normalizeDriveName(name);
  const arabic = {
    'الاول': 1, 'الأول': 1, 'اول': 1,
    'الثاني': 2, 'الثانى': 2, 'ثاني': 2,
    'الثالث': 3, 'ثالث': 3, 'الرابع': 4, 'رابع': 4,
    'الخامس': 5, 'خامس': 5, 'السادس': 6, 'سادس': 6,
    'السابع': 7, 'سابع': 7, 'الثامن': 8, 'ثامن': 8,
    'التاسع': 9, 'تاسع': 9, 'العاشر': 10, 'عاشر': 10,
  };
  for (const [word, number] of Object.entries(arabic)) {
    if (value.includes(word)) return number;
  }
  const match = value.match(/(?:semester|الفصل|سمستر|السمستر)\s*[-_#:]?\s*(\d{1,2})/i);
  return match ? Number(match[1]) : null;
}

export function isSupportedStudyPdf(file) {
  if (!file || file.isExam === true) return false;
  const mime = String(file.mimeType || file.mime_type || '').split(';')[0].trim().toLowerCase();
  const name = String(file.name || file.title || '').trim();
  if (mime) return mime === 'application/pdf';
  return /\.pdf$/i.test(name);
}

export function drivePin(description) {
  const value = String(description || '').toLowerCase();
  return ['pinned', 'مثبت', 'مثبّت'].some(k => value.includes(k));
}

export async function fetchAppsScriptIndex(ctx, forceRefresh = false) {
  const endpoint = String(ctx.env.GOOGLE_APPS_SCRIPT_DRIVE_URL || '').trim();
  const token = String(ctx.env.GOOGLE_APPS_SCRIPT_DRIVE_TOKEN || '').trim();
  if (!endpoint || !token) throw new Error('TRINEX Drive adapter is not configured.');
  let url;
  try { url = new URL(endpoint); } catch (e) { throw new Error('GOOGLE_APPS_SCRIPT_DRIVE_URL غير صالح.'); }
  url.searchParams.set('action', 'index');
  url.searchParams.set('token', token);
  if (forceRefresh) {
    url.searchParams.set('nocache', '1');
    url.searchParams.set('_ts', String(Date.now()));
  }

  // DriveApp traversal is I/O-bound and can legitimately take longer than a
  // normal API call for a large university library. Retry only transport
  // timeouts; never retry malformed/partial indexes as if they were transient.
  const timeoutMs = Math.max(25000, Math.min(110000, Number(ctx.env.DRIVE_INDEX_TIMEOUT_MS || 110000)));
  const maxAttempts = 2;
  let lastError;
  for (let attempt = 1; attempt <= maxAttempts; attempt++) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    const startedAt = Date.now();
    try {
      const response = await fetch(url.toString(), {
        method: 'GET',
        headers: { accept: 'application/json', 'cache-control': 'no-cache' },
        signal: controller.signal,
      });
      if (!response.ok) throw new Error(`Apps Script index failed (${response.status}).`);
      const data = await response.json();
      if (!data || data.success !== true || !Array.isArray(data.files)) {
        throw new Error(String(data?.error || 'Apps Script returned an invalid index.'));
      }
      logEvent('info', 'drive_index_fetch_completed', {
        requestId: ctx.requestId, component: 'drive', operation: 'index_fetch',
        attempt, durationMs: Date.now() - startedAt,
        sections: Array.isArray(data.sections) ? data.sections.length : null,
        folders: Array.isArray(data.folders) ? data.folders.length : null,
        files: data.files.length,
        generatedAt: data.generatedAt || null,
      });
      return data;
    } catch (e) {
      lastError = e;
      const timedOut = e?.name === 'AbortError' || /timeout|timed out/i.test(String(e?.message || ''));
      logEvent('warn', 'drive_index_fetch_attempt_failed', {
        requestId: ctx.requestId, component: 'drive', operation: 'index_fetch',
        attempt, maxAttempts, durationMs: Date.now() - startedAt,
        errorName: e?.name || 'Error', timedOut,
      });
      if (!timedOut || attempt === maxAttempts) throw e;
      await new Promise(resolve => setTimeout(resolve, 1200 * attempt));
    } finally {
      clearTimeout(timer);
    }
  }
  throw lastError || new Error('Apps Script index fetch failed.');
}

export async function deleteDriveFilesViaAppsScript(ctx, fileIds) {
  const uniqueIds = [...new Set((Array.isArray(fileIds) ? fileIds : []).map(v => String(v || '').trim()).filter(Boolean))];
  if (!uniqueIds.length) return { deleted: [], count: 0 };
  const endpoint = String(ctx.env.GOOGLE_APPS_SCRIPT_DRIVE_URL || '').trim();
  const token = String(ctx.env.GOOGLE_APPS_SCRIPT_DRIVE_TOKEN || '').trim();
  if (!endpoint || !token) throw new Error('TRINEX Drive adapter is not configured.');
  let url;
  try { url = new URL(endpoint); } catch (e) { throw new Error('GOOGLE_APPS_SCRIPT_DRIVE_URL غير صالح.'); }
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 30000);
  try {
    const response = await fetch(url.toString(), {
      method: 'POST',
      headers: { 'content-type': 'application/json', accept: 'application/json' },
      body: JSON.stringify({ action: 'deleteFiles', token, fileIds: uniqueIds }),
      signal: controller.signal,
    });
    if (!response.ok) throw new Error(`Apps Script delete failed (${response.status}).`);
    const data = await response.json();
    if (!data || data.success !== true || Number(data.failedCount || 0) > 0) {
      throw new Error(String(data?.error || `فشل حذف ${Number(data?.failedCount || 0)} ملف من Google Drive.`));
    }
    return data;
  } finally { clearTimeout(timeout); }
}

export async function deleteDriveFoldersViaAppsScript(ctx, folderIds) {
  const uniqueIds = [...new Set((Array.isArray(folderIds) ? folderIds : []).map(v => String(v || '').trim()).filter(Boolean))];
  if (!uniqueIds.length) return { deleted: [], count: 0 };
  const endpoint = String(ctx.env.GOOGLE_APPS_SCRIPT_DRIVE_URL || '').trim();
  const tokenValue = String(ctx.env.GOOGLE_APPS_SCRIPT_DRIVE_TOKEN || '').trim();
  if (!endpoint || !tokenValue) throw new Error('TRINEX Drive adapter is not configured.');
  const response = await fetch(endpoint, {
    method: 'POST',
    headers: { 'content-type': 'application/json', accept: 'application/json' },
    body: JSON.stringify({ action: 'deleteFolders', token: tokenValue, folderIds: uniqueIds }),
    signal: AbortSignal.timeout(30000),
  });
  if (!response.ok) throw new Error(`Apps Script folder delete failed (${response.status}).`);
  const data = await response.json();
  if (!data || data.success !== true || Number(data.failedCount || 0) > 0) {
    throw new Error(String(data?.error || `فشل حذف ${Number(data?.failedCount || 0)} مجلد من Google Drive.`));
  }
  return data;
}

export async function adminDriveSync(ctx) {
  const a = await adminDriveAuth(ctx); if (a.response) return a.response;
  const syncId = crypto.randomUUID();
  const syncStartedAt = Date.now();
  const syncMark = new Date(syncStartedAt).toISOString();
  const configuredUrl = String(ctx.env.GOOGLE_APPS_SCRIPT_DRIVE_URL || '').trim();
  if (!configuredUrl) return error('DRIVE_NOT_CONFIGURED', 'رابط Google Apps Script غير مهيأ.', 503, ctx.requestId, ctx.cors);
  await ctx.env.DB.prepare('INSERT INTO drive_sync_runs (id, root_folder_id, status, triggered_by) VALUES (?, ?, ?, ?)')
    .bind(syncId, 'apps-script', 'running', a.session.staff_user_id).run();

  try {
    // A manual sync must never reconcile against the 15-minute Apps Script cache.
    // nocache is forced here even when the caller forgets to pass the query flag.
    const index = await fetchAppsScriptIndex(ctx, true);
    if (!Array.isArray(index.sections) || !Array.isArray(index.folders) || !Array.isArray(index.files)) {
      throw new Error('فهرس Drive غير مكتمل: الأقسام والمجلدات والملفات يجب أن تكون قوائم صريحة. لم تُجرَ أي تغييرات.');
    }
    // A destructive reconciliation requires an explicit completeness contract.
    // Older Apps Script deployments without these counters must be redeployed;
    // silently accepting them would make partial Drive snapshots indistinguishable
    // from authoritative removals.
    const countFields = ['sectionCount', 'semesterCount', 'folderCount', 'fileCount'];
    if (!index.meta || index.meta.complete !== true || countFields.some((field) =>
      !Number.isInteger(index.meta[field]) || index.meta[field] < 0)) {
      throw new Error('فهرس Drive لا يثبت اكتماله أو يفتقد أعداد التحقق المطلوبة. حدّث نشر TRINEX Drive ثم أعد المزامنة. لم تُجرَ أي تغييرات.');
    }
    const reportedSectionCount = index.meta.sectionCount;
    const reportedFolderCount = index.meta.folderCount;
    const reportedSemesterCount = index.meta.semesterCount;
    const reportedFileCount = index.meta.fileCount;
    const actualSemesterCount = index.sections.reduce((count, section) => count + (Array.isArray(section?.semesters) ? section.semesters.length : 0), 0);
    if (reportedSectionCount !== index.sections.length ||
        reportedFolderCount !== index.folders.length ||
        reportedSemesterCount !== actualSemesterCount ||
        reportedFileCount !== index.files.length) {
      throw new Error('فهرس Drive غير متسق: أعداد الأقسام أو الفصول أو المجلدات أو الملفات لا تطابق البيانات المستلمة. لم تُجرَ أي تغييرات.');
    }

    const departments = await queryAll(ctx.env, 'SELECT * FROM departments');
    const semesters = await queryAll(ctx.env, 'SELECT * FROM semesters');
    const depByName = new Map();
    const depByDriveId = new Map();
    const semNameCandidates = new Map();
    const semByDriveId = new Map();
    const orphanSemesterDriveIds = new Set();
    for (const d of departments) {
      for (const n of departmentAliases(d)) {
        const key = normalizeDriveName(n);
        const previous = depByName.get(key);
        // Prefer an active department when legacy inactive records share its alias.
        if (!previous || (Number(d.active) === 1 && Number(previous.active) !== 1)) depByName.set(key, d);
      }
    }
    for (const sem of semesters) {
      for (const n of [sem.name_ar, sem.name_en, `semester ${sem.number}`, `الفصل ${sem.number}`, `سمستر ${sem.number}`, `السمستر ${sem.number}`]) {
        if (!n) continue;
        const key = normalizeDriveName(n);
        if (!semNameCandidates.has(key)) semNameCandidates.set(key, []);
        if (!semNameCandidates.get(key).some(item => item.id === sem.id)) semNameCandidates.get(key).push(sem);
      }
    }

    // Include inactive rows when resolving legacy Drive IDs. This lets us
    // recognize an old semester folder and remove it from the active index,
    // instead of treating it as a broken active mapping that blocks the sync.
    const oldDepartmentFolders = await queryAll(ctx.env, "SELECT id,department_id FROM drive_folder_index WHERE folder_type='department'");
    const oldSemesterFolders = await queryAll(ctx.env, "SELECT id,semester_id FROM drive_folder_index WHERE folder_type='semester'");
    for (const row of oldDepartmentFolders) {
      const id = String(row.id || '').replace(/^apps-script-department-/, '');
      const dep = departments.find(x => x.id === row.department_id);
      if (id && dep) depByDriveId.set(id, dep);
    }
    for (const row of oldSemesterFolders) {
      const id = String(row.id || '').replace(/^apps-script-semester-/, '');
      const sem = semesters.find(x => x.id === row.semester_id);
      if (id && sem) semByDriveId.set(id, sem);
      else if (id) orphanSemesterDriveIds.add(id);
    }
    const resolveSemester = (driveId, name) => {
      if (orphanSemesterDriveIds.has(String(driveId || ''))) return null;
      const byId = semByDriveId.get(String(driveId || ''));
      if (byId) return byId;
      const candidates = semNameCandidates.get(normalizeDriveName(name)) || [];
      // Do not prefer the sole active row when an inactive semester has the
      // same label. Once an inactive folder mapping is physically deleted,
      // that shortcut could relabel an old folder as the new active semester.
      // Ambiguity must be skipped, never guessed.
      if (candidates.length === 1) return candidates[0];
      if (candidates.length > 1) return null;
      const number = semesterNumberFromName(name);
      if (number == null) return null;
      const numberCandidates = semesters.filter(item => Number(item.number) === number);
      return numberCandidates.length === 1 ? numberCandidates[0] : null;
    };

    const activeSectionByDriveId = new Map();
    const activeSemesterByDriveId = new Map();
    const activeDepartmentIds = new Set();
    const activeSemesterIds = new Set();
    let ignoredSections = 0;
    let ignoredSemesters = 0;
    let ignoredFolders = 0;
    let ignoredFiles = 0;

    const seenSectionIds = new Set();
    for (const section of index.sections) {
      const sectionId = String(section?.id || '').trim();
      const sectionName = String(section?.name || '').trim();
      if (!sectionId || !sectionName || !Array.isArray(section.semesters)) {
        throw new Error('فهرس Drive يحتوي على قسم أو قائمة فصول غير صالحة. لم تُجرَ أي تغييرات.');
      }
      if (seenSectionIds.has(sectionId)) throw new Error('فهرس Drive يحتوي على معرف قسم مكرر. لم تُجرَ أي تغييرات.');
      seenSectionIds.add(sectionId);

      const dep = depByDriveId.get(sectionId) || depByName.get(normalizeDriveName(sectionName));
      // Sections that are disabled or not registered in the academic catalogue
      // are intentionally omitted from the active Drive index. They must not
      // prevent syncing valid active departments.
      if (!dep || Number(dep.active) !== 1) {
        ignoredSections++;
        continue;
      }
      activeSectionByDriveId.set(sectionId, dep);
      activeDepartmentIds.add(dep.id);

      for (const semesterFolder of section.semesters) {
        const driveSemesterId = String(semesterFolder?.id || '').trim();
        const semesterName = String(semesterFolder?.name || '').trim();
        if (!driveSemesterId || !semesterName) {
          throw new Error('فهرس Drive يحتوي على مجلد فصل دراسي بمعرف أو اسم فارغ. لم تُجرَ أي تغييرات.');
        }
        const sem = resolveSemester(driveSemesterId, semesterName);
        // Old, inactive, and not-yet-registered semesters are dropped from
        // the sync snapshot. Their D1 academic records are left untouched.
        if (!sem || Number(sem.active) !== 1) {
          ignoredSemesters++;
          continue;
        }
        const previous = activeSemesterByDriveId.get(driveSemesterId);
        if (previous && (previous.sem.id !== sem.id || previous.dep.id !== dep.id)) {
          throw new Error('فهرس Drive يربط مجلد الفصل نفسه بأكثر من قسم. لم تُجرَ أي تغييرات.');
        }
        activeSemesterByDriveId.set(driveSemesterId, { sem, dep, name: semesterName, sectionDriveId: sectionId });
        activeSemesterIds.add(sem.id);
      }
    }

    // Build a filtered, validated snapshot before writing anything to D1.
    // This is the key safety boundary: bad or partial indexes never trigger
    // partial upserts followed by destructive reconciliation.
    const activeFolders = [];
    const folderById = new Map();
    for (const folder of index.folders) {
      const id = String(folder?.id || '').trim();
      const semesterDriveId = String(folder?.semesterId || '').trim();
      const sectionDriveId = String(folder?.sectionId || '').trim();
      const semesterContext = activeSemesterByDriveId.get(semesterDriveId);
      const dep = activeSectionByDriveId.get(sectionDriveId);
      if (!semesterContext || !dep) {
        ignoredFolders++;
        continue;
      }
      if (!id || !String(folder?.name || '').trim() ||
          semesterContext.dep.id !== dep.id ||
          String(folder.parentId || '') !== semesterDriveId) {
        throw new Error('فهرس Drive يحتوي على مجلد مادة غير متسق مع القسم أو الفصل الأب. لم تُجرَ أي تغييرات.');
      }
      if (folderById.has(id)) throw new Error('فهرس Drive يحتوي على مجلد مادة مكرر. لم تُجرَ أي تغييرات.');
      folderById.set(id, folder);
      activeFolders.push(folder);
    }

    const seenFileIds = new Set();
    const activeFiles = [];
    for (const file of index.files) {
      const id = String(file?.id || '').trim();
      if (!id || !String(file?.name || '').trim()) {
        throw new Error('فهرس Drive يحتوي على ملف بمعرف أو اسم فارغ. لم تُجرَ أي تغييرات.');
      }
      if (seenFileIds.has(id)) throw new Error('فهرس Drive يحتوي على معرف ملف مكرر. لم تُجرَ أي تغييرات.');
      seenFileIds.add(id);
      if (file.size != null && (!Number.isFinite(Number(file.size)) || Number(file.size) < 0)) {
        throw new Error('فهرس Drive يحتوي على حجم ملف غير صالح. لم تُجرَ أي تغييرات.');
      }
      const semesterDriveId = String(file.semesterId || '').trim();
      const semesterContext = activeSemesterByDriveId.get(semesterDriveId);
      const dep = activeSectionByDriveId.get(String(file.sectionId || '').trim());
      if (!semesterContext || !dep) {
        ignoredFiles++;
        continue;
      }
      if (semesterContext.dep.id !== dep.id) {
        throw new Error('فهرس Drive يربط ملفاً بقسم وفصل غير متطابقين. لم تُجرَ أي تغييرات.');
      }
      if (file.materialFolderId) {
        const parentFolder = folderById.get(String(file.materialFolderId));
        // Folder records are validated before files, but a file may refer to
        // a folder which was omitted from the index. That is a partial index.
        if (!parentFolder || String(parentFolder.semesterId) !== semesterDriveId || String(parentFolder.sectionId) !== String(file.sectionId)) {
          throw new Error('فهرس Drive يحتوي على ملف يشير إلى مجلد مادة غير موجود أو غير مطابق. لم تُجرَ أي تغييرات.');
        }
      }
      activeFiles.push(file);
    }

    // A completely empty response must never be accepted as an authoritative
    // deletion when D1 already contains live Drive materials.
    if (index.sections.length === 0 && index.folders.length === 0 && index.files.length === 0) {
      const existing = await queryOne(ctx.env, "SELECT COUNT(*) AS count FROM materials m JOIN subjects s ON s.id=m.subject_id WHERE m.source='drive' AND m.active=1 AND s.semester_id IN (SELECT id FROM semesters WHERE active=1)");
      if (Number(existing?.count || 0) > 0) {
        throw new Error('أعاد Google Drive فهرساً فارغاً بينما توجد مواد مسجلة. أُلغيت المزامنة لحماية المواد الحالية. تحقق من صلاحية مجلد ROOT_FOLDER_ID وحساب Apps Script.');
      }
    }

    const studyFiles = activeFiles.filter(isSupportedStudyPdf);
    const subjectGroups = new Map();
    const ensureGroup = (folder, file = null) => {
      const semesterDriveId = String(folder?.semesterId || file?.semesterId || '').trim();
      const sectionDriveId = String(folder?.sectionId || file?.sectionId || '').trim();
      const semesterContext = activeSemesterByDriveId.get(semesterDriveId);
      const dep = activeSectionByDriveId.get(sectionDriveId);
      if (!semesterContext || !dep || semesterContext.dep.id !== dep.id) return null;
      const folderId = String(folder?.id || file?.materialFolderId || '').trim();
      const materialName = String(folder?.name || file?.materialName || 'مواد عامة').trim() || 'مواد عامة';
      const key = folderId ? `${dep.id}::${semesterContext.sem.id}::${folderId}` : `${dep.id}::${semesterContext.sem.id}::root:${normalizeDriveName(materialName)}`;
      if (!subjectGroups.has(key)) {
        subjectGroups.set(key, {
          dep, sem: semesterContext.sem, materialName, folderId,
          files: [], folder: folder || null,
        });
      }
      return subjectGroups.get(key);
    };

    for (const folder of activeFolders) ensureGroup(folder);
    for (const file of studyFiles) {
      const folder = file.materialFolderId ? folderById.get(String(file.materialFolderId)) : null;
      const group = ensureGroup(folder, file);
      if (!group) throw new Error('تعذّر ربط ملف دراسي بفصل وقسم نشطين. لم تُجرَ أي تغييرات.');
      group.files.push(file);
    }

    const activeSubjectIds = [];
    const materialPlans = [];
    const activeDriveIds = [];
    for (const group of subjectGroups.values()) {
      const folderId = group.folderId;
      const subjectId = folderId
        ? `drive-subject-${folderId}`
        : `drive-subject-root-${group.sem.id}-${group.dep.id}-${normalizeDriveName(group.materialName).replace(/[^a-z0-9\u0600-\u06ff]+/gi, '-').slice(0, 70)}`;
      const subjectCode = folderId ? `DRIVE:FOLDER:${folderId}` : `DRIVE:ROOT:${group.sem.id}:${normalizeDriveName(group.materialName)}`;
      activeSubjectIds.push(subjectId);
      if (folderId) {
        materialPlans.push({ type: 'subject-folder', group, subjectId, subjectCode });
      } else {
        materialPlans.push({ type: 'root-subject', group, subjectId, subjectCode });
      }
      for (const file of group.files) {
        activeDriveIds.push(String(file.id));
        materialPlans.push({ type: 'material', group, subjectId, file });
      }
    }

    const foldersSeen = activeSectionByDriveId.size + activeSemesterByDriveId.size + activeFolders.length;
    const filesSeen = activeFiles.length;
    let upserted = 0;
    let deactivated = 0;

    // Phase 2: apply all validated upserts. Any failure here stops before the
    // destructive cleanup phase; a retry is idempotent because IDs are stable.
    for (const [sectionDriveId, dep] of activeSectionByDriveId) {
      const section = index.sections.find(item => String(item.id) === sectionDriveId);
      const depIndexId = `apps-script-department-${sectionDriveId}`;
      await ctx.env.DB.prepare(`INSERT INTO drive_folder_index (id,parent_id,folder_type,department_id,name,modified_at,active,last_synced_at)
        VALUES (?,?,?,?,?,?,1,?)
        ON CONFLICT(id) DO UPDATE SET parent_id=excluded.parent_id,folder_type=excluded.folder_type,department_id=excluded.department_id,name=excluded.name,modified_at=excluded.modified_at,active=1,last_synced_at=excluded.last_synced_at`)
        .bind(depIndexId, 'apps-script-root', 'department', dep.id, section?.name || dep.name_ar, null, syncMark).run();
    }

    for (const [driveSemesterId, context] of activeSemesterByDriveId) {
      const semIndexId = `apps-script-semester-${driveSemesterId}`;
      const parentSectionId = context.sectionDriveId;
      await ctx.env.DB.prepare(`INSERT INTO drive_folder_index (id,parent_id,folder_type,department_id,semester_id,name,modified_at,active,last_synced_at)
        VALUES (?,?,?,?,?,?,?,1,?)
        ON CONFLICT(id) DO UPDATE SET parent_id=excluded.parent_id,folder_type=excluded.folder_type,department_id=excluded.department_id,semester_id=excluded.semester_id,name=excluded.name,modified_at=excluded.modified_at,active=1,last_synced_at=excluded.last_synced_at`)
        .bind(semIndexId, `apps-script-department-${parentSectionId || ''}`, 'semester', context.dep.id, context.sem.id, context.name, null, syncMark).run();
    }

    for (const plan of materialPlans) {
      if (plan.type === 'material') {
        const { group, subjectId, file } = plan;
        const materialId = `drive-material-${file.id}`;
        const previous = await queryOne(ctx.env, 'SELECT id, subject_id, drive_modified_at, active FROM materials WHERE id=?', materialId);
        const existingChunks = await queryOne(ctx.env, 'SELECT COUNT(*) AS count FROM eino_material_chunks WHERE material_id=?', materialId);
        const link = file.link || `https://drive.google.com/file/d/${file.id}/view`;
        await ctx.env.DB.prepare(`INSERT INTO materials
          (id,subject_id,title,description,drive_file_id,drive_url,mime_type,size_bytes,active,sort_order,drive_parent_id,drive_modified_at,drive_web_view_url,pinned,source,last_synced_at)
          VALUES (?,?,?,?,?,?,?,?,1,0,?,?,?,?,'drive',CURRENT_TIMESTAMP)
          ON CONFLICT(id) DO UPDATE SET subject_id=excluded.subject_id,title=excluded.title,description=excluded.description,
          drive_url=excluded.drive_url,mime_type=excluded.mime_type,size_bytes=excluded.size_bytes,active=1,
          drive_parent_id=excluded.drive_parent_id,drive_modified_at=excluded.drive_modified_at,
          drive_web_view_url=excluded.drive_web_view_url,pinned=excluded.pinned,source='drive',last_synced_at=CURRENT_TIMESTAMP`)
          .bind(materialId, subjectId, file.name, file.description || null, file.id, link, 'application/pdf', Number(file.size || 0), file.materialFolderId || file.semesterId, file.modified || null, file.previewLink || link, file.pinned ? 1 : 0).run();
        const needsIndex = !existingChunks || Number(existingChunks.count || 0) === 0 || !previous || previous.subject_id !== subjectId || String(previous.drive_modified_at || '') !== String(file.modified || '');
        if (needsIndex) await enqueueEinoMaterialIndex(ctx.env, materialId, file.modified || null);
        upserted++;
        continue;
      }

      const { group, subjectId, subjectCode } = plan;
      const folderId = group.folderId;
      await ctx.env.DB.prepare(`INSERT INTO subjects (id,semester_id,department_id,code,name_ar,name_en,active,sort_order) VALUES (?,?,?,?,?,?,1,0)
        ON CONFLICT(id) DO UPDATE SET semester_id=excluded.semester_id,department_id=excluded.department_id,code=excluded.code,name_ar=excluded.name_ar,name_en=excluded.name_en,active=1`)
        .bind(subjectId, group.sem.id, group.dep.id, subjectCode, group.materialName, group.materialName).run();
      if (folderId) {
        const folderIndexId = `apps-script-subject-${folderId}`;
        const semesterDriveId = String(group.folder?.semesterId || '');
        await ctx.env.DB.prepare(`INSERT INTO drive_folder_index (id,parent_id,folder_type,department_id,semester_id,subject_id,name,modified_at,active,last_synced_at)
          VALUES (?,?,?,?,?,?,?,?,1,?)
          ON CONFLICT(id) DO UPDATE SET parent_id=excluded.parent_id,folder_type=excluded.folder_type,department_id=excluded.department_id,semester_id=excluded.semester_id,subject_id=excluded.subject_id,name=excluded.name,modified_at=excluded.modified_at,active=1,last_synced_at=excluded.last_synced_at`)
          .bind(folderIndexId, `apps-script-semester-${semesterDriveId}`, 'subject', group.dep.id, group.sem.id, subjectId, group.materialName, group.folder?.modified || null, syncMark).run();
      }
    }

    // Phase 3: destructive reconciliation is scoped strictly to active
    // semesters actually represented in this complete Drive snapshot.
    const scopeSemesterIds = [...activeSemesterIds];
    if (scopeSemesterIds.length) {
      const scopePlaceholders = scopeSemesterIds.map(() => '?').join(',');
      const activeSet = new Set(activeDriveIds);
      const existingRows = await queryAll(ctx.env, `SELECT m.id,m.drive_file_id FROM materials m JOIN subjects s ON s.id=m.subject_id
        WHERE m.source='drive' AND m.active=1 AND m.drive_file_id IS NOT NULL AND s.semester_id IN (${scopePlaceholders})`, ...scopeSemesterIds);
      const staleRows = existingRows.filter(row => !activeSet.has(String(row.drive_file_id || '')));
      // Small transactional batches keep a failed cleanup from leaving a
      // partially-updated material's Eino chunks or queue state behind.
      for (let i = 0; i < staleRows.length; i += 20) {
        const chunk = staleRows.slice(i, i + 20);
        const statements = [];
        for (const row of chunk) {
          statements.push(ctx.env.DB.prepare("UPDATE materials SET active=0, updated_at=CURRENT_TIMESTAMP, last_synced_at=CURRENT_TIMESTAMP WHERE id=? AND source='drive'").bind(row.id));
          statements.push(ctx.env.DB.prepare('DELETE FROM eino_material_chunks WHERE material_id=?').bind(row.id));
          statements.push(ctx.env.DB.prepare("UPDATE eino_material_index_queue SET status='cancelled',updated_at=CURRENT_TIMESTAMP,finished_at=CURRENT_TIMESTAMP WHERE material_id=?").bind(row.id));
        }
        if (typeof ctx.env.DB.batch === 'function') await ctx.env.DB.batch(statements);
        else for (const statement of statements) await statement.run();
        deactivated += chunk.length;
      }
      const subjectPlaceholders = activeSubjectIds.map(() => '?').join(',');
      const subjectSql = activeSubjectIds.length
        ? `UPDATE subjects SET active=0 WHERE code LIKE 'DRIVE:%' AND semester_id IN (${scopePlaceholders}) AND id NOT IN (${subjectPlaceholders})`
        : `UPDATE subjects SET active=0 WHERE code LIKE 'DRIVE:%' AND semester_id IN (${scopePlaceholders})`;
      await ctx.env.DB.prepare(subjectSql).bind(...scopeSemesterIds, ...activeSubjectIds).run();
    }

    // Keep active folder rows aligned with the active scope, and physically
    // remove inactive/removed semester entries from the Drive index. The
    // semester, subject and material records themselves are not archived or
    // changed merely because a semester became inactive.
    const staleConditions = [];
    const staleBindings = [];
    if (activeDepartmentIds.size) {
      const ids = [...activeDepartmentIds];
      staleConditions.push(`(folder_type='department' AND department_id IN (${ids.map(() => '?').join(',')}))`);
      staleBindings.push(...ids);
    }
    if (scopeSemesterIds.length) {
      staleConditions.push(`semester_id IN (${scopeSemesterIds.map(() => '?').join(',')})`);
      staleBindings.push(...scopeSemesterIds);
    }
    if (staleConditions.length) {
      await ctx.env.DB.prepare(`UPDATE drive_folder_index SET active=0
        WHERE last_synced_at < ?
          AND (${staleConditions.join(' OR ')})`).bind(syncMark, ...staleBindings).run();
    }
    await ctx.env.DB.prepare(`DELETE FROM drive_folder_index
      WHERE semester_id IN (SELECT id FROM semesters WHERE active<>1)
         OR semester_id NOT IN (SELECT id FROM semesters)
         OR department_id IN (SELECT id FROM departments WHERE active<>1)
         OR department_id NOT IN (SELECT id FROM departments)`).run();

    await ctx.env.DB.prepare("UPDATE drive_sync_runs SET status='success', finished_at=CURRENT_TIMESTAMP, folders_seen=?, files_seen=?, materials_upserted=?, materials_deactivated=? WHERE id=?")
      .bind(foldersSeen, filesSeen, upserted, deactivated, syncId).run();
    logEvent('info', 'drive_sync_completed', { requestId: ctx.requestId, component: 'drive', operation: 'reconcile', syncId, status: 'success', foldersSeen, filesSeen, materialsUpserted: upserted, materialsDeactivated: deactivated, durationMs: Date.now() - syncStartedAt });
    return ok(ctx, {
      syncId,
      source: 'google-apps-script',
      generatedAt: index.generatedAt || null,
      foldersSeen,
      filesSeen,
      materialsUpserted: upserted,
      materialsDeactivated: deactivated,
      ignoredSections,
      ignoredSemesters,
      ignoredFolders,
      ignoredFiles,
      forceRefresh: true,
      inactiveSemesterIndexEntriesRemoved: true,
    });
  } catch (e) {
    await ctx.env.DB.prepare("UPDATE drive_sync_runs SET status='failed', finished_at=CURRENT_TIMESTAMP, error_message=? WHERE id=?")
      .bind(String(e?.message || e).slice(0,1000), syncId).run();
    logEvent('error', 'drive_sync_failed', { requestId: ctx.requestId, component: 'drive', operation: 'reconcile', syncId, status: 'failed', errorName: e?.name || 'Error', durationMs: Date.now() - syncStartedAt });
    return error('DRIVE_SYNC_FAILED', 'تعذّر مزامنة المواد من Google Drive عبر Apps Script.', 502, ctx.requestId, ctx.cors, e?.message || 'unknown');
  }
}

async function callAppsScriptDriveAction(ctx, action, fields = {}) {
  const endpoint = String(ctx.env.GOOGLE_APPS_SCRIPT_DRIVE_URL || '').trim();
  const tokenValue = String(ctx.env.GOOGLE_APPS_SCRIPT_DRIVE_TOKEN || '').trim();
  if (!endpoint || !tokenValue) throw new Error('TRINEX Drive adapter is not configured.');
  const response = await fetch(endpoint, {
    method: 'POST',
    headers: { 'content-type': 'application/json', accept: 'application/json' },
    body: JSON.stringify({ action, token: tokenValue, ...fields }),
    signal: AbortSignal.timeout(action === 'uploadPdf' ? 60000 : 30000),
  });
  if (!response.ok) throw new Error(`Apps Script ${action} failed (${response.status}).`);
  const data = await response.json();
  if (!data || data.success !== true || Number(data.failedCount || 0) > 0) {
    throw new Error(String(data?.error || `فشل تنفيذ العملية ${action} في Google Drive.`));
  }
  return data;
}

function cleanDriveName(value) {
  const name = String(value || '').trim();
  if (!name || name.length > 180 || /[\\/\u0000-\u001f]/.test(name)) throw new Error('اسم العنصر غير صالح.');
  return name;
}

function driveFolderIdFromIndex(row, prefix) {
  const id = String(row?.id || '');
  return id.startsWith(prefix) ? id.slice(prefix.length) : '';
}

export async function adminDriveCreateFolder(ctx) {
  const auth = await adminDriveAuth(ctx); if (auth.response) return auth.response;
  try {
    const body = await parseJson(ctx.request);
    const semesterId = String(body.semesterId || body.semester_id || '').trim();
    const departmentId = String(body.departmentId || body.department_id || '').trim();
    const name = cleanDriveName(body.name);
    if (!semesterId || !departmentId) return error('DRIVE_PARENT_REQUIRED', 'القسم والفصل الدراسي مطلوبان.', 400, ctx.requestId, ctx.cors);
    const parent = await queryOne(ctx.env, "SELECT * FROM drive_folder_index WHERE folder_type='semester' AND semester_id=? AND department_id=? AND active=1 ORDER BY last_synced_at DESC LIMIT 1", semesterId, departmentId);
    const parentFolderId = driveFolderIdFromIndex(parent, 'apps-script-semester-');
    if (!parentFolderId) return error('DRIVE_SEMESTER_NOT_INDEXED', 'زامن مكتبة Drive أولاً حتى يمكن ربط الفصل بمجلده الحقيقي.', 409, ctx.requestId, ctx.cors);
    const created = await callAppsScriptDriveAction(ctx, 'createFolder', { parentFolderId, name });
    const subjectId = `drive-subject-${created.id}`;
    await ctx.env.DB.batch([
      ctx.env.DB.prepare("INSERT INTO subjects (id,semester_id,department_id,code,name_ar,name_en,active,sort_order) VALUES (?,?,?,?,?,?,1,0) ON CONFLICT(id) DO UPDATE SET name_ar=excluded.name_ar,name_en=excluded.name_en,active=1")
        .bind(subjectId, semesterId, departmentId, `DRIVE:FOLDER:${created.id}`, created.name, created.name),
      ctx.env.DB.prepare("INSERT INTO drive_folder_index (id,parent_id,folder_type,department_id,semester_id,subject_id,name,active,last_synced_at) VALUES (?,?,?,?,?,?,?,1,CURRENT_TIMESTAMP) ON CONFLICT(id) DO UPDATE SET parent_id=excluded.parent_id,department_id=excluded.department_id,semester_id=excluded.semester_id,subject_id=excluded.subject_id,name=excluded.name,active=1,last_synced_at=CURRENT_TIMESTAMP")
        .bind(`apps-script-subject-${created.id}`, parent.id, 'subject', departmentId, semesterId, subjectId, created.name),
    ]);
    await writeAudit(ctx, auth.session.staff_user_id, 'create', 'drive_folder', created.id, { name: created.name, semester_id: semesterId });
    return ok(ctx, { id: subjectId, driveFolderId: created.id, name: created.name }, null, 201);
  } catch (e) {
    return error('DRIVE_FOLDER_CREATE_FAILED', 'تعذّر إنشاء مجلد المادة في Google Drive؛ لم يتم تسجيله في D1.', 502, ctx.requestId, ctx.cors, e?.message || 'unknown');
  }
}

export async function adminDriveRenameItem(ctx, itemId) {
  const auth = await adminDriveAuth(ctx); if (auth.response) return auth.response;
  try {
    const body = await parseJson(ctx.request);
    const name = cleanDriveName(body.name);
    const kind = String(body.kind || '').trim();
    if (kind === 'folder') {
      const subject = await queryOne(ctx.env, 'SELECT * FROM subjects WHERE id=? AND active=1', itemId);
      if (!subject) return error('DRIVE_SUBJECT_NOT_FOUND', 'مجلد المادة غير موجود.', 404, ctx.requestId, ctx.cors);
      const folder = await queryOne(ctx.env, "SELECT * FROM drive_folder_index WHERE subject_id=? AND folder_type='subject' AND active=1", itemId);
      const folderId = driveFolderIdFromIndex(folder, 'apps-script-subject-');
      if (!folderId) return error('DRIVE_FOLDER_NOT_INDEXED', 'لم يُعثر على معرّف مجلد Drive؛ نفّذ المزامنة أولاً.', 409, ctx.requestId, ctx.cors);
      const changed = await callAppsScriptDriveAction(ctx, 'renameFolder', { folderId, name });
      await ctx.env.DB.batch([
        ctx.env.DB.prepare('UPDATE subjects SET name_ar=?,name_en=? WHERE id=?').bind(changed.name, changed.name, itemId),
        ctx.env.DB.prepare('UPDATE drive_folder_index SET name=?,modified_at=?,last_synced_at=CURRENT_TIMESTAMP WHERE id=?').bind(changed.name, changed.modified || null, folder.id),
      ]);
      await writeAudit(ctx, auth.session.staff_user_id, 'rename', 'drive_folder', folderId, { name: changed.name });
      return ok(ctx, { id: itemId, name: changed.name });
    }
    if (kind === 'file') {
      const material = await queryOne(ctx.env, 'SELECT * FROM materials WHERE id=? AND active=1', itemId);
      if (!material?.drive_file_id || material.source !== 'drive') return error('DRIVE_FILE_NOT_FOUND', 'ملف Drive غير موجود أو غير قابل للتعديل.', 404, ctx.requestId, ctx.cors);
      const changed = await callAppsScriptDriveAction(ctx, 'renameFile', { fileId: material.drive_file_id, name });
      await ctx.env.DB.prepare('UPDATE materials SET title=?,drive_modified_at=?,updated_at=CURRENT_TIMESTAMP,last_synced_at=CURRENT_TIMESTAMP WHERE id=?').bind(changed.name, changed.modified || null, itemId).run();
      await writeAudit(ctx, auth.session.staff_user_id, 'rename', 'drive_file', material.drive_file_id, { name: changed.name });
      return ok(ctx, { id: itemId, name: changed.name });
    }
    return error('DRIVE_ITEM_KIND_INVALID', 'نوع العنصر غير مدعوم.', 400, ctx.requestId, ctx.cors);
  } catch (e) {
    return error('DRIVE_RENAME_FAILED', 'تعذّرت إعادة التسمية في Google Drive؛ لم يتم اعتماد تغيير في D1.', 502, ctx.requestId, ctx.cors, e?.message || 'unknown');
  }
}

export async function adminDriveUploadPdf(ctx) {
  const auth = await adminDriveAuth(ctx); if (auth.response) return auth.response;
  let uploaded = null;
  try {
    const body = await parseJson(ctx.request);
    const subjectId = String(body.subjectId || body.subject_id || '').trim();
    const name = cleanDriveName(body.name);
    const base64 = String(body.base64 || '');
    if (!subjectId || !base64) return error('DRIVE_UPLOAD_INPUT_INVALID', 'المادة وملف PDF مطلوبان.', 400, ctx.requestId, ctx.cors);
    if (base64.length > 28_000_000) return error('DRIVE_UPLOAD_TOO_LARGE', 'حجم ملف PDF يتجاوز 20MB.', 413, ctx.requestId, ctx.cors);
    const subject = await queryOne(ctx.env, 'SELECT * FROM subjects WHERE id=? AND active=1', subjectId);
    if (!subject) return error('DRIVE_SUBJECT_NOT_FOUND', 'مجلد المادة غير موجود.', 404, ctx.requestId, ctx.cors);
    const folder = await queryOne(ctx.env, "SELECT * FROM drive_folder_index WHERE subject_id=? AND folder_type='subject' AND active=1", subjectId);
    const parentFolderId = driveFolderIdFromIndex(folder, 'apps-script-subject-');
    if (!parentFolderId) return error('DRIVE_FOLDER_NOT_INDEXED', 'لم يُعثر على معرّف مجلد Drive؛ نفّذ المزامنة أولاً.', 409, ctx.requestId, ctx.cors);
    const queueLimit = einoPdfIndexLimits(ctx.env).queueMax;
    const queueDepth = await queryOne(ctx.env, "SELECT COUNT(*) AS count FROM eino_material_index_queue WHERE status IN ('queued','processing')");
    if (Number(queueDepth?.count || 0) >= queueLimit) return error('EINO_INDEX_QUEUE_FULL', 'قائمة فهرسة الملفات ممتلئة؛ أفرغ بعض المهام قبل رفع ملفات إضافية.', 429, ctx.requestId, ctx.cors);
    uploaded = await callAppsScriptDriveAction(ctx, 'uploadPdf', { parentFolderId, name, base64 });
    const materialId = `drive-material-${uploaded.id}`;
    await ctx.env.DB.batch([
      ctx.env.DB.prepare(`INSERT INTO materials (id,subject_id,title,drive_file_id,drive_url,drive_web_view_url,mime_type,size_bytes,active,sort_order,drive_parent_id,drive_modified_at,source,last_synced_at)
        VALUES (?,?,?,?,?,?, 'application/pdf', ?,1,0,?,?, 'drive',CURRENT_TIMESTAMP)
        ON CONFLICT(id) DO UPDATE SET subject_id=excluded.subject_id,title=excluded.title,drive_url=excluded.drive_url,drive_web_view_url=excluded.drive_web_view_url,size_bytes=excluded.size_bytes,active=1,drive_parent_id=excluded.drive_parent_id,drive_modified_at=excluded.drive_modified_at,source='drive',last_synced_at=CURRENT_TIMESTAMP`)
        .bind(materialId, subjectId, uploaded.name, uploaded.id, uploaded.link, uploaded.previewLink, Number(uploaded.size || 0), parentFolderId, uploaded.modified || null),
      // Queue the new file immediately: do not wait for an administrator to run
      // a separate Drive sync before Eino can learn from this newly published PDF.
      ctx.env.DB.prepare(`INSERT INTO eino_material_index_queue
        (material_id,source_modified_at,status,attempts,last_error,queued_at,updated_at,finished_at,priority)
        VALUES (?,?,'queued',0,NULL,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP,NULL,0)
        ON CONFLICT(material_id) DO UPDATE SET source_modified_at=excluded.source_modified_at,status='queued',attempts=0,last_error=NULL,queued_at=CURRENT_TIMESTAMP,updated_at=CURRENT_TIMESTAMP,finished_at=NULL,priority=MAX(eino_material_index_queue.priority,0)`)
        .bind(materialId, uploaded.modified || null),
      // Keep the audit row atomic with publication and indexing queue creation.
      // Returning an error after a successful upload would invite duplicate retries.
      ctx.env.DB.prepare('INSERT INTO audit_logs (id, actor_type, actor_id, action, resource_type, resource_id, metadata_json) VALUES (?, ?, ?, ?, ?, ?, ?)')
        .bind(crypto.randomUUID(), 'staff', auth.session.staff_user_id, 'create', 'drive_file', uploaded.id,
          JSON.stringify({ name: uploaded.name, subject_id: subjectId })),
    ]);
    return ok(ctx, { id: materialId, driveFileId: uploaded.id, name: uploaded.name, link: uploaded.link }, null, 201);
  } catch (e) {
    if (uploaded) {
      return error('DRIVE_UPLOAD_RECONCILIATION_REQUIRED', 'تم رفع الملف إلى Google Drive لكن تعذّر تأكيد تسجيله في قاعدة البيانات. نفّذ مزامنة Drive قبل إعادة الرفع لتجنب إنشاء نسخة مكررة.', 502, ctx.requestId, ctx.cors, e?.message || 'unknown');
    }
    return error('DRIVE_UPLOAD_FAILED', 'تعذّر رفع ملف PDF إلى Google Drive.', 502, ctx.requestId, ctx.cors, e?.message || 'unknown');
  }
}

export async function adminDriveSyncStatus(ctx) {
  const a = await adminDriveAuth(ctx); if (a.response) return a.response;
  const rows = await queryAll(ctx.env, 'SELECT * FROM drive_sync_runs ORDER BY started_at DESC LIMIT 10');
  return ok(ctx, rows);
}


async function fetchAppsScriptExamIndex(ctx) {
  const endpoint = String(ctx.env.GOOGLE_APPS_SCRIPT_DRIVE_URL || '').trim();
  const tokenValue = String(ctx.env.GOOGLE_APPS_SCRIPT_DRIVE_TOKEN || '').trim();
  if (!endpoint || !tokenValue) throw new Error('TRINEX Drive adapter is not configured.');
  const url = new URL(endpoint);
  url.searchParams.set('action', 'exams');
  url.searchParams.set('token', tokenValue);
  const response = await fetch(url.toString(), { headers: { accept: 'application/json' }, signal: AbortSignal.timeout(25000) });
  if (!response.ok) throw new Error(`Apps Script exams index failed (${response.status}).`);
  const data = await response.json();
  if (data?.success !== true || !Array.isArray(data.subjects)) throw new Error(String(data?.error || 'فهرس الامتحانات غير صالح.'));
  return data;
}

export async function adminExams(ctx) {
  const auth = await adminDriveAuth(ctx); if (auth.response) return auth.response;
  try {
    const index = await fetchAppsScriptExamIndex(ctx);
    if (ctx.request.method === 'GET') return ok(ctx, index);
    const body = await parseJson(ctx.request);
    const action = String(body.action || '').trim();
    const subjects = index.subjects;
    if (action === 'ensure-folder') {
      const subjectFolderId = String(body.subjectFolderId || '').trim();
      const subject = subjects.find(x => x.subjectFolderId === subjectFolderId);
      if (!subject) return error('EXAM_SUBJECT_NOT_FOUND', 'المادة غير موجودة في مكتبة Drive.', 404, ctx.requestId, ctx.cors);
      if (subject.examsFolderId) return ok(ctx, { id: subject.examsFolderId, name: subject.examsFolderName, existing: true });
      const created = await callAppsScriptDriveAction(ctx, 'createFolder', { parentFolderId: subjectFolderId, name: 'exams' });
      await writeAudit(ctx, auth.session.staff_user_id, 'create', 'exam_folder', created.id, { subject: subject.subjectName, semester: subject.semesterName });
      return ok(ctx, { id: created.id, name: created.name, existing: false }, null, 201);
    }
    if (action === 'upload') {
      const subjectFolderId = String(body.subjectFolderId || '').trim();
      const subject = subjects.find(x => x.subjectFolderId === subjectFolderId);
      if (!subject) return error('EXAM_SUBJECT_NOT_FOUND', 'المادة غير موجودة في مكتبة Drive.', 404, ctx.requestId, ctx.cors);
      let parentFolderId = subject.examsFolderId;
      if (!parentFolderId) {
        const created = await callAppsScriptDriveAction(ctx, 'createFolder', { parentFolderId: subjectFolderId, name: 'exams' });
        parentFolderId = created.id;
      }
      const name = cleanDriveName(body.name);
      const base64 = String(body.base64 || '');
      if (!base64 || base64.length > 28_000_000) return error('EXAM_UPLOAD_INVALID', 'ملف PDF مطلوب ويجب ألا يتجاوز 20MB.', 400, ctx.requestId, ctx.cors);
      uploaded = await callAppsScriptDriveAction(ctx, 'uploadPdf', { parentFolderId, name, base64 });
      await writeAudit(ctx, auth.session.staff_user_id, 'create', 'exam_file', uploaded.id, { name: uploaded.name, subject: subject.subjectName, semester: subject.semesterName });
      return ok(ctx, { ...uploaded, examsFolderId: parentFolderId }, null, 201);
    }
    if (action === 'rename') {
      const fileId = String(body.fileId || '').trim();
      const subject = subjects.find(x => (x.files || []).some(f => f.id === fileId));
      if (!subject) return error('EXAM_FILE_NOT_FOUND', 'ملف الامتحان غير موجود أو لم تتم مزامنته.', 404, ctx.requestId, ctx.cors);
      const name = cleanDriveName(body.name);
      const changed = await callAppsScriptDriveAction(ctx, 'renameFile', { fileId, name });
      await writeAudit(ctx, auth.session.staff_user_id, 'rename', 'exam_file', fileId, { name: changed.name, subject: subject.subjectName });
      return ok(ctx, changed);
    }
    if (action === 'delete') {
      const fileId = String(body.fileId || '').trim();
      const subject = subjects.find(x => (x.files || []).some(f => f.id === fileId));
      if (!subject) return error('EXAM_FILE_NOT_FOUND', 'ملف الامتحان غير موجود أو لم تتم مزامنته.', 404, ctx.requestId, ctx.cors);
      const result = await callAppsScriptDriveAction(ctx, 'deleteFiles', { fileIds: [fileId] });
      await writeAudit(ctx, auth.session.staff_user_id, 'delete', 'exam_file', fileId, { subject: subject.subjectName });
      return ok(ctx, result);
    }
    return error('EXAM_ACTION_INVALID', 'عملية إدارة الامتحانات غير مدعومة.', 400, ctx.requestId, ctx.cors);
  } catch (e) {
    return error('EXAM_MANAGEMENT_FAILED', 'تعذّر إدارة الامتحانات عبر Google Drive.', 502, ctx.requestId, ctx.cors, e?.message || 'unknown');
  }
}
