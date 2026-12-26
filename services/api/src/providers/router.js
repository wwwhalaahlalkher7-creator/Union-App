import { getRoutesForCapability, EINO_CAPABILITIES, classifyEinoTask } from './registry.js';
import { freeAiChat, freeAiChatStream } from './free_ai.js';
import { freeAiVision, freeAiOcr, freeAiStt, freeAiTts } from './free_ai_media.js';
import { freeImageToTextOcr } from './free_image_to_text.js';
import { cloudflareChat, cloudflareChatStream } from './cloudflare_workers_ai.js';
import { openRouterChat, openRouterChatStream } from './openrouter.js';
import { openAiCompatibleChatStream } from './generic_openai.js';
import { groqChat, groqVision, groqStt, groqTts } from './groq.js';
import { geminiChat, geminiChatStream } from './gemini.js';

const CIRCUIT_FAILURE_THRESHOLD = 3;
const CIRCUIT_COOLDOWN_MS = 30_000;
const MAX_PROVIDER_ATTEMPTS = 2;
const RETRYABLE = new Set([408, 409, 425, 429, 500, 502, 503, 504]);
const FAILOVER_STATUSES = new Set([401, 402, 403, 404, ...RETRYABLE]);
const circuitState = new Map();

function argsForFree(env, model) { return { baseUrl: env.FREE_AI_BASE_URL, apiKey: env.FREE_AI_API_KEY, model }; }

function routedProviderArgs(route, args, trusted = {}) {
  const model = String(route?.model || '').trim();
  if (!model) {
    const error = new Error(`Provider route has no model configured: ${String(route?.provider || 'unknown')}`);
    error.status = 503;
    error.code = 'INVALID_PROVIDER_MODEL_CONFIG';
    error.provider = route?.provider || null;
    throw error;
  }
  // Caller arguments are untrusted routing input. The selected route must
  // always win, otherwise an explicit `model: undefined` erases route.model.
  return { ...args, ...trusted, model };
}

function groqTextBaseUrl(env) {
  return env.GROQ_BASE_URL || env.EINO_GROQ_BASE_URL || 'https://api.groq.com/openai/v1';
}

function keyFor(route) { return `${route.provider}:${route.model}`; }
function now() { return Date.now(); }

function circuitOpen(route) {
  const state = circuitState.get(keyFor(route));
  if (!state || state.failures < CIRCUIT_FAILURE_THRESHOLD) return false;
  if (now() - state.openedAt >= CIRCUIT_COOLDOWN_MS) return false;
  return true;
}

function recordSuccess(route) { circuitState.delete(keyFor(route)); }
export function resetProviderCircuitState() {
  circuitState.clear();
}

function recordFailure(route) {
  const key = keyFor(route);
  const state = circuitState.get(key) || { failures: 0, openedAt: 0 };
  state.failures += 1;
  if (state.failures >= CIRCUIT_FAILURE_THRESHOLD) state.openedAt = now();
  circuitState.set(key, state);
}

function retryAfterMs(error) {
  const value = Number(error?.retryAfterMs);
  return Number.isFinite(value) && value > 0 ? Math.min(value, 5000) : 0;
}

function backoffMs(attempt, error) {
  const hinted = retryAfterMs(error);
  if (hinted) return hinted;
  return Math.min(1200, 250 * (2 ** attempt));
}

function retryable(error) {
  // Deterministic model/configuration errors (notably Workers AI 5007) must
  // move to the next configured model instead of retrying the same model.
  if (error?.code === 'MODEL_NOT_FOUND' || error?.code === 'MODEL_ACCESS_RESTRICTED') return false;
  return RETRYABLE.has(Number(error?.status || 0)) || error?.name === 'AbortError';
}

function safeProviderFailure(route, error, attempt) {
  return {
    provider: route.provider,
    model: route.model,
    status: Number(error?.status || 0) || null,
    code: String(error?.code || '').slice(0, 80) || null,
    name: String(error?.name || 'Error').slice(0, 40),
    attempt,
  };
}

function attachRoutingDiagnostics(error, failures, routes, skipped) {
  const result = error instanceof Error ? error : new Error('All Eino providers failed');
  result.routing = {
    candidates: routes.map((route) => `${route.provider}:${route.model}`),
    skippedCircuits: skipped,
    failures: failures.slice(-12),
  };
  return result;
}
function failoverEligible(error, capability) {
  const status = Number(error?.status || 0);
  // OCR content/format rejections are provider-specific: another OCR engine may
  // support the same document even when the first engine returns 415/422.
  const ocrFormatRejection = capability === EINO_CAPABILITIES.OCR && [415, 422].includes(status);
  return error?.code === 'PROVIDER_BUDGET_EXHAUSTED'
    || error?.code === 'MODEL_NOT_FOUND'
    || error?.code === 'MODEL_ACCESS_RESTRICTED'
    || FAILOVER_STATUSES.has(status) || ocrFormatRejection || error?.name === 'AbortError';
}

