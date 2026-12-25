# Backend

Cloudflare Worker + D1 API for the association application.

## Eino provider architecture

Eino is capability-first and routes each task through providers that explicitly advertise support for that capability.
Provider selection is handled by `src/providers/registry.js` and routes each
capability through providers that explicitly advertise support for it.

Current provider configuration:

- `cloudflare`: primary private-data text provider through the native Workers AI binding (no provider API key).
- `groq`: text/vision/STT/TTS provider with Whisper Large V3 Turbo and Orpheus Arabic; private-data eligibility requires account ZDR confirmation via `EINO_GROQ_ZDR_CONFIRMED=true`.
- `free.ai`: internal/public-only media and text fallback; never receives private data.
- `openrouter`: optional public-only `openrouter/free` route with per-request ZDR and no-data-collection filters.
- `gemini`: optional public-only Free-tier route; may be used by Google for product improvement.

Current capability chains:

- Private text: Cloudflare Workers AI GLM-4.7-Flash → Groq GPT-OSS 120B only when Groq ZDR is confirmed.
- Public text may additionally fall back to Free.ai, OpenRouter Free Router, and Gemini Free tier.
- Vision: Groq Qwen 3.8 27B → Free.ai (Free.ai is excluded from private data).
- OCR: Free.ai only for non-private material; page-scoped OCR fails closed until a provider with verified page selection is configured.
- STT: Groq Whisper Large V3 Turbo → Free.ai for non-private audio.
- TTS: Groq Orpheus Arabic → Free.ai.

The router selects by capability first and only uses a fallback when the selected provider reports a retryable failure. Provider credentials are never sent to Flutter.

`POST /eino/chat/stream` uses SSE for incremental chat output while `POST /eino/chat` remains available for JSON compatibility. Streaming tries the configured provider chain until the first text delta; after any delta is exposed, a mid-stream provider failure is returned as a stream error rather than switching providers and duplicating a partial answer. Providers/gateways that reject streaming but accept ordinary chat may return a buffered JSON answer as one delta.

Embeddings remain separately configurable through `EINO_EMBEDDING_BASE_URL`, `EINO_EMBEDDING_API_KEY` and `EINO_EMBEDDING_MODEL`.

## Memory

Student-owned Eino memory is stored canonically in D1. Semantic indexing is
optional through Chroma and a separately configured embedding provider. If the
embedding/Chroma path is unavailable, Eino safely falls back to the D1 memory
records.

## Local environment

For local Worker secrets, copy `services/api/.dev.vars.example` to `services/api/.dev.vars` and replace the placeholders. The file is ignored by Git and must never contain values that are committed to the repository.

## Source layout

`src/index.js` هو router وWorker entry point فقط. منطق الـAPI موزع على modules بحسب النطاق:
`core.js`, `auth.js`, `public.js`, `student.js`, `academic.js`, `interactions.js`,
`media.js`, `admin.js`, `eino.js`, و`drive.js`.

عند إضافة endpoint جديد، سجّل route في `index.js` وضع handler في module مالك للنطاق.


## تكاملات Google Apps Script

يستخدم Worker مشروعين مستقلين تمامًا من Google Apps Script:
- **TRINEX Drive**: فهرسة المواد الدراسية وحذف ملفات Drive وتسجيل الفتحات.
- **TRINEX Gmail**: إرسال رسائل استعادة كلمة المرور، مع قابلية إضافة خدمات بريد مستقبلًا.

هذا الفصل مقصود حتى لا يؤثر تعطل البريد على Drive أو العكس.

### استعادة كلمة المرور

يضبط Worker:
- `GOOGLE_APPS_SCRIPT_GMAIL_URL` كرابط Web App لمشروع TRINEX Gmail، ويُحقن وقت النشر من GitHub Secret.
- `GOOGLE_APPS_SCRIPT_GMAIL_TOKEN` كـ secret، وتكون قيمته نفسها في Script Property باسم `EMAIL_API_TOKEN`.

رمز الاستعادة صالح لمدة 10 دقائق، ويُخزن في D1 كـ hash فقط، مع حد أقصى 5 محاولات. بعد نجاح الاستعادة تُبطل جلسات الطالب السابقة.

### المواد الدراسية

يضبط Worker:
- `GOOGLE_APPS_SCRIPT_DRIVE_URL` كرابط Web App لمشروع TRINEX Drive، ويُحقن وقت النشر من GitHub Secret.
- `GOOGLE_APPS_SCRIPT_DRIVE_TOKEN` كـ secret، وتكون قيمته نفسها في Script Property باسم `API_TOKEN`.

مشروع Drive يستخدم `ROOT_FOLDER_ID` للوصول إلى مجلد المواد، و`STATS_SHEET_ID` اختياري لإحصائيات فتح الملفات.
