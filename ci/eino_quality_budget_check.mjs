import assert from 'node:assert/strict';
import { EINO_STUDENT_DAILY_LIMIT_DEFAULT, EINO_GUEST_DAILY_LIMIT_DEFAULT, EINO_GLOBAL_DAILY_LIMIT_DEFAULT } from '../services/api/src/core.js';
import {
  normalizeEinoSearchText, expandEinoSearchTerm, rankEinoMemories,
  calculateEinoWorkUnits, calculateEinoUserUnits, calculateEinoResponseTokenBudget, compactEinoContext, estimateBase64PayloadBytes, getEinoCapabilityBudgetConfig, consumeEinoCapabilityBudget, consumeEinoQuota, refundEinoQuota, retrieveStudentMaterialChunks,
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
assert.equal(EINO_STUDENT_DAILY_LIMIT_DEFAULT, 150, 'student daily quota defaults to 150 units');
assert.equal(EINO_GUEST_DAILY_LIMIT_DEFAULT, 20, 'guest daily quota defaults to 20 units');
assert.equal(EINO_GLOBAL_DAILY_LIMIT_DEFAULT, 150000, 'global daily fairness ceiling defaults to 150,000 units');
assert.equal(calculateEinoUserUnits('search', 'قانون أوم'), 0, 'search must not consume user units');
assert.equal(calculateEinoUserUnits('academic_search', 'المواد المتاحة'), 0, 'academic retrieval must be free in user units');
assert.equal(calculateEinoUserUnits('text', { message: 'مرحبا', context: '' }), 1, 'short chat should cost one unit');
assert.equal(calculateEinoUserUnits('text', { message: 'x'.repeat(4000), context: 'y'.repeat(10000) }), 2, 'longer context should scale automatically');
assert.equal(calculateEinoUserUnits('text', { message: 'x'.repeat(4000), context: 'y'.repeat(2000) }), 1, 'normal chat context remains one unit');
assert.equal(calculateEinoUserUnits('text', { message: 'اشرح بالتفصيل خطوة بخطوة', context: '' }), 2, 'complex requests receive an automatic complexity increment');
assert.equal(calculateEinoUserUnits('voice', 0), 1, 'a full voice turn should cost one unit');
assert.equal(calculateEinoUserUnits('stt', 20 * 1024 * 1024), 0, 'STT is a free sub-step of the single charged voice turn');
assert.equal(calculateEinoUserUnits('tts', 6000), 0, 'TTS is a free sub-step of the single charged voice turn');
assert.equal(calculateEinoUserUnits('vision', 1), 2, 'image analysis costs two units');
assert.equal(calculateEinoUserUnits('file_analysis', 20 * 1024 * 1024), 5, 'large file analysis scales automatically');
assert.equal(calculateEinoResponseTokenBudget('مرحبا'), 650, 'short replies use a compact output budget');
assert.equal(calculateEinoResponseTokenBudget('اشرح بالتفصيل خطوة بخطوة'), 1400, 'detailed requests retain a larger output budget');
assert.equal(compactEinoContext('a\r\n\r\n\r\nb\t\n'), 'a\n\nb', 'context compaction removes redundant whitespace only');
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

class QuotaDb {
  constructor() { this.rows = new Map(); }
  prepare(sql) {
    return { bind: (...args) => ({
      run: async () => {
        if (sql.includes('INSERT INTO eino_quota_usage')) {
          const [, bucketType, scopeKey, startedAt, amount, limit] = args;
          const key = `${bucketType}|${scopeKey}|${startedAt}`;
          const previous = this.rows.get(key) || 0;
          if (previous + amount > limit) return { meta: { changes: 0 } };
          this.rows.set(key, previous + amount);
          return { meta: { changes: 1 } };
        }
        if (sql.includes('UPDATE eino_quota_usage')) {
          const [amount, bucketType, scopeKey, startedAt] = args;
          const key = `${bucketType}|${scopeKey}|${startedAt}`;
          this.rows.set(key, Math.max(0, (this.rows.get(key) || 0) - amount));
          return { meta: { changes: 1 } };
        }
        throw new Error(`Unexpected quota SQL: ${sql}`);
      },
      first: async () => {
        const [bucketType, scopeKey, startedAt] = args;
        return { request_count: this.rows.get(`${bucketType}|${scopeKey}|${startedAt}`) || 0 };
      },
    }) };
  }
}
const quotaDb = new QuotaDb();
const quotaCtx = { env: { DB: quotaDb, EINO_STUDENT_DAILY_LIMIT: '150', EINO_GUEST_DAILY_LIMIT: '20', EINO_GLOBAL_DAILY_LIMIT: '150000' } };
const quotaReservation = await consumeEinoQuota(quotaCtx, 'student:quota-test', 2);
assert.equal(quotaReservation.allowed, true);
assert.equal(quotaReservation.units, 2);
assert.equal(await refundEinoQuota(quotaCtx, quotaReservation.reservation), true, 'server failure should refund the reserved units');
assert.equal(await refundEinoQuota(quotaCtx, quotaReservation.reservation), false, 'a reservation must not be refunded twice');
const refundedUnitBuckets = [...quotaDb.rows.entries()].filter(([key]) => !key.startsWith('request_window|')).reduce((sum, [, value]) => sum + value, 0);
assert.equal(refundedUnitBuckets, 0, 'daily and burst unit counters should be restored after refund');
assert.equal([...quotaDb.rows.entries()].find(([key]) => key.startsWith('request_window|'))?.[1], 1, 'failed provider calls still count toward anti-abuse request rate protection');
const burstDb = new QuotaDb();
const burstCtx = { env: { DB: burstDb, EINO_STUDENT_DAILY_LIMIT: '150', EINO_GLOBAL_DAILY_LIMIT: '150000' } };
assert.equal((await consumeEinoQuota(burstCtx, 'student:burst-test', 20)).allowed, true);
const burstDenied = await consumeEinoQuota(burstCtx, 'student:burst-test', 1);
assert.equal(burstDenied.allowed, false);
assert.equal(burstDenied.scope, 'window', 'the 10-minute cap is measured in units, not request count');
const dailyDb = new QuotaDb();
const dailyCtx = { env: { DB: dailyDb, EINO_STUDENT_DAILY_LIMIT: '10', EINO_GLOBAL_DAILY_LIMIT: '150000' } };
assert.equal((await consumeEinoQuota(dailyCtx, 'student:daily-test', 10)).allowed, true);
const dailyDenied = await consumeEinoQuota(dailyCtx, 'student:daily-test', 1);
assert.equal(dailyDenied.allowed, false);
assert.equal(dailyDenied.scope, 'daily', 'the configured daily limit is enforced as weighted units');
const freeStepDb = new QuotaDb();
const freeStepCtx = { env: { DB: freeStepDb, EINO_STUDENT_DAILY_LIMIT: '150', EINO_GLOBAL_DAILY_LIMIT: '150000' } };
for (let index = 0; index < 20; index += 1) assert.equal((await consumeEinoQuota(freeStepCtx, 'student:free-step', 0)).allowed, true);
const freeStepLimited = await consumeEinoQuota(freeStepCtx, 'student:free-step', 0);
assert.equal(freeStepLimited.allowed, false, 'zero-unit operations still obey request-rate protection');
assert.equal(freeStepLimited.scope, 'window');

console.log('Eino quality and capability budget checks passed.');
