# Improvement 07 — Eino retrieval, budgets, and speech

This release strengthens existing Eino capabilities without introducing a paid
vector database or another provider dependency.

## Memory relevance

- Loads a bounded recent candidate set from the student's own `eino_memories`.
- Applies local Arabic/English relevance ranking when Chroma is not configured.
- If Chroma is configured, merges semantic candidates with the local candidate set
  and ranks them together; semantic results never cross the student scope.
- Returns no unrelated lexical memories for an informative query; stopword-only
  queries fall back to a small recent set.

## Academic retrieval

- Adds D1 FTS5 indexing for `eino_material_chunks` with insert/update/delete triggers.
- Migration `0041_eino_material_chunks_fts.sql` backfills existing chunks.
- Retrieval first uses FTS5 and keeps the bounded `LIKE` query as a compatibility
  fallback until the migration is applied or if an FTS operation fails.
- Final ranking boosts title/subject relevance, term coverage, phrase and proximity
  signals, and limits duplicate chunks from a single material.
- FTS5 improves token search over leading-wildcard `LIKE`, but adds index storage
  and writes on chunk inserts/updates/deletes; monitor D1 rows-written and index
  growth after rollout before treating it as a net cost reduction.
- All result queries remain restricted to the student's department and current
  semester (including semester-neutral chunks).

## Arabic handling

- Normalizes Arabic hamza/alef forms, diacritics, tatweel, and Arabic/Persian digits.
- Expands a bounded set of clitics, definite articles, common plural forms, and
  common taa-marbuta/haa OCR spelling variants. This is conservative term
  expansion, not full Arabic morphological analysis.

## Capability work-unit budgets

The existing `eino_quota_usage` table is reused; no additional budget table is
required. New `capability_day` buckets enforce both per-actor and global daily
limits. Units are intentionally resource proxies, not exact monetary billing:

- Text: approximately one unit per 4,000 context characters.
- Vision/OCR/STT: one unit per MiB of submitted image/file/audio data.
- TTS: one unit per input character (default daily ceilings: 2,000 per student, 200 per guest, 10,000 global). These conservative caps can be overridden per environment.

Limits are configurable through `EINO_<CAPABILITY>_DAILY_{STUDENT,GUEST,GLOBAL}_UNITS`.
The admin Eino monitor reports aggregate global daily usage only; individual
student or guest scope keys are never returned.

## TTS routing

- Mistral Voxtral TTS 3 is the primary route, using its documented Arabic voice ID
  `voice_479` (Maryam) by default.
- Groq Orpheus Arabic Saudi is a fallback only for requests within its documented
  200-character limit, and defaults to the `noura` voice.
- The endpoint now returns `audioBase64` and `contentType`, which the Flutter
  repository already understands. Previously, the Worker discarded provider audio
  bytes and returned only an audio URL, so the existing reader could receive no
  playable audio for these adapters.
- The previous Voxtral TTS 2 model remains supported when explicitly configured,
  but the default moves to Voxtral TTS 3.
- The registry now prefers Mistral before Groq for TTS because the currently listed
  per-character price is lower; this still uses paid APIs and is not a zero-cost
  guarantee. The daily character ceilings reduce exposure, and can be set to zero.

## Operational note

Apply migration 0041 to the D1 database before expecting FTS5 to be used. Until
then the Worker falls back to the existing bounded LIKE retrieval. No production
migration or deployment is performed as part of building this ZIP.

## References

- Cloudflare D1 FTS5 support: https://developers.cloudflare.com/d1/sql-api/sql-statements/
- Mistral Voxtral TTS 3 quickstart and response contract: https://docs.mistral.ai/studio/audio/text-to-speech/quickstarts
- Mistral audio pricing: https://docs.mistral.ai/inference/pricing
- Groq Orpheus Arabic limits and pricing: https://console.groq.com/docs/text-to-speech/orpheus

## Follow-up — student memory controls and history search

- Added an authenticated-only memory manager in the student Eino drawer.
- Students can list, create, edit, and delete their own memories from the UI.
- Added a student-scoped memory update endpoint. It verifies ownership before
  updating and refreshes the optional Chroma index; Chroma remains optional and
  D1 remains the source of truth.
- Added local title filtering for the loaded conversation history. It does not
  transmit search terms or conversation titles to another service.
- Existing automatic task classification and provider routing remain enabled;
  no manual model picker or local/offline model runtime is introduced.
