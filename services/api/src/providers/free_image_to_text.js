/** Free Image to Text OCR adapter (server-side only). */

const API_URL = 'https://freeimagetotext.com/api/v1/ocr';
const MAX_FILE_BYTES = 10 * 1024 * 1024;

export async function freeImageToTextOcr({ apiKey, file, filename, contentType, language = 'auto', signal }) {
  if (!apiKey) throw new Error('FREE_IMAGE_TO_TEXT_API_KEY is empty');
  if (!(file instanceof ArrayBuffer) && !ArrayBuffer.isView(file)) throw new Error('OCR file bytes are required');
  const bytes = file instanceof ArrayBuffer ? file : file.buffer.slice(file.byteOffset, file.byteOffset + file.byteLength);
  if (bytes.byteLength < 1 || bytes.byteLength > MAX_FILE_BYTES) {
    const error = new Error('Free Image to Text accepts files up to 10 MB');
    error.status = 413; error.provider = 'free-image-to-text'; throw error;
  }
  const form = new FormData();
  form.append('file', new File([bytes], filename || 'upload', { type: contentType || 'application/octet-stream' }));
  if (language && language !== 'auto') form.append('language', language);
  const response = await fetch(API_URL, {
    method: 'POST', headers: { authorization: `Bearer ${apiKey}`, accept: 'application/json' },
    body: form, signal,
  });
  if (!response.ok) {
    const detail = await response.text().catch(() => '');
    const error = new Error(`Free Image to Text OCR failed (${response.status})`);
    error.provider = 'free-image-to-text'; error.status = response.status; error.body = detail.slice(0, 1200);
    throw error;
  }
  const data = await response.json();
  const text = String(data?.text || '').trim();
  if (!text) {
    const error = new Error('Free Image to Text returned no readable text');
    error.provider = 'free-image-to-text'; error.status = 422; throw error;
  }
  return { text, model: 'free-image-to-text', usage: { characters: Number(data.characters) || text.length, processingMs: Number(data.ms) || null }, raw: { characters: data.characters, ms: data.ms } };
}
