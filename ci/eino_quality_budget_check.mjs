import assert from 'node:assert/strict';
import {
  normalizeEinoSearchText, expandEinoSearchTerm, rankEinoMemories,
  calculateEinoWorkUnits, estimateBase64PayloadBytes, getEinoCapabilityBudgetConfig, consumeEinoCapabilityBudget, retrieveStudentMaterialChunks,
} from '../services/api/src/eino.js';

assert.equal(normalizeEinoSearchText('إلكترونيات  وَالطّاقة ١٢٣'), 'الكترونيات والطاقة 123');
assert.ok(expandEinoSearchTerm('بالجهد').includes('الجهد'));
assert.ok(expandEinoSearchTerm('المقاومات').includes('مقاومة'));
assert.ok(expandEinoSearchTerm('مدرسه').includes('مدرسة'));
assert.ok(expandEinoSearchTerm('احداثيات').includes('إحداثيات'), 'normalized Arabic terms should match common source hamza forms');
assert.ok(expandEinoSearchTerm('الكترونيات').includes('إلكترونيات'), 'initial hamza forms must be restored for FTS source matching');
assert.ok(expandEinoSearchTerm('الاجهزة').length <= 16, 'Arabic expansion must remain bounded');

const memories = [
  { id: 'recent', content: 'أحب متابعة كرة القدم', category: 'hobby', updatedAt: '2026-12-08T10:00:00Z' },
  { id: 'relevant', content: 'أدرس هندسة كهربائية وأعمل على مشروع قانون أوم', category: 'study', updatedAt: '2026-12-01T10:00:00Z' },
  { id: 'other', content: 'أفضل الدراسة في الصباح', category: 'study', updatedAt: '2026-12-02T10:00:00Z' },
];
assert.equal(rankEinoMemories(memories, 'مشروع قانون أوم')[0].id, 'relevant');
assert.equal(rankEinoMemories(memories, 'من في على هل').length, 3, 'uninformative queries keep only the bounded recent set');
assert.equal(rankEinoMemories(memories, 'محتوى لا علاقة له')[0], undefined, 'unrelated memories must not be injected');
assert.equal(rankEinoMemories(memories, 'غير مرتبط', 5, new Set(['other']))[0].id, 'other', 'semantic candidates remain eligible');

assert.equal(calculateEinoWorkUnits('tts', 201), 201);
assert.equal(calculateEinoWorkUnits('text', 4001), 2);
assert.equal(calculateEinoWorkUnits('ocr', 1024 * 1024 + 1), 2);
assert.equal(estimateBase64PayloadBytes('data:image/png;base64,AQID'), 3);
const defaults = getEinoCapabilityBudgetConfig({}, 'tts');
assert.equal(defaults.student, 2000);
assert.equal(defaults.guest, 200);
assert.equal(defaults.global, 10000);
assert.equal(getEinoCapabilityBudgetConfig({ EINO_OCR_DAILY_GLOBAL_UNITS: '12' }, 'ocr').global, 12);
assert.equal(getEinoCapabilityBudgetConfig({ EINO_TTS_DAILY_GLOBAL_UNITS: '0' }, 'tts').global, 0, 'zero must be a supported hard-disable setting');

class SearchDb {
  constructor(failFts = false) { this.calls = []; this.failFts = failFts; }
  prepare(sql) {
    this.calls.push(sql);
    return { bind: () => ({ all: async () => {
      if (this.failFts && sql.includes('eino_material_chunks_fts')) throw new Error('no such table: eino_material_chunks_fts');
      return { results: [] };
    } }) };
  }
}
const emptySearchDb = new SearchDb(false);
assert.deepEqual(await retrieveStudentMaterialChunks({ env: { DB: emptySearchDb }, requestId: 'fts-empty' }, { departmentId: 'dept-1' }, 'قانون الجهد'), []);
assert.equal(emptySearchDb.calls.length, 1, 'a valid empty FTS result must not trigger a broad LIKE fallback');
const legacySearchDb = new SearchDb(true);
assert.deepEqual(await retrieveStudentMaterialChunks({ env: { DB: legacySearchDb }, requestId: 'fts-legacy' }, { departmentId: 'dept-1' }, 'قانون الجهد'), []);
assert.equal(legacySearchDb.calls.length, 2, 'legacy databases should use LIKE only when the FTS query fails');

class FakeDb {
  constructor() { this.rows = new Map(); }
  prepare(sql) {
    return { bind: (...args) => ({
      run: async () => {
        if (!sql.includes("VALUES (?, 'capability_day'")) throw new Error(`Unexpected SQL: ${sql}`);
        const [, scope, day, units, limit] = args;
        const key = `${scope}|${day}`;
        const previous = this.rows.get(key) || 0;
        if (previous + units > limit) return { meta: { changes: 0 } };
        this.rows.set(key, previous + units);
        return { meta: { changes: 1 } };
      },
      first: async () => {
        const [scope, day] = args;
        return { request_count: this.rows.get(`${scope}|${day}`) || 0 };
      },
    }) };
  }
}
const env = {
  DB: new FakeDb(),
  EINO_TEXT_DAILY_STUDENT_UNITS: '4',
  EINO_TEXT_DAILY_GLOBAL_UNITS: '6',
  EINO_TEXT_DAILY_GUEST_UNITS: '2',
};
const ctx = { env };
const first = await consumeEinoCapabilityBudget(ctx, 'student:alpha', 'text', 3);
assert.equal(first.allowed, true);
assert.equal(first.remaining, 1);
const deniedActor = await consumeEinoCapabilityBudget(ctx, 'student:alpha', 'text', 2);
assert.equal(deniedActor.allowed, false);
assert.equal(deniedActor.scope, 'student');
const secondStudent = await consumeEinoCapabilityBudget(ctx, 'student:beta', 'text', 3);
assert.equal(secondStudent.allowed, true);
const globalDenied = await consumeEinoCapabilityBudget(ctx, 'student:gamma', 'text', 1);
assert.equal(globalDenied.allowed, false);
assert.equal(globalDenied.scope, 'global');
const disabledBudget = await consumeEinoCapabilityBudget({ env: { DB: new FakeDb(), EINO_TTS_DAILY_GLOBAL_UNITS: '0' } }, 'student:disabled', 'tts', 1);
assert.equal(disabledBudget.allowed, false, 'a zero global cap must disable paid capability use');
assert.equal(disabledBudget.scope, 'global');
console.log('Eino quality and capability budget checks passed.');
