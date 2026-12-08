import assert from 'node:assert/strict';
import fs from 'node:fs';
import { buildPageAwarePdfChunks, rankStudentMaterialChunks } from '../services/api/src/eino.js';
import { enqueueEinoMaterialIndex, einoPdfIndexLimits, getEinoPdfIndexDailyUsage } from '../services/api/src/eino_index_queue.js';
import { routeOcr } from '../services/api/src/providers/router.js';

const root = new URL('../', import.meta.url);
const read = (path) => fs.readFileSync(new URL(path, root), 'utf8');

// Page-aware splitting preserves actual provider page indexes (zero-based -> one-based).
const pageChunks = buildPageAwarePdfChunks({ pages: [
  { index: 0, markdown: 'A'.repeat(1800) },
  { index: 3, markdown: 'B'.repeat(1200) },
]}, '', 700, 80, 20);
assert.ok(pageChunks.length >= 3);
assert.ok(pageChunks.filter((chunk) => chunk.content.includes('A')).every((chunk) => chunk.pageNumber === 1));
assert.ok(pageChunks.filter((chunk) => chunk.content.includes('B')).every((chunk) => chunk.pageNumber === 4));

// Flat OCR has no trustworthy page boundaries. Do not invent page numbers.
const flatChunks = buildPageAwarePdfChunks({ text: 'Flat text without page metadata '.repeat(80) }, 'Flat text without page metadata '.repeat(80));
assert.ok(flatChunks.length > 0);
assert.ok(flatChunks.every((chunk) => chunk.pageNumber === null));

// A form-feed separator is an explicit page boundary and may be numbered sequentially.
const formFeedChunks = buildPageAwarePdfChunks({}, `Page one ${'x'.repeat(1200)}\fPage two ${'y'.repeat(1200)}`);
assert.ok(formFeedChunks.some((chunk) => chunk.pageNumber === 1));
assert.ok(formFeedChunks.some((chunk) => chunk.pageNumber === 2));

const ranked = rankStudentMaterialChunks([
  { materialId: 'm-1', chunkIndex: 0, pageNumber: 7, content: 'Kirchhoff voltage law explains voltage around a closed circuit.', title: 'Circuit laws', subjectName: 'Circuits' },
], 'Kirchhoff voltage law');
assert.equal(ranked.length, 1);
assert.equal(ranked[0].pageNumber, 7, 'retrieval ranker must preserve the PDF page number');

// Page-scoped OCR must pass a provider page index and must not fall back to a
// provider that cannot guarantee page selection.
const previousFetch = globalThis.fetch;
let capturedOcrBody = null;
globalThis.fetch = async (input, init = {}) => {
  assert.equal(String(input), 'https://api.mistral.ai/v1/ocr');
  capturedOcrBody = JSON.parse(init.body);
  return new Response(JSON.stringify({ pages: [{ index: 5, markdown: 'Only selected page content' }], usage_info: { pages_processed: 1 } }), {
    status: 200,
    headers: { 'content-type': 'application/json' },
  });
};
try {
  const ocr = await routeOcr({ MISTRAL_API_KEY: 'test-key' }, {
    file: new TextEncoder().encode('%PDF-test').buffer,
    filename: 'selected.pdf', contentType: 'application/pdf', pages: [5],
  });
  assert.deepEqual(capturedOcrBody.pages, [5]);
  assert.equal(ocr.pages[0].index, 5);
  assert.equal(ocr.pages[0].markdown, 'Only selected page content');
  assert.equal(ocr.pagesProcessed, 1);
} finally {
  globalThis.fetch = previousFetch;
}

// A page-scoped request must not route to Free.ai when Mistral is unavailable,
// because the fallback cannot guarantee that only the selected page is read.
await assert.rejects(
  routeOcr({ FREE_AI_BASE_URL: 'https://free.example.test', FREE_AI_API_KEY: 'test-key' }, {
    file: new TextEncoder().encode('%PDF-test').buffer,
    filename: 'selected.pdf', contentType: 'application/pdf', pages: [5],
  }),
  (error) => error?.status === 503,
);

