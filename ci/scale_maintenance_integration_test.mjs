import assert from 'node:assert/strict';
import { cleanupOperationalData } from '../services/api/src/maintenance.js';
import { processPendingEinoMaterialIndexes } from '../services/api/src/eino.js';
import { recordUsageEvent } from '../services/api/src/analytics.js';

// Cleanup must be bounded and must not target user content or audit history.
const cleanupCalls = [];
const cleanupEnv = {
  DB: {
    prepare(sql) {
      const call = { sql, bindings: [] };
      cleanupCalls.push(call);
      return {
        bind(...values) { call.bindings = values; return this; },
      };
    },
    async batch(statements) {
      assert.equal(statements.length, 10);
      return statements.map((_, index) => ({ meta: { changes: index === 0 ? 2 : 0 } }));
    },
  },
};
const cleanup = await cleanupOperationalData(cleanupEnv);
assert.equal(cleanup.tablesProcessed, 10);
assert.equal(cleanup.deletedRows, 2);
assert.ok(cleanupCalls.every(call => call.bindings[0] === 500));
const cleanupSql = cleanupCalls.map(call => call.sql).join('\n');
for (const table of ['sessions','auth_rate_limits','usage_events','usage_sessions','eino_usage','eino_quota_usage','eino_telemetry','eino_provider_telemetry','eino_pdf_index_daily_usage','eino_generation_jobs']) {
  assert.match(cleanupSql, new RegExp(`DELETE FROM ${table}\\b`));
}
for (const protectedTable of ['students','materials','material_progress','audit_logs','auth_audit_events','public_chat_messages','eino_messages']) {
  assert.doesNotMatch(cleanupSql, new RegExp(`DELETE FROM ${protectedTable}\\b`));
}

// Empty Eino queue should cost one indexed existence read, not quota + recovery + queue reads.
const queueQueries = [];
const queueEnv = { DB: { prepare(sql) {
  queueQueries.push(sql);
  return { async first() { return null; } };
} } };
const queueResult = await processPendingEinoMaterialIndexes(queueEnv, 1);
assert.equal(queueResult.reason, 'queue_empty');
assert.equal(queueQueries.length, 1);
assert.match(queueQueries[0], /status IN \('queued','processing'\)/);

// A screen_view should no longer update usage_sessions: one fewer D1 write.
async function analyticsCalls(eventName, rateState = { count: 0, max: 1000 }) {
  const calls = [];
  const env = { DB: { prepare(sql) {
    const call = { sql, bindings: [] };
    calls.push(call);
    return {
      bind(...values) { call.bindings = values; return this; },
      async first() {
        if (/INSERT INTO usage_events/.test(sql)) {
          rateState.count += 1;
          return rateState.count <= rateState.max ? { id: `event-${rateState.count}` } : null;
        }
        return null;
      },
      async run() { return { success: true }; },
    };
  } } };
  const body = { sessionId: '0123456789abcdef0123456789abcdef', platform: 'app', eventName, section: 'home', appVersion: '2.1.0' };
  const request = new Request('https://api.example.test/api/v1/usage/events', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
  const response = await recordUsageEvent({ env, request, url: new URL(request.url), requestId: 'analytics-scale-test', cors: {} });
  return { calls, status: response.status };
}
const startResult = await analyticsCalls('session_start');
const viewResult = await analyticsCalls('screen_view');
assert.equal(startResult.status, 200);
assert.equal(viewResult.status, 200);
assert.equal(startResult.calls.length, 2); // conditional event insert + session upsert
assert.equal(viewResult.calls.length, 1); // conditional event insert only
assert.ok(startResult.calls.some(call => /INSERT INTO usage_events[\s\S]*RETURNING id/.test(call.sql)));
assert.ok(!viewResult.calls.some(call => /INSERT INTO usage_sessions/.test(call.sql)));

// The atomic INSERT guard must stop accepting events after the 60/minute cap.
let accepted = 0;
const rateState = { count: 0, max: 60 };
for (let i = 0; i < 61; i += 1) {
  const result = await analyticsCalls('screen_view', rateState);
  if (result.status === 200) accepted += 1;
  else assert.equal(result.status, 429);
}
assert.equal(accepted, 60);

console.log('Scale maintenance integration test passed: bounded retention, protected records, idle queue short-circuit and reduced analytics writes.');