function providerBudgetLimit(env, provider) {
  const key = `EINO_PROVIDER_${String(provider).toUpperCase().replace(/[^A-Z0-9]/g, '_')}_DAILY_REQUEST_LIMIT`;
  if (env[key] == null || String(env[key]).trim() === '') return null;
  const limit = Number(env[key]);
  return Number.isSafeInteger(limit) && limit >= 0 ? limit : 0;
}

async function reserveProviderBudget(env, route, capability) {
  const limit = providerBudgetLimit(env, route.provider);
  if (limit == null) return;
  if (!env.DB?.prepare) {
    const error = new Error('Provider budget storage is unavailable');
    error.status = 503; error.code = 'PROVIDER_BUDGET_STORAGE_UNAVAILABLE'; throw error;
  }
  const day = new Date().toISOString().slice(0, 10);
  const row = await env.DB.prepare(`
    INSERT INTO eino_provider_budget_usage (bucket_day, provider, capability, request_count, updated_at)
    SELECT ?, ?, ?, 1, CURRENT_TIMESTAMP WHERE ? > 0
    ON CONFLICT(bucket_day, provider, capability) DO UPDATE SET
      request_count = request_count + 1, updated_at = CURRENT_TIMESTAMP
    WHERE request_count < ?
    RETURNING request_count
  `).bind(day, route.provider, capability, limit, limit).first();
  if (!row) {
    const error = new Error(`Daily provider budget exhausted for ${route.provider}/${capability}`);
    error.status = 429; error.code = 'PROVIDER_BUDGET_EXHAUSTED'; error.provider = route.provider;
    throw error;
  }
}

function throwIfAborted(signal) {
  if (signal?.aborted) throw signal.reason || new DOMException('The operation was aborted', 'AbortError');
}

async function sleep(ms, signal) {
  if (ms <= 0) return;
  throwIfAborted(signal);
  await new Promise((resolve, reject) => {
    const timer = setTimeout(done, ms);
    function done() { signal?.removeEventListener('abort', abort); resolve(); }
    function abort() { clearTimeout(timer); signal?.removeEventListener('abort', abort); reject(signal.reason || new DOMException('The operation was aborted', 'AbortError')); }
    signal?.addEventListener('abort', abort, { once: true });
    if (signal?.aborted) abort();
  });
}

async function runRoute(env, route, capability, operation, signal) {
  throwIfAborted(signal);
  if (circuitOpen(route)) {
    const error = new Error(`Circuit open for ${keyFor(route)}`);
    error.status = 503; error.code = 'CIRCUIT_OPEN';
    throw error;
  }
  let last;
  for (let attempt = 0; attempt < MAX_PROVIDER_ATTEMPTS; attempt += 1) {
    try {
      throwIfAborted(signal);
      await reserveProviderBudget(env, route, capability);
      throwIfAborted(signal);
      const result = await operation();
      throwIfAborted(signal);
      recordSuccess(route);
      return normalizeResult(result, route);
    } catch (error) {
      last = error;
      if (signal?.aborted || error?.name === 'AbortError' || !retryable(error) || attempt === MAX_PROVIDER_ATTEMPTS - 1) break;
      await sleep(backoffMs(attempt, error), signal);
    }
  }
  if (last?.code !== 'PROVIDER_BUDGET_EXHAUSTED' && last?.code !== 'PROVIDER_BUDGET_STORAGE_UNAVAILABLE') recordFailure(route);
  throw last || new Error(`Provider failed: ${keyFor(route)}`);
}

function normalizeResult(result, route) {
  const value = result || {};
  return {
    ...value,
    provider: route.provider,
    route,
    model: value.model || route.model,
    reliability: { provider: route.provider, model: route.model, fallback: false },
  };
}

async function routeCapability(env, capability, requestedModel, operationFactory, label, routeFilter = () => true, options = {}) {
  const allRoutes = getRoutesForCapability(env, capability, options);
  const routes = (requestedModel ? allRoutes.filter((route) => route.model === requestedModel) : allRoutes).filter(routeFilter);
  if (!routes.length) {
    const error = new Error(requestedModel ? `Requested ${label} model is not configured: ${requestedModel}` : `No ${label} provider configured`);
    error.status = requestedModel ? 400 : 503;
    throw error;
  }
  let last;
  let skipped = 0;
  for (const route of routes) {
    try {
      const result = await runRoute(env, route, capability, operationFactory(route), options.signal);
      result.reliability = {
        provider: route.provider,
        model: route.model,
        fallback: route.priority !== routes[0]?.priority,
        candidates: routes.map((candidate) => `${candidate.provider}:${candidate.model}`),
        skippedCircuits: skipped,
      };
      return result;
    } catch (error) {
      last = error;
      if (options.signal?.aborted || error?.name === 'AbortError') throw error;
      if (error?.code === 'CIRCUIT_OPEN' || error?.code === 'PROVIDER_BUDGET_EXHAUSTED') { skipped += 1; continue; }
      if (!failoverEligible(error, capability)) break;
    }
  }
  throw last || new Error(`All ${label} providers failed`);
}

