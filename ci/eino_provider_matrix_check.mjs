import assert from 'node:assert/strict';
import { routeText, routeVision, routeOcr, routeStt, routeTts, resetProviderCircuitState } from '../services/api/src/providers/router.js';
import { getRoutesForCapability } from '../services/api/src/providers/registry.js';

const env = {
  AI: { async run(model, input) { return { response: `ok-cloudflare-${model}`, model }; } },
  GROQ_API_KEY: 'test-groq', EINO_GROQ_ZDR_CONFIRMED: 'true', FREE_AI_API_KEY: 'test-free', FREE_AI_BASE_URL: 'https://free.test',
  GROQ_BASE_URL: 'https://groq.test', OPENROUTER_API_KEY: 'test-openrouter',
  EINO_OPENROUTER_FREE_ONLY: 'true',
};
let calls = [];
let failProvider = null;
function json(body, status = 200, headers = {}) { return new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json', ...headers } }); }
globalThis.fetch = async (url, options = {}) => {
  const target = String(url); const body = options.body && typeof options.body === 'string' ? JSON.parse(options.body) : {};
  calls.push({ url: target, body });
  const provider = target.includes('groq.test') ? 'groq' : target.includes('openrouter.ai') ? 'openrouter' : 'free.ai';
  if (provider === failProvider) return json({ error: 'forced failure' }, 503);
  if (target.includes('/chat/completions')) return json({ choices: [{ message: { content: `ok-${provider}` } }], model: body.model });
  if (target.includes('/image/describe/')) return json({ description: 'vision-free' });
  if (target.includes('/ocr/')) return json({ text: 'ocr-free' });
  if (target.includes('/stt/')) return json({ text: 'stt-free' });
  if (target.includes('/tts/')) return json({ audio_url: 'https://audio.test/x' });
  if (target.includes('/audio/transcriptions')) return json({ text: 'stt-groq' });
  if (target.includes('/audio/speech')) return new Response(new Uint8Array([1,2,3]), { headers: { 'content-type': 'audio/wav' } });
  return json({ ok: true });
};

resetProviderCircuitState();
let result = await routeText(env, { messages: [{ role: 'user', content: 'hello' }] });
assert.equal(result.provider, 'cloudflare');
assert.match(result.answer, /ok-cloudflare/);
console.log('PASS private text: Cloudflare Workers AI first');

resetProviderCircuitState();
const fallbackEnv = { ...env, AI: { async run() { throw Object.assign(new Error('unavailable'), { status: 503 }); } } };
result = await routeText(fallbackEnv, { messages: [{ role: 'user', content: 'hello' }] });
assert.equal(result.provider, 'groq');
console.log('PASS private text fallback: Cloudflare -> Groq');

resetProviderCircuitState();
result = await routeText(env, { dataClassification: 'public', messages: [{ role: 'user', content: 'public fact' }] });
assert.equal(result.provider, 'cloudflare');
assert.ok(getRoutesForCapability(env, 'text', { dataClassification: 'public' }).some((route) => route.provider === 'openrouter'));
const openRouterRoutes = getRoutesForCapability(env, 'text', { dataClassification: 'public' }).filter((route) => route.provider === 'openrouter');
assert.equal(openRouterRoutes[0].model, 'openrouter/free');
console.log('PASS public routing: OpenRouter free model is eligible only for public data');

resetProviderCircuitState();
calls = [];
result = await routeText({ ...env, AI: null, GROQ_API_KEY: '', FREE_AI_API_KEY: '', OPENROUTER_API_KEY: 'test-openrouter' }, {
  dataClassification: 'public', messages: [{ role: 'user', content: 'public-only route' }],
});
assert.equal(result.provider, 'openrouter');
assert.deepEqual(calls[0].body.provider, { data_collection: 'deny', zdr: true });
assert.equal(calls[0].body.model, 'openrouter/free');
console.log('PASS OpenRouter: free router plus strict provider privacy filters');

resetProviderCircuitState();
assert.ok(!getRoutesForCapability(env, 'text').some((route) => route.provider === 'openrouter'));
assert.ok(!getRoutesForCapability(env, 'text').some((route) => route.provider === 'gemini'));
assert.ok(!getRoutesForCapability(env, 'text').some((route) => route.provider === 'free.ai'));
console.log('PASS privacy: risky/external-relay providers excluded from private requests');

resetProviderCircuitState();
result = await routeVision(env, { imageDataUrl: 'data:image/png;base64,AA==', prompt: 'describe' });
assert.equal(result.provider, 'groq');
console.log('PASS vision: Groq private route');

resetProviderCircuitState();
result = await routeOcr({ ...env, dataClassification: 'internal' }, { dataClassification: 'internal', file: new Uint8Array([1]), filename: 'a.png', contentType: 'image/png' });
assert.equal(result.provider, 'free.ai');
console.log('PASS OCR: Free.ai internal-only route');

resetProviderCircuitState();
result = await routeStt(env, { file: new Uint8Array([1]), filename: 'a.mp3', contentType: 'audio/mpeg', language: 'ar' });
assert.equal(result.provider, 'groq');
console.log('PASS STT: Groq private route');

resetProviderCircuitState();
result = await routeTts(env, { text: 'مرحبا' });
assert.equal(result.provider, 'groq');
console.log('PASS TTS: Groq Arabic route');

console.log('EINO PROVIDER MATRIX PASSED');
