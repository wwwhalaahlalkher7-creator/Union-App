import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { routeTextStream, resetProviderCircuitState } from '../services/api/src/providers/router.js';
import { createEinoVisibleTextFilter } from '../services/api/src/eino.js';

const originalFetch = globalThis.fetch;
const encoder = new TextEncoder();

function sseResponse(parts) {
  const stream = new ReadableStream({
    start(controller) {
      for (const part of parts) controller.enqueue(encoder.encode(part));
      controller.close();
    },
  });
  return new Response(stream, { status: 200, headers: { 'content-type': 'text/event-stream; charset=utf-8' } });
}

function delta(text) {
  return `data: ${JSON.stringify({ choices: [{ delta: { content: text } }] })}\n\n`;
}

try {
  resetProviderCircuitState();
  let mistralCalls = 0;
  let groqCalls = 0;
  globalThis.fetch = async (url, init) => {
    assert.equal(init.method, 'POST');
    const payload = JSON.parse(init.body);
    assert.equal(payload.stream, true, 'stream mode must be requested upstream');
    if (String(url).includes('api.mistral.ai')) {
      assert.equal(String(url), 'https://api.mistral.ai/v1/chat/completions');
      mistralCalls += 1;
      return new Response('temporary provider outage', {
        status: 503,
        headers: { 'retry-after': '0.001', 'content-type': 'text/plain' },
      });
    }
    if (String(url).includes('api.groq.com')) {
      groqCalls += 1;
      return sseResponse([
        'data: {"choices":[{"delta":{"role":"assistant"}}]}\n\n',
        delta('Hello '),
        delta('TRINEX'),
        'data: [DONE]\n\n',
      ]);
    }
    throw new Error(`Unexpected provider URL: ${url}`);
  };

  const result = await routeTextStream({
    MISTRAL_API_KEY: 'test-mistral-key',
    GROQ_API_KEY: 'test-groq-key',
    EINO_MISTRAL_BASE_URL: 'https://api.mistral.ai',
    EINO_GROQ_BASE_URL: 'https://api.groq.com/openai/v1',
  }, {
    messages: [{ role: 'user', content: 'stream test' }],
    temperature: 0.2,
    maxTokens: 32,
  });

  assert.equal(result.provider, 'groq');
  assert.equal(result.reliability.fallback, true, 'provider fallback should be reported');
  assert.equal(mistralCalls, 2, 'retryable pre-stream failure should retry once before fallback');
  assert.equal(groqCalls, 1);

  const received = [];
  for await (const part of result.chunks) received.push(part);
  assert.deepEqual(received, ['Hello ', 'TRINEX']);

  // Billing/auth failures are provider-specific too: do not stop the chain
  // before trying the next configured route.
  resetProviderCircuitState();
  let billingMistralCalls = 0;
  let billingGroqCalls = 0;
  globalThis.fetch = async (url) => {
    if (String(url).includes('api.mistral.ai')) {
      billingMistralCalls += 1;
      return new Response('payment required', { status: 402 });
    }
    if (String(url).includes('api.groq.com')) {
      billingGroqCalls += 1;
      return sseResponse([delta('Fallback after 402'), 'data: [DONE]\n\n']);
    }
    throw new Error(`Unexpected provider URL: ${url}`);
  };
  const billingFallback = await routeTextStream({
    MISTRAL_API_KEY: 'test-mistral-key', GROQ_API_KEY: 'test-groq-key',
  }, { messages: [{ role: 'user', content: 'billing fallback' }] });
  assert.equal(billingFallback.provider, 'groq');
  const billingParts = [];
  for await (const part of billingFallback.chunks) billingParts.push(part);
  assert.deepEqual(billingParts, ['Fallback after 402']);
  assert.equal(billingMistralCalls, 1, '402 must not retry the same provider');
  assert.equal(billingGroqCalls, 1, '402 must fall through to the next provider');

  // A JSON-only compatibility provider still yields its complete answer as one
  // event, allowing the client rollout to remain compatible with older APIs.
  resetProviderCircuitState();
  globalThis.fetch = async () => new Response(JSON.stringify({
    choices: [{ message: { content: 'Buffered compatibility response' } }],
  }), { status: 200, headers: { 'content-type': 'application/json' } });
  const buffered = await routeTextStream({
    MISTRAL_API_KEY: 'test-mistral-key',
    EINO_MISTRAL_TEXT_MODEL: 'mistral-small-2603',
  }, { messages: [{ role: 'user', content: 'fallback test' }] });
  const bufferedParts = [];
  for await (const part of buffered.chunks) bufferedParts.push(part);
  assert.deepEqual(bufferedParts, ['Buffered compatibility response']);

  // The Eino HTTP handler must not pin the default request to the first
  // configured model; otherwise routeTextStream cannot fail over to Groq/Free.ai.
  const einoSource = readFileSync(new URL('../services/api/src/eino.js', import.meta.url), 'utf8');
  assert.match(einoSource, /routeTextStream\(ctx\.env,\s*\{\s*model:\s*requestedModel\s*\|\|\s*undefined/s);

  const visible = [];
  const filter = createEinoVisibleTextFilter((value) => visible.push(value));
  for (const token of ['Answer ', 'before <EINO_', 'ACTIONS>{\"actions\":[]}', '</EINO_ACTIONS> hidden']) filter.push(token);
  filter.finish();
  assert.equal(visible.join(''), 'Answer before ' , 'private action metadata must never appear in visible deltas');

  const plainVisible = [];
  const plainFilter = createEinoVisibleTextFilter((value) => plainVisible.push(value));
  plainFilter.push('Plain response');
  plainFilter.finish();
  assert.equal(plainVisible.join(''), 'Plain response', 'normal answer text must remain unchanged');

  console.log('Eino streaming provider contract: 6/6 scenarios passed');
} finally {
  globalThis.fetch = originalFetch;
  resetProviderCircuitState();
}