export async function routeText(env, args) {
  const task = classifyEinoTask(args?.messages);
  const options = { task, dataClassification: args?.dataClassification, signal: args?.signal };
  return routeCapability(env, EINO_CAPABILITIES.TEXT, String(args?.model || '').trim(), (route) => async () => {
    if (route.provider === 'cloudflare') return cloudflareChat(env, routedProviderArgs(route, args));
    if (route.provider === 'openrouter') return openRouterChat(routedProviderArgs(route, args, { apiKey: env.OPENROUTER_API_KEY || env.EINO_OPENROUTER_API_KEY }));
    if (route.provider === 'groq') return groqChat(routedProviderArgs(route, args, { baseUrl: groqTextBaseUrl(env), apiKey: env.GROQ_API_KEY }));
    if (route.provider === 'gemini') return geminiChat(routedProviderArgs(route, args, { baseUrl: env.EINO_GEMINI_BASE_URL, apiKey: env.GEMINI_API_KEY || env.EINO_GEMINI_API_KEY }));
    return freeAiChat(routedProviderArgs(route, args, argsForFree(env, route.model)));
  }, 'text', () => true, options);
}


/**
 * Prepare a text stream with provider failover before the first token is sent.
 * Once a token is emitted, the caller must surface a stream error rather than
 * silently switching providers and duplicating or rewriting partial output.
 */
export async function routeTextStream(env, args) {
  const requestedModel = String(args?.model || '').trim();
  const task = classifyEinoTask(args?.messages);
  const allRoutes = getRoutesForCapability(env, EINO_CAPABILITIES.TEXT, { task, dataClassification: args?.dataClassification });
  const routes = requestedModel ? allRoutes.filter((route) => route.model === requestedModel) : allRoutes;
  if (!routes.length) {
    const error = new Error(requestedModel ? `Requested text model is not configured: ${requestedModel}` : 'No text provider configured');
    error.status = requestedModel ? 400 : 503;
    throw error;
  }

  let last;
  let skipped = 0;
  const failures = [];
  throwIfAborted(args?.signal);
  for (const route of routes) {
    throwIfAborted(args?.signal);
    if (circuitOpen(route)) { skipped += 1; continue; }
    for (let attempt = 0; attempt < MAX_PROVIDER_ATTEMPTS; attempt += 1) {
      try {
        throwIfAborted(args?.signal);
        await reserveProviderBudget(env, route, EINO_CAPABILITIES.TEXT);
        throwIfAborted(args?.signal);
        let stream;
        if (route.provider === 'cloudflare') {
          stream = await cloudflareChatStream(env, routedProviderArgs(route, args));
        } else if (route.provider === 'openrouter') {
          stream = await openRouterChatStream(routedProviderArgs(route, args, { apiKey: env.OPENROUTER_API_KEY || env.EINO_OPENROUTER_API_KEY }));
        } else if (route.provider === 'groq') {
          stream = await openAiCompatibleChatStream(routedProviderArgs(route, args, { provider: 'groq', baseUrl: groqTextBaseUrl(env), apiKey: env.GROQ_API_KEY }));
        } else if (route.provider === 'gemini') {
          stream = await geminiChatStream(routedProviderArgs(route, args, { baseUrl: env.EINO_GEMINI_BASE_URL, apiKey: env.GEMINI_API_KEY || env.EINO_GEMINI_API_KEY }));
        } else {
          stream = await freeAiChatStream(routedProviderArgs(route, args, { baseUrl: env.FREE_AI_BASE_URL, apiKey: env.FREE_AI_API_KEY }));
        }
        const iterator = stream[Symbol.asyncIterator]();
        // Prime the stream before returning HTTP 200, allowing fallback while
        // errors can still be represented by a normal JSON API error response.
        const first = await iterator.next();
        throwIfAborted(args?.signal);
        if (first.done || typeof first.value !== 'string' || !first.value) {
          const empty = new Error(`Empty text stream from ${route.provider}`);
          empty.provider = route.provider; empty.status = 502;
          throw empty;
        }
        const reliability = {
          provider: route.provider,
          model: route.model,
          fallback: route.priority !== routes[0]?.priority,
          candidates: routes.map((candidate) => `${candidate.provider}:${candidate.model}`),
          skippedCircuits: skipped,
        };
        const chunks = (async function* () {
          yield first.value;
          try {
            while (true) {
              throwIfAborted(args?.signal);
              const next = await iterator.next();
              if (next.done) break;
              if (typeof next.value === 'string' && next.value) yield next.value;
            }
            recordSuccess(route);
          } catch (error) {
            recordFailure(route);
            throw error;
          }
        })();
        return { provider: route.provider, model: route.model, route, reliability, chunks };
      } catch (error) {
        last = error;
        failures.push(safeProviderFailure(route, error, attempt + 1));
        if (args?.signal?.aborted || error?.name === 'AbortError' || !retryable(error) || attempt === MAX_PROVIDER_ATTEMPTS - 1) break;
        await sleep(backoffMs(attempt, error), args?.signal);
      }
    }
    if (args?.signal?.aborted || last?.name === 'AbortError') throw last;
    if (last?.code === 'PROVIDER_BUDGET_EXHAUSTED') { skipped += 1; continue; }
    if (last && !failoverEligible(last, EINO_CAPABILITIES.TEXT)) break;
    if (last?.code !== 'PROVIDER_BUDGET_STORAGE_UNAVAILABLE') recordFailure(route);
  }
  throw attachRoutingDiagnostics(last || Object.assign(new Error('All text streaming providers are unavailable'), { status: 503 }), failures, routes, skipped);
}

