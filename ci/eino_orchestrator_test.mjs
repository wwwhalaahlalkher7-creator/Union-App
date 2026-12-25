import assert from 'node:assert/strict';
import { classifyEinoTask, getRoutesForCapability } from '../services/api/src/providers/registry.js';
import { routeText, resetProviderCircuitState } from '../services/api/src/providers/router.js';

const originalFetch = globalThis.fetch;
const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });
try {
  assert.equal(classifyEinoTask([{ role: 'user', content: 'احسب مشتقة الدالة x^2' }]), 'math');
  assert.equal(classifyEinoTask([{ role: 'user', content: 'Fix this Flutter bug in Dart' }]), 'coding');
  assert.equal(classifyEinoTask([{ role: 'user', content: 'مرحبا، كيف حالك؟' }]), 'general');

  const specialistEnv = { GROQ_API_KEY: 'groq-key', EINO_GROQ_ZDR_CONFIRMED: 'true', EINO_GROQ_MATH_MODEL: 'qwen/qwen3.8-27b' };
  const mathRoutes = getRoutesForCapability(specialistEnv, 'text', { task: 'math' });
  assert.equal(mathRoutes[0].model, 'qwen/qwen3.8-27b');
  assert.ok(!getRoutesForCapability(specialistEnv, 'text', { task: 'coding' }).some((route) => route.task === 'math'));
  resetProviderCircuitState();
  let specialistRequestModel = '';
  globalThis.fetch = async (_url, init) => { specialistRequestModel = JSON.parse(init.body).model; return json({ choices: [{ message: { content: 'math answer' } }] }); };
  const specialistResult = await routeText(specialistEnv, { messages: [{ role: 'user', content: 'احسب مشتقة الدالة x^2' }] });
  assert.equal(specialistResult.provider, 'groq');
  assert.equal(specialistRequestModel, 'qwen/qwen3.8-27b');

  // Cloudflare Workers AI is preferred for private student conversations.
  resetProviderCircuitState();
  let privateCloudflareModel = '';
  const privateEnv = { AI: { async run(model) { privateCloudflareModel = model; return { response: 'private safe answer' }; } }, GROQ_API_KEY: 'groq-key' };
  // The real Eino handler explicitly passes model: undefined when auto-routing.
  // That value must never overwrite the model selected by the provider registry.
  const privateResult = await routeText(privateEnv, { model: undefined, messages: [{ role: 'user', content: 'private conversation' }] });
  assert.equal(privateResult.provider, 'cloudflare');
  assert.equal(privateCloudflareModel, '@cf/zai-org/glm-4.7-flash');

  // Groq is internal-only until its account-level ZDR has been explicitly confirmed.
  assert.ok(!getRoutesForCapability({ GROQ_API_KEY: 'g' }, 'text').some((r) => r.provider === 'groq'));
  assert.ok(getRoutesForCapability({ GROQ_API_KEY: 'g' }, 'text', { dataClassification: 'internal' }).some((r) => r.provider === 'groq'));
  assert.ok(getRoutesForCapability({ GROQ_API_KEY: 'g', EINO_GROQ_ZDR_CONFIRMED: 'true' }, 'text').some((r) => r.provider === 'groq'));

  // Missing classification is private. Free.ai, Gemini, and OpenRouter must not leak into it.
  const publicOnly = { OPENROUTER_API_KEY: 'or-key', EINO_OPENROUTER_FREE_ONLY: 'true', GEMINI_API_KEY: 'gem-key', EINO_GEMINI_FREE_TIER_ONLY: 'true', FREE_AI_API_KEY: 'free', FREE_AI_BASE_URL: 'https://free.test' };
  assert.deepEqual(getRoutesForCapability(publicOnly, 'text'), []);
  assert.ok(getRoutesForCapability(publicOnly, 'text', { dataClassification: 'public' }).some((r) => r.provider === 'openrouter'));
  assert.ok(getRoutesForCapability(publicOnly, 'text', { dataClassification: 'public' }).some((r) => r.provider === 'gemini'));
  assert.ok(!getRoutesForCapability(publicOnly, 'text', { dataClassification: 'private' }).some((r) => ['openrouter','gemini','free.ai'].includes(r.provider)));
  assert.ok(!getRoutesForCapability({ ...publicOnly, EINO_OPENROUTER_FREE_ONLY: 'false' }, 'text', { dataClassification: 'public' }).some((r) => r.provider === 'openrouter'));

  // OpenRouter free router must enforce ZDR and no-data-collection preferences.
  resetProviderCircuitState();
  let openRouterBody;
  globalThis.fetch = async (url, init) => { assert.match(String(url), /openrouter\.ai\/api\/v1\/chat\/completions/); openRouterBody = JSON.parse(init.body); return json({ choices: [{ message: { content: 'public-safe answer' } }] }); };
  const openRouterResult = await routeText({ OPENROUTER_API_KEY: 'or-key', EINO_OPENROUTER_FREE_ONLY: 'true' }, { dataClassification: 'public', messages: [{ role: 'user', content: 'public fact' }] });
  assert.equal(openRouterResult.provider, 'openrouter');
  assert.equal(openRouterBody.model, 'openrouter/free');
  assert.deepEqual(openRouterBody.provider, { data_collection: 'deny', zdr: true });

  // Budget exhaustion is enforced before the provider is called.
  resetProviderCircuitState();
  let budgetProvider = '';
  const budgetDb = { prepare() { return { bind(...args) { return { first: async () => { budgetProvider = args[1]; return null; } }; } }; } };
  let networkCalls = 0;
  globalThis.fetch = async () => { networkCalls += 1; return json({ choices: [{ message: { content: 'fallback' } }] }); };
  const budgetResult = await routeText({ DB: budgetDb, AI: { async run() { throw new Error('should not be called after exhausted budget'); } }, GROQ_API_KEY: 'g', EINO_GROQ_ZDR_CONFIRMED: 'true', EINO_PROVIDER_CLOUDFLARE_DAILY_REQUEST_LIMIT: '0' }, { messages: [{ role: 'user', content: 'hello' }] });
  assert.equal(budgetProvider, 'cloudflare');
  assert.equal(budgetResult.provider, 'groq');
  assert.equal(networkCalls, 1);
  console.log('Eino orchestrator tests passed: task routing, Cloudflare priority, public-only privacy gates, OpenRouter ZDR, provider budgets.');
} finally { globalThis.fetch = originalFetch; resetProviderCircuitState(); }
