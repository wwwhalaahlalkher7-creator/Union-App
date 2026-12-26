# Eino App Companion — implementation checkpoint

## Implemented
- Added `services/api/src/eino_app_guide.js` as the canonical server-side registry for supported student screens and a first small set of documented features.
- The guide exposes only registered screen IDs and feature IDs. The Worker injects the registry version, current screen, and supported guide catalogue into Eino's system context.
- The current screen is sent from the Eino entry source as a canonical `current_screen` ID; unknown IDs resolve to no current-screen context.
- Added the `show_feature_guide` action. The Worker resolves its title and steps from the canonical guide, never from model-authored free text. Unknown feature IDs and route targets are discarded.
- Flutter validates guide action IDs and bounds guide content (non-empty title, 1–8 steps) before displaying a numbered in-app guide.
- Existing `ShowcaseView` password-change tour remains available through the already registered account-settings route; this checkpoint does not simulate form entry or submit changes.
- Navigation and existing notification-read proposals still require an explicit in-app confirmation before execution. No destructive/send/publish tool is exposed by this action contract.
- Added a CI consistency check requiring backend screen IDs and Flutter route IDs to match exactly, and requiring every backend feature ID to be validated by Flutter.

## Deliberately not implemented yet
- Firebase AI SDK / Automatic Function Calling integration. Eino currently uses the server-side provider router and SSE contract. Introducing a direct Firebase AI client now would bypass or duplicate that routing, and needs a separate compatibility, Firebase project configuration, region, cost, and privacy review. This checkpoint keeps the existing provider-agnostic backend and establishes a constrained tool contract first.
- General-purpose mutating tools (delete, send, publish, account changes). They must be added individually with server-side authorization, immutable target binding, one-time confirmation tokens, expiry, and idempotency before exposure to the model.
- Full `ShowcaseView` tours for every feature. The guide currently displays numbered steps; only the existing password tour is an interactive spotlight.
- Automatic Function Calling without a manual loop. The current action contract is a constrained proposal/parser flow, not a claim that Firebase Automatic Function Calling has been integrated.

## Validation
- `node ci/eino_app_guide_actions_test.mjs` — passed (7 action-contract cases, 2 live-context cases, registry consistency).
- `node ci/eino_streaming_contract_test.mjs` — passed.
- `node ci/eino_reliability_check.mjs` — passed.
- `node ci/eino_catalog_context_check.mjs` — passed.
- Flutter/Dart analysis and Android build were not run because Flutter/Dart SDK is not available in this environment.
