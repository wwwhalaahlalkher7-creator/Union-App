import test from 'node:test';
import assert from 'node:assert/strict';
import { cloudflareChatStream } from '../src/providers/cloudflare_workers_ai.js';

test('Cloudflare Workers AI stream errors retain provider, status and safe diagnostic details', async () => {
  const env = { AI: { async run() { const error = new Error('model inference failed: capacity unavailable'); error.status = 503; throw error; } } };
  await assert.rejects(
    cloudflareChatStream(env, { model: '@cf/zai-org/glm-4.7-flash', messages: [{ role: 'user', content: 'hello' }] }),
    (error) => error.provider === 'cloudflare' && error.status === 503 && error.message.includes('capacity unavailable'),
  );
});

test('Cloudflare Workers AI maps internal model-not-found code without treating it as transient', async () => {
  const env = { AI: { async run() { throw new Error('5007: No such model undefined or task'); } } };
  await assert.rejects(
    cloudflareChatStream(env, { model: '@cf/zai-org/glm-4.7-flash', messages: [{ role: 'user', content: 'hello' }] }),
    (error) => error.provider === 'cloudflare' && error.status === 400 && error.code === 'MODEL_NOT_FOUND',
  );
});
