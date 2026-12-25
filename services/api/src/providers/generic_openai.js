/** OpenAI-compatible provider helpers shared by providers with compatible APIs. */
function endpoint(baseUrl, path) {
  const base = String(baseUrl || '').trim().replace(/\/+$/, '');
  if (!base) throw new Error('provider base URL is empty');
  return `${base}${path.startsWith('/') ? path : `/${path}`}`;
}

function providerError(provider, status, body, headers = null) {
  const error = new Error(`${provider} request failed with status ${status}`);
  error.provider = provider;
  error.status = status;
  error.body = body;
  const retryAfter = headers?.get?.('retry-after');
  if (retryAfter) {
    const seconds = Number(retryAfter);
    const date = Number.isFinite(seconds) ? seconds * 1000 : Math.max(0, Date.parse(retryAfter) - Date.now());
    if (Number.isFinite(date) && date > 0) error.retryAfterMs = date;
  }
  return error;
}

export async function openAiCompatibleChat({ provider, baseUrl, apiKey, model, messages, temperature = 0.4, maxTokens = 900, signal, providerOptions }) {
  if (!apiKey) throw new Error(`${provider} API key is empty`);
  const response = await fetch(endpoint(baseUrl, '/chat/completions'), {
    method: 'POST',
    headers: { 'content-type': 'application/json', authorization: `Bearer ${apiKey}` },
    body: JSON.stringify({ model, messages, temperature, max_tokens: maxTokens, ...(providerOptions ? { provider: providerOptions } : {}) }),
    signal,
  });
  if (!response.ok) throw providerError(provider, response.status, await response.text().catch(() => ''), response.headers);
  const data = await response.json();
  const answer = data?.choices?.[0]?.message?.content;
  if (typeof answer !== 'string' || !answer.trim()) throw providerError(provider, response.status, 'empty answer');
  return { answer: answer.trim(), model: data?.model || model, usage: data?.usage || null, raw: data };
}

export async function openAiCompatibleVision({ provider, baseUrl, apiKey, model, imageDataUrl, prompt, signal }) {
  const messages = [{ role: 'user', content: [
    { type: 'text', text: prompt || 'حلل الصورة واشرح محتواها بدقة.' },
    { type: 'image_url', image_url: { url: imageDataUrl } },
  ] }];
  return openAiCompatibleChat({ provider, baseUrl, apiKey, model, messages, temperature: 0.2, maxTokens: 1200, signal });
}

/**
 * OpenAI-compatible streaming chat. The response body is consumed incrementally;
 * provider credentials remain inside the Worker and never reach the client.
 */
export async function openAiCompatibleChatStream({ provider, baseUrl, apiKey, model, messages, temperature = 0.4, maxTokens = 900, signal, providerOptions }) {
  if (!apiKey) throw new Error(`${provider} API key is empty`);
  const url = endpoint(baseUrl, '/chat/completions');
  const headers = { 'content-type': 'application/json', authorization: `Bearer ${apiKey}`, accept: 'text/event-stream, application/json' };
  let response = await fetch(url, {
    method: 'POST', headers,
    body: JSON.stringify({ model, messages, temperature, max_tokens: maxTokens, stream: true, ...(providerOptions ? { provider: providerOptions } : {}) }),
    signal,
  });
  // Older OpenAI-compatible gateways may reject the stream flag. Retry that
  // provider once without it and expose the complete JSON answer as one delta.
  if (!response.ok && [400, 404, 422].includes(response.status)) {
    const errorBody = await response.text().catch(() => '');
    if (!/invalid api key|unauthorized|authentication/i.test(errorBody)) {
      response = await fetch(url, {
        method: 'POST', headers,
        body: JSON.stringify({ model, messages, temperature, max_tokens: maxTokens, ...(providerOptions ? { provider: providerOptions } : {}) }),
        signal,
      });
    } else {
      throw providerError(provider, response.status, errorBody, response.headers);
    }
  }
  if (!response.ok) throw providerError(provider, response.status, await response.text().catch(() => ''), response.headers);
  return openAiResponseChunks(response, provider, model);
}

/** Shared parser for OpenAI-compatible SSE and JSON fallback responses. */
export async function* openAiResponseChunks(response, provider, model) {
  const contentType = String(response.headers.get('content-type') || '').toLowerCase();
  if (!contentType.includes('text/event-stream')) {
    const data = await response.json().catch(() => null);
    const answer = data?.choices?.[0]?.message?.content;
    if (typeof answer !== 'string' || !answer.trim()) throw providerError(provider, 502, 'empty or unsupported streaming response');
    yield answer;
    return;
  }

  if (!response.body) throw providerError(provider, 502, 'stream body is unavailable');
  const reader = response.body.getReader();
  const decoder = new TextDecoder();
  let buffer = '';
  let receivedText = false;
  let finished = false;

  const parseData = (raw) => {
    const value = String(raw || '').trim();
    if (!value || value === '[DONE]') return { done: value === '[DONE]', text: '' };
    let payload;
    try { payload = JSON.parse(value); }
    catch { return { done: false, text: '' }; }
    if (payload?.error) {
      const status = Number(payload.error.status || payload.error.code || 502);
      throw providerError(provider, Number.isFinite(status) && status >= 400 && status <= 599 ? status : 502, payload.error.message || 'provider stream error');
    }
    const delta = payload?.choices?.[0]?.delta?.content;
    const text = typeof delta === 'string' ? delta : Array.isArray(delta)
      ? delta.map((part) => typeof part?.text === 'string' ? part.text : '').join('')
      : typeof payload?.response === 'string' ? payload.response
      : typeof payload?.text === 'string' ? payload.text : '';
    return { done: false, text };
  };

  try {
    while (!finished) {
      const { value, done } = await reader.read();
      buffer += done ? decoder.decode() : decoder.decode(value, { stream: true });
      // SSE records are separated by a blank line. Normalize CRLF only after
      // bytes have been decoded so record boundaries may cross chunks safely.
      buffer = buffer.replace(/\r\n/g, '\n');
      let boundary;
      while ((boundary = buffer.indexOf('\n\n')) >= 0) {
        const record = buffer.slice(0, boundary);
        buffer = buffer.slice(boundary + 2);
        const dataLines = record.split('\n').filter((line) => line.startsWith('data:'));
        if (!dataLines.length) continue;
        const parsed = parseData(dataLines.map((line) => line.slice(5).replace(/^ /, '')).join('\n'));
        if (parsed.done) { finished = true; break; }
        if (parsed.text) { receivedText = true; yield parsed.text; }
      }
      if (done) {
        const tail = buffer.trim();
        if (tail.startsWith('data:')) {
          const parsed = parseData(tail.slice(5));
          if (parsed.text) { receivedText = true; yield parsed.text; }
        }
        finished = true;
      }
    }
  } finally {
    try { await reader.cancel(); } catch (_) {}
  }
  if (!receivedText) throw providerError(provider, 502, `empty ${model || 'model'} stream`);
}
