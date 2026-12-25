import test from 'node:test';
import assert from 'node:assert/strict';
import { freeImageToTextOcr } from '../src/providers/free_image_to_text.js';
import { routeOcr } from '../src/providers/router.js';

test('Free Image to Text sends multipart OCR through the backend and normalizes text', async () => {
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (input, init = {}) => {
    assert.equal(String(input), 'https://freeimagetotext.com/api/v1/ocr');
    assert.equal(new Headers(init.headers).get('authorization'), 'Bearer test-ocr-key');
    assert.ok(init.body instanceof FormData);
    assert.equal(init.body.get('file').name, 'notes.pdf');
    return new Response(JSON.stringify({ text: '  المحاضرة الأولى\\nEngineering  ', characters: 30, ms: 420 }), { status: 200 });
  };
  try {
    const result = await freeImageToTextOcr({ apiKey: 'test-ocr-key', file: new Uint8Array([1, 2, 3]).buffer, filename: 'notes.pdf', contentType: 'application/pdf' });
    assert.equal(result.text, 'المحاضرة الأولى\\nEngineering');
    assert.equal(result.usage.processingMs, 420);
  } finally { globalThis.fetch = originalFetch; }
});

test('Free Image to Text rejects files above its documented 10 MB limit', async () => {
  await assert.rejects(
    freeImageToTextOcr({ apiKey: 'test-ocr-key', file: new Uint8Array(10 * 1024 * 1024 + 1).buffer }),
    (error) => error.status === 413,
  );
});


test('OCR router selects Free Image to Text as the fallback when Free.ai is absent', async () => {
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async () => new Response(JSON.stringify({ text: 'Fallback OCR result', characters: 19, ms: 100 }), { status: 200 });
  try {
    const result = await routeOcr({ FREE_IMAGE_TO_TEXT_API_KEY: 'test-ocr-key' }, { file: new Uint8Array([7, 8]).buffer, filename: 'scan.png', contentType: 'image/png', dataClassification: 'internal' });
    assert.equal(result.provider, 'free-image-to-text');
    assert.equal(result.text, 'Fallback OCR result');
  } finally { globalThis.fetch = originalFetch; }
});

test('OCR router falls back to Free Image to Text when Free.ai rejects a PDF with 422', async () => {
  const originalFetch = globalThis.fetch;
  const calls = [];
  globalThis.fetch = async (input, init = {}) => {
    calls.push(String(input));
    if (String(input).includes('/v1/ocr/')) return new Response('unsupported PDF payload', { status: 422 });
    return new Response(JSON.stringify({ text: 'Recovered OCR text', characters: 18, ms: 90 }), { status: 200 });
  };
  try {
    const result = await routeOcr({
      FREE_AI_BASE_URL: 'https://free.example.test', FREE_AI_API_KEY: 'free-key',
      FREE_IMAGE_TO_TEXT_API_KEY: 'fallback-key',
    }, { file: new Uint8Array([37, 80, 68, 70]).buffer, filename: 'scan.pdf', contentType: 'application/pdf', dataClassification: 'internal' });
    assert.equal(result.provider, 'free-image-to-text');
    assert.equal(result.text, 'Recovered OCR text');
    assert.equal(calls.length, 2);
    assert.match(calls[0], /free\.example\.test\/v1\/ocr\//);
    assert.equal(calls[1], 'https://freeimagetotext.com/api/v1/ocr');
  } finally { globalThis.fetch = originalFetch; }
});