// Bounded queue: updating a row already inside the queue must remain possible
// at capacity; new active work must be rejected with a visible failed marker.
function fakeDb(existingRow, depthCount) {
  const operations = [];
  return {
    operations,
    prepare(sql) {
      const statement = { sql, values: [], bind(...values) { this.values = values; return this; } };
      statement.first = async () => {
        if (/SELECT material_id AS materialId, status FROM eino_material_index_queue/.test(sql)) return existingRow;
        if (/SELECT COUNT\(\*\) AS count FROM eino_material_index_queue/.test(sql)) return { count: depthCount };
        if (/FROM eino_pdf_index_daily_usage/.test(sql)) return { pagesProcessed: 11, documentsProcessed: 2, charactersExtracted: 9000 };
        return null;
      };
      statement.run = async () => { operations.push({ sql, values: statement.values }); return { success: true, meta: { changes: 1 } }; };
      return statement;
    },
  };
}

const limits = einoPdfIndexLimits({
  EINO_PDF_INDEX_DAILY_PAGE_LIMIT: '120',
  EINO_PDF_INDEX_DAILY_DOCUMENT_LIMIT: '12',
  EINO_PDF_INDEX_QUEUE_MAX: '1',
  EINO_PDF_INDEX_BATCH_SIZE: '2',
});
assert.deepEqual(limits, { dailyPages: 120, dailyDocuments: 12, queueMax: 1, batchSize: 2 });
const existingQueueDb = fakeDb({ materialId: 'm-queued', status: 'queued' }, 1);
const refreshed = await enqueueEinoMaterialIndex({ DB: existingQueueDb }, 'm-queued', '2026-12-08T08:00:00Z');
assert.equal(refreshed.queued, true, 'existing queued item can refresh even when active queue is full');
assert.ok(existingQueueDb.operations.some((entry) => /ON CONFLICT\(material_id\)/.test(entry.sql)));

const fullQueueDb = fakeDb(null, 1);
const rejected = await enqueueEinoMaterialIndex({ DB: fullQueueDb, EINO_PDF_INDEX_QUEUE_MAX: '1' }, 'm-new');
assert.equal(rejected.queued, false);
assert.equal(rejected.reason, 'queue_full');
assert.ok(fullQueueDb.operations.some((entry) => /VALUES \(\?,\?,'failed'/.test(entry.sql)), 'queue overflow should remain visible to admins');

const processingDb = fakeDb({ materialId: 'm-processing', status: 'processing' }, 1);
const busy = await enqueueEinoMaterialIndex({ DB: processingDb }, 'm-processing', null, { allowProcessingRefresh: false });
assert.equal(busy.reason, 'already_processing');
assert.equal(processingDb.operations.length, 0);

const usage = await getEinoPdfIndexDailyUsage({ DB: fakeDb(null, 0) }, '2026-12-08');
assert.equal(usage.pagesProcessed, 11);
assert.equal(usage.documentsProcessed, 2);

// Static contract checks keep page-only analysis fail-closed and API citations wired.
const einoSource = read('services/api/src/eino.js');
const adminSource = read('services/api/src/admin.js');
const indexSource = read('services/api/src/index.js');
const viewerSource = read('apps/student/lib/features/materials/pdf_material_viewer.dart');
const migration = read('services/api/migrations/0042_eino_pdf_page_indexing.sql');
const repositorySource = read('apps/student/lib/data/repositories/eino_repository.dart');
assert.match(migration, /ADD COLUMN page_number INTEGER/);
assert.match(migration, /CREATE TABLE IF NOT EXISTS eino_pdf_index_daily_usage/);
assert.match(migration, /ADD COLUMN pages_estimated INTEGER/);
assert.match(einoSource, /page_number AS pageNumber/);
assert.match(einoSource, /pageNumber != null\s*\? \(pageText \|\| ''\)/);
assert.match(einoSource, /sources:academicSources/);
assert.match(adminSource, /export async function adminEinoIndexQueue/);
assert.match(adminSource, /canManageIndexing: \['super_admin', 'academic_manager'\]/);
assert.match(indexSource, /path === '\/admin\/eino\/index-queue'/);
assert.match(viewerSource, /pageNumber: _currentPage/);
assert.match(repositorySource, /'pageNumber': '\$pageNumber'/);

console.log('Eino PDF indexing checks passed: page metadata, bounded queue, daily usage, page-scoped OCR and student citations.');
