export const JSON_HEADERS = {
  'content-type': 'application/json; charset=utf-8',
  'cache-control': 'no-store',
};

export const PUBLIC_MAX = 50;
export const AUTH_ACCESS_TTL = 15 * 60;
export const AUTH_REFRESH_TTL = 30 * 24 * 60 * 60;
export const AUTH_MAX_FAILED = 5;
export const AUTH_LOCK_SECONDS = 15 * 60;
export const AUTH_IP_WINDOW_SECONDS = 5 * 60;
export const AUTH_IP_LOGIN_LIMIT = 10;
export const AUTH_IP_REFRESH_LIMIT = 30;
// Password-hash work factors are versioned in the stored algorithm field.
// The unversioned 'pbkdf2-sha256' value is preserved as the historical 15,000-round format.
// 20,000 is a conservative transitional increase for Workers Free (10 ms CPU/request);
// raise it only after measuring production Worker CPU time and login latency.
export const PBKDF2_LEGACY_ITERATIONS = 15000;
export const PBKDF2_ITERATIONS = 20000;
export const PBKDF2_MAX_ITERATIONS = 100000;
export const PBKDF2_ALGORITHM = `pbkdf2-sha256-${PBKDF2_ITERATIONS}`;
export const XP_DAILY_CAP = 500;
export const XP_LEVEL_BASE = 100;
export const PDF_MATERIAL_MAX_XP = 60;
export const EINO_MAX_MESSAGE = 4000;
export const EINO_MAX_CONTEXT = 6000;
export const EINO_WINDOW_SECONDS = 10 * 60;
export const EINO_WINDOW_LIMIT = 20; // weighted user units per rolling 10-minute bucket
export const EINO_REQUEST_WINDOW_LIMIT = 20; // requests per actor per rolling 10-minute bucket
export const EINO_STUDENT_DAILY_LIMIT_DEFAULT = 150;
export const EINO_GUEST_DAILY_LIMIT_DEFAULT = 20;
export const EINO_GLOBAL_DAILY_LIMIT_DEFAULT = 150000;

// Capability budgets are weighted work units, not a monetary billing meter.
// Text is measured in roughly 4k-character context units, media uses file/image
// size units, and TTS is measured in exact input characters. All limits are
// configurable through Wrangler vars; defaults are deliberately conservative.
export const EINO_CAPABILITY_BUDGET_DEFAULTS = Object.freeze({
  text: Object.freeze({ student: 250, guest: 60, global: 4000, unit: '4k_context_chars' }),
  vision: Object.freeze({ student: 20, guest: 5, global: 200, unit: 'MiB_image' }),
  ocr: Object.freeze({ student: 20, guest: 5, global: 100, unit: 'MiB_file' }),
  stt: Object.freeze({ student: 60, guest: 10, global: 300, unit: 'MiB_audio' }),
  tts: Object.freeze({ student: 2000, guest: 200, global: 10000, unit: 'characters' }),
});

// R2 safety budget: deliberately below Cloudflare's free-tier ceiling.
// The Worker itself is also on the Free plan, so routing media reads through
// this Worker bounds application-driven R2 Class B reads by the Worker request
// ceiling. R2 Standard storage is capped much lower here as an extra margin.
export const R2_MAX_OBJECT_BYTES = 3 * 1024 * 1024;
export const R2_MAX_STORAGE_BYTES = 6 * 1024 * 1024 * 1024; // 6 GiB
export const R2_MAX_CLASS_A_MONTHLY = 100000;
export const R2_MAX_UPLOAD_FILES_PER_REQUEST = 5;
export const R2_ALLOWED_TYPES = Object.freeze({
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
});

const STRUCTURED_LOG_FIELDS = new Set([
  'requestId', 'component', 'operation', 'syncId', 'errorName', 'errorCode',
  'httpStatus', 'processed', 'delivered', 'retried', 'disabled', 'skipped',
  'foldersSeen', 'filesSeen', 'materialsUpserted', 'materialsDeactivated',
  'ignoredSections', 'ignoredSemesters', 'ignoredFolders', 'ignoredFiles',
  'durationMs', 'status', 'count', 'reasonCode',
]);

/** Emit privacy-conscious JSON logs with a consistent request correlation field.
 * Values are allow-listed and clipped; request bodies, tokens, student identifiers,
 * provider payloads and exception messages are intentionally never copied here.
 */
export function logEvent(level, event, fields = {}) {
  const safe = {};
  for (const [key, value] of Object.entries(fields || {})) {
    if (!STRUCTURED_LOG_FIELDS.has(key) || value == null) continue;
    if (typeof value === 'number' || typeof value === 'boolean') safe[key] = value;
    else safe[key] = String(value).replace(/[\u0000-\u001f\u007f]/g, '').slice(0, 160);
  }
  const payload = JSON.stringify({
    timestamp: new Date().toISOString(),
    level: ['debug', 'info', 'warn', 'error'].includes(level) ? level : 'info',
    event: String(event || 'system_event').slice(0, 100),
    ...safe,
  });
  const logger = level === 'error' ? console.error : level === 'warn' ? console.warn : console.log;
  logger(payload);
}

