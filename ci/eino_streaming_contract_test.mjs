import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { routeTextStream, resetProviderCircuitState } from '../services/api/src/providers/router.js';
import { createEinoVisibleTextFilter } from '../services/api/src/eino.js';

const originalFetch = globalThis.fetch;
const encoder = new TextEncoder();
function sseResponse(parts) {
  return new Response(new ReadableStream({ start(controller) { for (const part of parts) controller.enqueue(encoder.encode(part)); controller.close(); } }), { status: 200, headers: { 'content-type': 'text/event-stream; charset=utf-8' } });
}
function delta(text) { return `data: ${JSON.stringify({ choices: [{ delta: { content: text } }] })}\n\n`; }
try {
  resetProviderCircuitState();
  let groqCalls = 0;
  globalThis.fetch = async (url, init) => {
    assert.equal(JSON.parse(init.body).stream, true);
    if (String(url).includes('api.groq.com')) { groqCalls += 1; return sseResponse([delta('Hello '), delta('Union'), 'data: [DONE]\n\n']); }
    throw new Error(`Unexpected provider URL: ${url}`);
  };
  const result = await routeTextStream({
    AI: { async run() { throw Object.assign(new Error('temporary Cloudflare outage'), { status: 503 }); } },
    GROQ_API_KEY: 'test-groq-key', EINO_GROQ_ZDR_CONFIRMED: 'true', EINO_GROQ_BASE_URL: 'https://api.groq.com/openai/v1',
  }, { messages: [{ role: 'user', content: 'stream test' }], temperature: 0.2, maxTokens: 32 });
  assert.equal(result.provider, 'groq');
  assert.equal(result.reliability.fallback, true);
  const received = []; for await (const part of result.chunks) received.push(part);
  assert.deepEqual(received, ['Hello ', 'Union']);
  assert.equal(groqCalls, 1);

  // Cloudflare's native Workers AI stream may use `{ response: ... }` SSE records.
  resetProviderCircuitState();
  const cloudflareStream = new ReadableStream({ start(controller) {
    controller.enqueue(encoder.encode('data: {\"response\":\"Cloudflare \"}\n\n'));
    controller.enqueue(encoder.encode('data: {\"response\":\"native stream\"}\n\n'));
    controller.enqueue(encoder.encode('data: [DONE]\n\n')); controller.close();
  } });
  const cloudflareResult = await routeTextStream({ AI: { async run() { return cloudflareStream; } } }, {
    messages: [{ role: 'user', content: 'native stream test' }],
  });
  assert.equal(cloudflareResult.provider, 'cloudflare');
  const cloudflareParts = []; for await (const part of cloudflareResult.chunks) cloudflareParts.push(part);
  assert.deepEqual(cloudflareParts, ['Cloudflare ', 'native stream']);

  // OpenRouter receives privacy filters even in streaming mode.
  resetProviderCircuitState();
  let openRouterBody;
  globalThis.fetch = async (_url, init) => { openRouterBody = JSON.parse(init.body); return sseResponse([delta('Public stream'), 'data: [DONE]\n\n']); };
  const publicStream = await routeTextStream({ OPENROUTER_API_KEY: 'or-key', EINO_OPENROUTER_FREE_ONLY: 'true' }, {
    dataClassification: 'public', messages: [{ role: 'user', content: 'public only' }],
  });
  assert.equal(publicStream.provider, 'openrouter');
  assert.deepEqual(openRouterBody.provider, { data_collection: 'deny', zdr: true });
  const publicParts = []; for await (const part of publicStream.chunks) publicParts.push(part);
  assert.deepEqual(publicParts, ['Public stream']);

  // Failed private routes retain sanitized diagnostics and never fall through
  // to providers that are not approved for private student content.
  resetProviderCircuitState();
  let privateFailure;
  try {
    await routeTextStream({
      AI: { async run() { throw Object.assign(new Error('model unavailable'), { status: 404, code: 'MODEL_NOT_FOUND' }); } },
      FREE_AI_BASE_URL: 'https://free.example/v1', FREE_AI_API_KEY: 'free-key',
      OPENROUTER_API_KEY: 'or-key', EINO_OPENROUTER_FREE_ONLY: 'true',
    }, { dataClassification: 'private', messages: [{ role: 'user', content: 'private routing test' }] });
  } catch (error) { privateFailure = error; }
  assert.ok(privateFailure, 'private request should fail when its approved provider fails');
  assert.deepEqual(privateFailure.routing.candidates, [
    'cloudflare:@cf/zai-org/glm-4.7-flash',
    'cloudflare:@cf/google/gemma-4-26b-a4b-it',
  ]);
  assert.equal(privateFailure.routing.failures[0].provider, 'cloudflare');
  assert.equal(privateFailure.routing.failures[0].status, 404);
  assert.equal(privateFailure.routing.failures.length, 2, 'private failure should try the second approved Cloudflare model');

  // A deterministic 5007 model lookup failure must not retry the same model;
  // it should immediately try the configured Cloudflare fallback model.
  resetProviderCircuitState();
  const modelAttempts = [];
  const fallbackStream = new ReadableStream({ start(controller) {
    controller.enqueue(encoder.encode('data: {\"response\":\"Fallback model works\"}\n\n'));
    controller.enqueue(encoder.encode('data: [DONE]\n\n'));
    controller.close();
  } });
  const fallbackResult = await routeTextStream({ AI: { async run(model) {
    modelAttempts.push(model);
    if (model === '@cf/zai-org/glm-4.7-flash') throw new Error('5007: No such model undefined or task');
    return fallbackStream;
  } } }, { model: undefined, messages: [{ role: 'user', content: 'private fallback test' }] });
  assert.equal(fallbackResult.model, '@cf/google/gemma-4-26b-a4b-it');
  assert.deepEqual(modelAttempts, ['@cf/zai-org/glm-4.7-flash', '@cf/google/gemma-4-26b-a4b-it']);
  const fallbackParts = []; for await (const part of fallbackResult.chunks) fallbackParts.push(part);
  assert.deepEqual(fallbackParts, ['Fallback model works']);

  // A user-cancelled request must not start a provider attempt or fall back
  // to another provider, which would waste quota after the client has left.
  resetProviderCircuitState();
  const cancelledController = new AbortController();
  cancelledController.abort();
  let cancelledProviderCalls = 0;
  await assert.rejects(() => routeTextStream({ AI: { async run() { cancelledProviderCalls += 1; throw new Error('must not run'); } } }, {
    signal: cancelledController.signal,
    messages: [{ role: 'user', content: 'cancelled stream' }],
  }), (error) => error?.name === 'AbortError');
  assert.equal(cancelledProviderCalls, 0, 'pre-cancelled request must not contact providers');

  // The handler leaves model selection unset and explicitly marks student chat private.
  const einoSource = readFileSync(new URL('../services/api/src/eino.js', import.meta.url), 'utf8');
  assert.match(einoSource, /routeTextStream\(ctx\.env,\s*\{\s*model:\s*requestedModel\s*\|\|\s*undefined,\s*dataClassification:\s*'private'/s);

  const visible = [];
  const filter = createEinoVisibleTextFilter((value) => visible.push(value));
  for (const token of ['Answer ', 'before <EINO_', 'ACTIONS>{"actions":[]}', '</EINO_ACTIONS> hidden']) filter.push(token);
  filter.finish();
  assert.equal(visible.join(''), 'Answer before ');
  const plainVisible = [];
  const plainFilter = createEinoVisibleTextFilter((value) => plainVisible.push(value));
  plainFilter.push('Plain response'); plainFilter.finish();
  assert.equal(plainVisible.join(''), 'Plain response');
  console.log('Eino streaming provider contract passed: Cloudflare fallback, cancellation-aware routing, OpenRouter privacy, private chat classification, action filtering.');
} finally { globalThis.fetch = originalFetch; resetProviderCircuitState(); }
