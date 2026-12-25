import assert from 'node:assert/strict';
import { classifyEinoTask, getRoutesForCapability } from '../services/api/src/providers/registry.js';
import { routeText, routeTextStream, resetProviderCircuitState } from '../services/api/src/providers/router.js';

const originalFetch = globalThis.fetch;
const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });

try {
  assert.equal(classifyEinoTask([{ role: 'user', content: 'احسب مشتقة الدالة x^2' }]), 'math');
  assert.equal(classifyEinoTask([{ role: 'user', content: 'Fix this Flutter bug in Dart' }]), 'coding');
  assert.equal(classifyEinoTask([{ role: 'user', content: 'مرحبا، كيف حالك؟' }]), 'general');

  const specialistEnv = {
    GROQ_API_KEY: 'groq-key',
    MISTRAL_API_KEY: 'mistral-key',
    EINO_GROQ_MATH_MODEL: 'qwen/qwen3.8-27b',
  };
  const mathRoutes = getRoutesForCapability(specialistEnv, 'text', { task: 'math' });
  assert.equal(mathRoutes[0].model, 'qwen/qwen3.8-27b', 'configured math specialist should be first');
  assert.equal(mathRoutes[0].task, 'math');
  assert.ok(!getRoutesForCapability(specialistEnv, 'text', { task: 'coding' }).some((route) => route.task === 'math'));
  assert.ok(!getRoutesForCapability(specialistEnv, 'text').some((route) => route.task), 'specialist routes must not activate for general requests');
  resetProviderCircuitState();
  let specialistRequestModel = '';
  globalThis.fetch = async (url, init) => {
    specialistRequestModel = JSON.parse(init.body).model;
    return json({ choices: [{ message: { content: 'math specialist answer' } }] });
  };
  const specialistResult = await routeText(specialistEnv, { messages: [{ role: 'user', content: 'احسب مشتقة الدالة x^2' }] });
  assert.equal(specialistResult.provider, 'groq');
  assert.equal(specialistRequestModel, 'qwen/qwen3.8-27b', 'math requests should use the configured specialist model');

  // A provider-specific billing/auth failure must fail over; a malformed
  // client request (400) must still stop without cascading.
  resetProviderCircuitState();
  const calls = [];
  globalThis.fetch = async (url, init) => {
    calls.push({ url: String(url), body: JSON.parse(init.body) });
    if (String(url).includes('mistral.test')) return json({ error: 'payment required' }, 402);
    if (String(url).includes('groq.test')) return json({ choices: [{ message: { content: 'fallback answer' } }] });
    throw new Error(`Unexpected URL ${url}`);
  };
  const fallback = await routeText({
    MISTRAL_API_KEY: 'mistral-key', GROQ_API_KEY: 'groq-key',
    MISTRAL_BASE_URL: 'https://mistral.test', GROQ_BASE_URL: 'https://groq.test',
  }, { messages: [{ role: 'user', content: 'Explain a general topic' }] });
  assert.equal(fallback.provider, 'groq');
  assert.equal(calls.length, 2);

  resetProviderCircuitState();
  calls.length = 0;
  globalThis.fetch = async (url, init) => {
    calls.push(String(url));
    return json({ error: 'bad request' }, 400);
  };
  await assert.rejects(() => routeText({
    MISTRAL_API_KEY: 'mistral-key', GROQ_API_KEY: 'groq-key',
    MISTRAL_BASE_URL: 'https://mistral.test', GROQ_BASE_URL: 'https://groq.test',
  }, { messages: [{ role: 'user', content: 'bad input' }] }), /mistral request failed/);
  assert.equal(calls.length, 1, '400 validation errors must not fan out to other providers');

  // Gemini Free tier is deliberately unavailable to private/default requests.
  const geminiEnv = { MISTRAL_API_KEY: 'm', GROQ_API_KEY: 'g', GEMINI_API_KEY: 'gem', EINO_GEMINI_FREE_TIER_ONLY: 'true' };
  assert.ok(!getRoutesForCapability(geminiEnv, 'text').some((route) => route.provider === 'gemini'));
  assert.ok(getRoutesForCapability(geminiEnv, 'text', { dataClassification: 'public' }).some((route) => route.provider === 'gemini'));
  assert.ok(!getRoutesForCapability({ ...geminiEnv, EINO_GEMINI_FREE_TIER_ONLY: 'false' }, 'text', { dataClassification: 'public' }).some((route) => route.provider === 'gemini'));

  resetProviderCircuitState();
  const publicCalls = [];
  globalThis.fetch = async (url, init) => {
    const target = String(url); publicCalls.push(target);
    if (target.includes('mistral.test') || target.includes('groq.test')) return json({ error: 'not entitled' }, 402);
    if (target.includes('generativelanguage.googleapis.com')) {
      assert.match(init.headers.authorization, /^Bearer /);
      return json({ choices: [{ message: { content: 'public-safe answer' } }], model: 'gemini-3.8-flash' });
    }
    throw new Error(`Unexpected URL ${target}`);
  };
  const publicResult = await routeText({
    ...geminiEnv, MISTRAL_BASE_URL: 'https://mistral.test', GROQ_BASE_URL: 'https://groq.test',
  }, { dataClassification: 'public', messages: [{ role: 'user', content: 'Summarize a public fact' }] });
  assert.equal(publicResult.provider, 'gemini');
  assert.equal(publicResult.answer, 'public-safe answer');
  assert.equal(publicCalls.length, 3);

  // A configured provider budget is enforced atomically before network I/O.
  resetProviderCircuitState();
  let budgetSql = '';
  const budgetDb = { prepare(sql) { budgetSql = sql; return { bind(...args) { return { first: async () => {
    assert.equal(args[1], 'mistral');
    assert.equal(args[3], 0);
    assert.equal(args[4], 0);
    return null;
  } }; } }; } };
  const budgetCalls = [];
  globalThis.fetch = async (url, init) => {
    budgetCalls.push(String(url));
    return json({ choices: [{ message: { content: 'groq after budget' } }] });
  };
  const budgetResult = await routeText({
    DB: budgetDb, MISTRAL_API_KEY: 'm', GROQ_API_KEY: 'g',
    MISTRAL_BASE_URL: 'https://mistral.test', GROQ_BASE_URL: 'https://groq.test',
    EINO_PROVIDER_MISTRAL_DAILY_REQUEST_LIMIT: '0',
  }, { messages: [{ role: 'user', content: 'hello' }] });
  assert.match(budgetSql, /SELECT \?, \?, \?, 1, CURRENT_TIMESTAMP WHERE \? > 0/);
  assert.match(budgetSql, /ON CONFLICT\(bucket_day, provider, capability\)/);
  assert.equal(budgetResult.provider, 'groq');
  assert.equal(budgetCalls.length, 1, 'provider budget exhaustion must prevent upstream calls');

  console.log('Eino orchestrator tests passed: task routing, fallback, privacy gate, provider budget.');
} finally {
  globalThis.fetch = originalFetch;
  resetProviderCircuitState();
}
