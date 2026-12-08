/** Mistral provider adapter. API contracts are isolated here. */
import { openAiCompatibleChat, openAiCompatibleVision } from './generic_openai.js';

export const MISTRAL_DEFAULTS = Object.freeze({
  text: 'mistral-small-2603',
  vision: 'mistral-small-2603',
  ocr: 'mistral-ocr-latest',
  stt: 'voxtral-mini-2602',
  tts: 'voxtral-mini-tts-3-0',
});

export function mistralChat(args) { return openAiCompatibleChat({ provider: 'mistral', ...args }); }
export function mistralVision(args) { return openAiCompatibleVision({ provider: 'mistral', ...args }); }

function providerError(status, body) {
  const error = new Error(`mistral request failed with status ${status}`);
  error.provider = 'mistral'; error.status = status; error.body = body; return error;
}

export async function mistralOcr({ baseUrl, apiKey, model = MISTRAL_DEFAULTS.ocr, file, contentType, pages, signal }) {
  if (!apiKey) throw new Error('MISTRAL_API_KEY is empty');
  const bytes = Uint8Array.from(file instanceof ArrayBuffer ? new Uint8Array(file) : file);
  let binary = ''; for (const byte of bytes) binary += String.fromCharCode(byte);
  const dataUrl = `data:${contentType || 'application/octet-stream'};base64,${btoa(binary)}`;
  const response = await fetch(`${String(baseUrl || 'https://api.mistral.ai').replace(/\/+$/, '')}/v1/ocr`, {
    method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${apiKey}` },
    body: JSON.stringify({ model, document: { type: contentType === 'application/pdf' ? 'document_url' : 'image_url', ...(contentType === 'application/pdf' ? { document_url: dataUrl } : { image_url: dataUrl }) }, ...(Array.isArray(pages) && pages.length ? { pages: pages.map((page) => Math.max(0, Number(page) || 0)) } : typeof pages === 'string' && pages.trim() ? { pages: pages.trim() } : {}) }),
    signal,
  });
  if (!response.ok) throw providerError(response.status, await response.text().catch(() => ''));
  const data = await response.json();
  const pagesResult = Array.isArray(data?.pages) ? data.pages.map((page, position) => ({
    index: Number.isInteger(Number(page?.index)) ? Number(page.index) : position,
    markdown: String(page?.markdown || page?.text || '').trim(),
  })).filter((page) => page.markdown) : [];
  const text = pagesResult.length ? pagesResult.map((page) => page.markdown).join('\n\n') : String(data?.document_annotation || data?.text || '').trim();
  if (!text) throw providerError(response.status, 'empty OCR result');
  return { text: text.trim(), pages: pagesResult, pagesProcessed: Number(data?.usage_info?.pages_processed || pagesResult.length || 0), model: data?.model || model, usage: data?.usage_info || null, raw: data };
}

async function multipartAudio({ baseUrl, apiKey, model, file, filename, contentType, fields = {}, signal, path }) {
  if (!apiKey) throw new Error('MISTRAL_API_KEY is empty');
  const form = new FormData();
  form.append('model', model);
  for (const [k, v] of Object.entries(fields)) form.append(k, String(v));
  form.append('file', new File([file], filename || 'audio', { type: contentType || 'application/octet-stream' }));
  const response = await fetch(`${String(baseUrl || 'https://api.mistral.ai').replace(/\/+$/, '')}${path}`, { method: 'POST', headers: { authorization: `Bearer ${apiKey}` }, body: form, signal });
  if (!response.ok) throw providerError(response.status, await response.text().catch(() => ''));
  return response.json();
}

export async function mistralStt({ baseUrl, apiKey, model = MISTRAL_DEFAULTS.stt, file, filename, contentType, language, signal }) {
  const data = await multipartAudio({ baseUrl, apiKey, model, file, filename, contentType, fields: language && language !== 'auto' ? { language } : {}, signal, path: '/v1/audio/transcriptions' });
  const text = String(data?.text || data?.transcript || '').trim(); if (!text) throw providerError(200, 'empty transcription');
  return { text, model: data?.model || model, raw: data };
}

export async function mistralTts({ baseUrl, apiKey, model = MISTRAL_DEFAULTS.tts, text, voice, signal }) {
  if (!apiKey) throw new Error('MISTRAL_API_KEY is empty');
  const isV3 = /voxtral-mini-tts-3(?:-0)?$/i.test(String(model || ''));
  const payload = {
    model,
    input: text,
    ...(isV3 ? { voice_id: voice || 'voice_479', response_format: 'wav' } : { voice: voice || undefined, response_format: 'mp3' }),
  };
  const response = await fetch(`${String(baseUrl || 'https://api.mistral.ai').replace(/\/+$/, '')}/v1/audio/speech`, {
    method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${apiKey}` }, body: JSON.stringify(payload), signal,
  });
  if (!response.ok) throw providerError(response.status, await response.text().catch(() => ''));

  // Voxtral TTS 3 returns JSON with a base64 audio_data property. Keep support
  // for legacy binary responses while old configured models are being retired.
  const contentType = response.headers.get('content-type') || '';
  if (contentType.toLowerCase().includes('json')) {
    const data = await response.json();
    const audioBase64 = String(data?.audio_data || data?.audioData || data?.audio_base64 || '').trim();
    if (audioBase64) return { audioBase64, contentType: data?.content_type || 'audio/wav', model: data?.model || model, raw: null };
    throw providerError(502, 'empty TTS audio payload');
  }
  const bytes = await response.arrayBuffer();
  let binary = ''; for (const byte of new Uint8Array(bytes)) binary += String.fromCharCode(byte);
  const audioBase64 = btoa(binary);
  if (!audioBase64) throw providerError(502, 'empty TTS audio payload');
  return { audioBase64, contentType: contentType || (isV3 ? 'audio/wav' : 'audio/mpeg'), model, raw: null };
}