export async function routeVision(env, args) {
  return routeCapability(env, EINO_CAPABILITIES.VISION, String(args?.model || '').trim(), (route) => async () => {
    if (route.provider === 'groq') return groqVision(routedProviderArgs(route, args, { baseUrl: groqTextBaseUrl(env), apiKey: env.GROQ_API_KEY }));
    const result = await freeAiVision(routedProviderArgs(route, args, argsForFree(env, route.model)));
    return { text: String(result?.text || result?.description || result?.caption || result?.result || '').trim(), raw: result };
  }, 'vision', () => true, { dataClassification: args?.dataClassification });
}

export async function routeOcr(env, args) {
  const pageScoped = Array.isArray(args?.pages) && args.pages.length > 0;
  // The current Free.ai adapter does not document page-range OCR. Never silently
  // fall back to processing an entire PDF when the caller requested one page.
  return routeCapability(env, EINO_CAPABILITIES.OCR, String(args?.model || '').trim(), (route) => async () => {
    if (route.provider === 'free-image-to-text') return freeImageToTextOcr({ ...args, apiKey: env.FREE_IMAGE_TO_TEXT_API_KEY });
    const result = await freeAiOcr(routedProviderArgs(route, args, argsForFree(env, route.model)));
    const pages = Array.isArray(result?.pages) ? result.pages.map((page, position) => ({
      index: Number.isInteger(Number(page?.index)) ? Number(page.index) : position,
      markdown: String(page?.markdown || page?.text || '').trim(),
    })).filter((page) => page.markdown) : [];
    return { text: String(result?.text || result?.content || result?.markdown || result?.result || '').trim(), pages, pagesProcessed: pages.length, raw: result };
  }, 'ocr', pageScoped ? () => false : () => true, { dataClassification: args?.dataClassification || 'internal' });
}

export async function routeStt(env, args) {
  return routeCapability(env, EINO_CAPABILITIES.STT, String(args?.model || '').trim(), (route) => async () => {
    if (route.provider === 'groq') return groqStt(routedProviderArgs(route, args, { baseUrl: groqTextBaseUrl(env), apiKey: env.GROQ_API_KEY }));
    const result = await freeAiStt(routedProviderArgs(route, args, argsForFree(env, route.model)));
    return { text: String(result?.text || result?.transcript || result?.result || '').trim(), raw: result };
  }, 'stt', () => true, { dataClassification: args?.dataClassification });
}

export async function routeTts(env, args) {
  const text = String(args?.text || '');
  return routeCapability(env, EINO_CAPABILITIES.TTS, String(args?.model || '').trim(), (route) => async () => {
    if (route.provider === 'groq') return groqTts(routedProviderArgs(route, args, { baseUrl: groqTextBaseUrl(env), apiKey: env.GROQ_API_KEY }));
    const result = await freeAiTts(routedProviderArgs(route, args, argsForFree(env, route.model)));
    return { audioUrl: result?.audio_url || result?.url || null, audioBase64: result?.audioBase64 || result?.audio_data || null, raw: result };
  }, 'tts', (route) => route.provider !== 'groq' || text.length <= 200, { dataClassification: args?.dataClassification });
}
