# Improvement 16 — Phase E2: Eino text streaming

## What changed

- Added `POST /eino/chat/stream` as a Server-Sent Events endpoint. The existing `POST /eino/chat` JSON contract remains unchanged.
- Added streaming adapters for Mistral, Groq and the optional Free.ai route using the existing provider registry and Worker-held credentials.
- Added a bounded provider preflight: retryable provider failures can fall through to the next configured provider before the first text delta is sent. The Eino handler now leaves the model unspecified unless the client explicitly selected one, so the default path is not accidentally pinned to the first provider and failover remains available. Once text is visible, the server does not switch providers mid-answer; it emits a retryable stream error instead of repeating or rewriting already-shown content.
- Kept compatibility with gateways that reject the `stream` request flag: the same provider is retried using its regular JSON response and the complete answer is delivered as a single delta. This path remains buffered, not incremental.
- Added SSE events: `start` (provider/model metadata), `delta` (visible text only), `done` (authoritative sanitized message, citations and allow-listed actions), and `error` (safe retryable failure). Private `<EINO_ACTIONS>` metadata is withheld from visible deltas, including when the marker is split across token chunks.
- Added a Flutter streaming client and incremental chat rendering. The UI stops showing the typing bubble after the first token, keeps a stable message identity while text updates, and only saves a completed answer to conversation history.
- Added a compatibility fallback to the old JSON endpoint only when the new stream endpoint returns HTTP 404 (older deployed Worker). It does not regenerate the answer after any partial streamed text.
- Cancels the in-flight stream when the Eino screen is disposed, avoiding continued provider work after the user leaves the chat.
- Added `ci/eino_streaming_contract_test.mjs` and wired it into the backend CI contract checks.

## Provider and failure behaviour

1. Mistral, Groq and Free.ai are selected in the existing capability registry order.
2. Retryable connection/status failures are retried once for that route; the router may then move to the next configured route before the first visible token.
3. A provider stream that fails after output starts produces an `error` event. The client removes the incomplete bubble and offers the existing retry path. It does not silently append a second provider's answer.
4. JSON-only gateways are supported as a buffered single-delta fallback. To obtain visible incremental output, the configured gateway must return `text/event-stream` chunks.
5. Usage quotas, context retrieval, academic source attribution, action validation and privacy-preserving telemetry remain on the same Worker path.

## Validation performed

- `npm --prefix services/api run check` — passed (Worker JavaScript syntax).
- All `ci/*.mjs` scripts — passed, including streaming provider contract tests (5/5 assertions/scenarios).
- All `ci/*.py` scripts — passed, including API contract audit and project/release verification.
- Streaming mock coverage: retryable Mistral failures fall back to Groq before output; Groq deltas are parsed incrementally; a JSON-only provider response remains compatible; private action envelopes are never exposed in user-visible deltas; a regression assertion verifies that the default Eino handler preserves the full provider fallback chain.
- No new Flutter or Worker package dependencies were added. No D1 migrations, schema changes, or production deployments were performed.

## Not validated in this environment

- Flutter SDK/Dart SDK are not installed here, so `dart format`, `flutter analyze`, `flutter test`, Android APK build and Windows build were not run. The updated Flutter code must pass the repository's Flutter CI before release.
- Provider tests use mocked fetch responses. A real Mistral/Groq/Free.ai integration smoke test is still required after deploying the Worker, to confirm each configured account currently returns SSE and that first-token latency is improved.
- Cloudflare production buffering and end-to-end cancellation behaviour should be confirmed against the deployed Worker and real Android devices.

## Change boundaries

- No new packages.
- No D1 or R2 schema changes.
- No admin app feature changes.
- No production Worker deployment, app release, or secret changes.
