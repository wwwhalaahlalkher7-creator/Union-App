/** Cloudflare Workers AI adapter. Uses the native AI binding (no API key). */
import { openAiResponseChunks } from './generic_openai.js';

function providerError(status, body) {
  const error = new Error(`cloudflare-workers-ai request failed with status ${status}`);
  error.provider = 'cloudflare'; error.status = status; error.body = body; return error;
}

function normalizeAiError(cause) {
  const message = String(cause?.message || cause || 'Cloudflare Workers AI request failed').slice(0, 600);
  const status = Number(cause?.status || cause?.statusCode || cause?.response?.status || 502);
  const error = new Error(`Cloudflare Workers AI failed (${Number.isFinite(status) ? status : 502}): ${message}`);
  error.provider = 'cloudflare';
  error.status = Number.isFinite(status) && status >= 400 && status <= 599 ? status : 502;
  error.code = String(cause?.code || cause?.name || 'CLOUDFLARE_AI_ERROR').slice(0, 100);
  error.cause = cause;
  return error;
}

function requireBinding(env) {
  if (!env?.AI || typeof env.AI.run !== 'function') {
    const error = new Error('Cloudflare Workers AI binding (AI) is not configured');
    error.provider = 'cloudflare'; error.status = 503; throw error;
  }
}

export async function cloudflareChat(env, { model, messages, temperature = 0.4, maxTokens = 900, signal }) {
  requireBinding(env);
  if (signal?.aborted) throw new DOMException('Aborted', 'AbortError');
  let data;
  try {
    data = await env.AI.run(model, { messages, temperature, max_tokens: maxTokens, stream: false });
  } catch (cause) { throw normalizeAiError(cause); }
  if (data?.error) throw providerError(Number(data.status || 502), data.error);
  const answer = data?.response ?? data?.choices?.[0]?.message?.content;
  if (typeof answer !== 'string' || !answer.trim()) throw providerError(502, 'empty answer');
  return { answer: answer.trim(), model: data?.model || model, usage: data?.usage || null, raw: data };
}

export async function cloudflareChatStream(env, { model, messages, temperature = 0.4, maxTokens = 900, signal }) {
  requireBinding(env);
  if (signal?.aborted) throw new DOMException('Aborted', 'AbortError');
  let stream;
  try {
    stream = await env.AI.run(model, { messages, temperature, max_tokens: maxTokens, stream: true });
  } catch (cause) { throw normalizeAiError(cause); }
  // Use the stream protocol rather than instanceof: Workers runtime bindings
  // can return streams created in another realm, for which instanceof may fail.
  if (!stream || typeof stream.getReader !== 'function') throw providerError(502, 'stream unavailable');
  return openAiResponseChunks(new Response(stream, {
    headers: { 'content-type': 'text/event-stream; charset=utf-8' },
  }), 'cloudflare', model);
}