export function headers(ctx, extra = {}) {
  return {
    ...JSON_HEADERS,
    ...ctx.cors,
    'x-request-id': ctx.requestId,
    'x-content-type-options': 'nosniff',
    'x-frame-options': 'DENY',
    'referrer-policy': 'no-referrer',
    'permissions-policy': 'camera=(), microphone=(), geolocation=(), payment=()',
    'cross-origin-opener-policy': 'same-origin',
    'x-permitted-cross-domain-policies': 'none',
    'cache-control': 'no-store',
    'content-security-policy': "default-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'; object-src 'none'",
    ...extra,
  };
}

export function json(ctx, payload, status = 200, extra = {}) {
  return new Response(JSON.stringify(payload), { status, headers: headers(ctx, extra) });
}

export function ok(ctx, data, meta = null, status = 200) {
  return json(ctx, { success: true, data, ...(meta ? { meta } : {}) }, status);
}

export function databaseErrorResponse(e, requestId, cors) {
  const message = String(e?.message || e || '');
  if (/UNIQUE constraint failed/i.test(message)) {
    return error('CONFLICT', 'البيانات موجودة بالفعل أو تتعارض مع سجل موجود.', 409, requestId, cors);
  }
  if (/FOREIGN KEY constraint failed|NOT NULL constraint failed|CHECK constraint failed/i.test(message)) {
    return error('DATA_CONSTRAINT', 'البيانات المرسلة لا تتوافق مع العلاقات أو القيود الحالية.', 400, requestId, cors);
  }
  return error('INTERNAL_ERROR', 'حدث خطأ غير متوقع. حاول مرة أخرى.', 500, requestId, cors);
}

export function error(code, message, status = 400, requestId = crypto.randomUUID(), cors = {}, details = null) {
  const safeDetails = details == null ? null : String(details).slice(0, 500);
  return new Response(JSON.stringify({ success: false, error: { code, message, details: safeDetails, requestId } }), {
    status,
    headers: {
      ...JSON_HEADERS,
      ...cors,
      'x-request-id': requestId,
      'x-content-type-options': 'nosniff',
      'x-frame-options': 'DENY',
      'referrer-policy': 'no-referrer',
      'permissions-policy': 'camera=(), microphone=(), geolocation=(), payment=()',
      'cross-origin-opener-policy': 'same-origin',
      'x-permitted-cross-domain-policies': 'none',
      'cache-control': 'no-store',
      'content-security-policy': "default-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'; object-src 'none'",
    },
  });
}

export function normalizeEmail(value) {
  return String(value ?? '')
    .normalize('NFKC')
    .replace(/[\u0000-\u001F\u007F\u200B-\u200D\u2060\uFEFF]/g, '')
    .trim()
    .toLowerCase();
}

export function isValidEmail(value) {
  const email = normalizeEmail(value);
  if (!email || email.length > 254) return false;
  const at = email.lastIndexOf('@');
  if (at <= 0 || at !== email.indexOf('@') || at === email.length - 1) return false;
  const local = email.slice(0, at);
  const domain = email.slice(at + 1);
  if (local.length > 64 || local.startsWith('.') || local.endsWith('.') || local.includes('..')) return false;
  if (!/^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+$/.test(local)) return false;
  if (domain.length > 253 || !domain.includes('.')) return false;
  const labels = domain.split('.');
  if (labels.some(label => !label || label.length > 63 || label.startsWith('-') || label.endsWith('-') || !/^[A-Za-z0-9-]+$/.test(label))) return false;
  return true;
}

export async function parseJson(request) {
  try { return await request.json(); } catch { return null; }
}

export function clampInt(value, fallback, min = 1, max = PUBLIC_MAX) {
  const n = Number.parseInt(value, 10);
  return Number.isFinite(n) ? Math.min(max, Math.max(min, n)) : fallback;
}

export async function queryAll(env, sql, ...bindings) {
  const result = await env.DB.prepare(sql).bind(...bindings).all();
  return result.results || [];
}

export async function queryOne(env, sql, ...bindings) {
  return await env.DB.prepare(sql).bind(...bindings).first();
}

export function rowMap(rows) { return rows; }

export function parseJsonValue(value, fallback = null) {
  if (value === null || value === undefined || value === '') return fallback;
  try { return JSON.parse(value); } catch { return fallback; }
}

export function currentQuotaMonth() {
  const d = new Date();
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
}

export function bearer(request) {
  const value = request.headers.get('Authorization') || '';
  return value.startsWith('Bearer ') ? value.slice(7).trim() : '';
}

export async function sha256(value) {
  const bytes = new TextEncoder().encode(value);
  const hash = await crypto.subtle.digest('SHA-256', bytes);
  return [...new Uint8Array(hash)].map(b => b.toString(16).padStart(2, '0')).join('');
}

export function token(bytes = 32) {
  const data = new Uint8Array(bytes); crypto.getRandomValues(data);
  return btoa(String.fromCharCode(...data)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

export async function pbkdf2Hash(secret, salt, iterations = PBKDF2_ITERATIONS) {
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits({ name: 'PBKDF2', salt: new TextEncoder().encode(salt), iterations, hash: 'SHA-256' }, key, 256);
  return [...new Uint8Array(bits)].map(b => b.toString(16).padStart(2, '0')).join('');
}

export function timingSafeEqualHex(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export function makeId(prefix) { return `${prefix}-${crypto.randomUUID()}`; }

export function sqlValue(v) { return v === undefined ? null : v; }

export function positiveInt(value, fallback) {
  const n = Number.parseInt(String(value ?? ''), 10);
  return Number.isSafeInteger(n) && n > 0 ? n : fallback;
}
