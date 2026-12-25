# Enio Next — Usage and Provider Efficiency

## User-facing unit policy

- Registered student: 150 units per UTC day.
- Guest: 20 units per UTC day.
- Burst protection: 20 units per 10-minute bucket.
- Search/retrieval: 0 additional user units. The answer-generation request remains a normal chat request.
- Voice turn: 1 unit for the generated answer. STT and TTS are free sub-steps and remain protected by provider-side capability budgets.
- Image understanding: 2 units.
- PDF/document analysis: 2 base units, with automatic increments for large files (up to 5 units).
- Long summaries: 2 base units, with automatic increments based on text length (up to 6 units).
- Image generation: unavailable and removed from the student UI for now.
- No user-facing economy modes or extra settings are introduced.

## Automatic calculation

`calculateEinoUserUnits` determines the charge on the server from the operation and input size. The client cannot submit a desired unit cost. Text requests cost at least one unit and scale by the combined message/context length (one unit per 8,000 characters), with an automatic complexity increment for explicitly detailed or multi-step work (capped at five). Search is not charged separately. Provider work budgets remain separate from user units and continue to protect upstream capacity.

## Provider-cost reduction

- Context whitespace is compacted without rewriting code, equations, or user wording.
- The app sends a smaller recent-history window (3,600 characters instead of 4,200).
- Output-token budgets adapt to the request: 650 for ordinary questions, 1,000 for technical/academic requests, and 1,400 when detailed step-by-step output is explicitly requested.
- Existing capability-specific provider budgets, provider failover, circuit breakers, and telemetry remain active.
- Academic PDF retrieval is an internal retrieval step and does not add a separate user-unit charge. The generated answer still consumes its normal chat unit.
- Provider failures and pre-provider budget rejections refund the user's reserved units. A reservation object prevents duplicate refunds within the request lifecycle. Free sub-steps still count against a separate 20-request/10-minute anti-abuse guard.

## Important scope notes

- The current codebase has local academic-material retrieval, not a configured external web-search provider. This change makes retrieval free in the user-unit model; it does not claim to add internet search.
- STT/TTS are treated as sub-steps of a single voice turn. The chat answer is the one billable unit. Provider-specific STT/TTS capability budgets still cap upstream use.
- Semantic answer caching and cross-student response reuse were not enabled because safe cache eligibility and privacy boundaries need a separate design. No private conversation content is shared between students.
- The global user-unit ceiling is raised to 150,000; actual upstream capacity is still constrained by the lower capability-specific global provider budgets and configured provider quotas.

## Validation

- Backend JavaScript syntax: PASS.
- Eino quality and unit-budget tests: PASS.
- Provider routing/fallback matrix: PASS.
- Streaming contract: PASS.
- Reliability, PDF RAG, PDF indexing, relevance ranking, upload queue: PASS.
- Provider configuration and admin monitoring contracts: PASS.
- Backend schema/API integrity/contracts and final release checks: PASS.
- PDF pipeline integration test: fails identically on the untouched baseline archive (`processed` expected 1, actual 0); this is pre-existing and unrelated to the unit-policy changes.
- Flutter/Dart SDK was unavailable in the environment, so Flutter analyze/test and APK build were not run.

## Release metadata

No app or backend version number was changed. No database migration was added.
