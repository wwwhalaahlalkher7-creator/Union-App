# Eino Academic & Research Update

## Included
- Strengthened Eino's academic tutoring instructions for step-by-step explanations, explicit assumptions, units/dimensions, quizzes, flashcards, and study plans.
- Added opt-in public research lookup for explicit web-research requests using keyless Wikipedia OpenSearch and Crossref APIs.
- Bounded external lookups with timeouts and result limits; only HTTPS source links are accepted.
- Research requests consume the regular Eino request quota before external lookups.
- Research results are passed to the model with source metadata and returned to the Flutter client for source chips.
- Added an optional `EINO_GROQ_ACADEMIC_MODEL` specialist route; it remains inactive unless configured.
- Improved source metadata display in the Flutter Eino conversation.

## Explicitly not included
- Local/offline model execution.
- Manual model selection UI.
- Paid search providers or new paid services.

## Validation
- `npm run check` in `services/api`: PASS.
- `node --test test/*.test.mjs` in `services/api`: PASS (13 tests).
- `python3 ci/backend_api_contract_check.py`: PASS.
- `python3 ci/portal_pwa_check.py`: PASS (33 assertions).
- Flutter analyze/tests were not run because Flutter/Dart SDK is unavailable in this environment.

## Notes
Research lookup is intentionally opt-in and only runs when the user explicitly asks Eino to search the web or find recent sources. Public sources are discovery references; Eino is instructed not to infer full paper contents from titles/metadata alone.
