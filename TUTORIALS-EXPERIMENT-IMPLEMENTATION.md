# Three tutorial experiments applied to Union-App

This change intentionally preserves the existing Eino architecture and adds the tutorial approaches alongside it for comparison.

## 1) Genkit Dart

Added an isolated runnable lab at `experiments/genkit_dart/`:
- Genkit Dart 1.x + Google GenAI plugin.
- `schemantic` typed tool inputs and generated schemas.
- `defineTool()` app-guide and deterministic engineering-calculation tools.
- Genkit's automatic tool-call loop through `toolNames`.
- A local CLI conversation loop.

It is intentionally not imported into the production Flutter app. The student app must not ship a Gemini API key, and the production Eino service currently runs on Cloudflare Workers/JavaScript. The experiment uses a developer-provided `GEMINI_API_KEY` only in a local environment. This makes the tutorial testable without exposing a provider secret in the APK or creating a second production AI backend.

## 2) ShowcaseView

Added `showcaseview: ^5.1.0` to the student app and applied its `ShowCaseWidget` / `Showcase` pattern to the real account-password form:
- Current password field.
- New password field.
- Confirmation field.
- Final change-password button.

The tour is started only when the route is opened with `?tour=password`. It explains the fields and the final action; it never fills credentials or submits the password change. Existing app-wide guided-tour code was left intact so the experiment can be compared without risking the existing onboarding flow.

## 3) Function calling into app navigation + guided action

Extended Eino's existing action envelope with one tightly bounded case:
- `navigate` to `account-settings`.
- Optional `guide: true` only for that destination, which opens `/account-settings?tour=password`.

The backend action parser still allowlists destinations. The Flutter client validates the action and asks the user to confirm before navigating. Arbitrary URLs, unknown routes, and arbitrary guided-tour targets remain rejected. Existing notification-read actions are unchanged.

## Validation

- `node --test services/api/test/eino_action_proposals.test.mjs` — PASS.
- `npm --prefix services/api run check` — PASS.
- `python3 ci/backend_api_contract_check.py` — PASS.
- Flutter/Dart analyze and tests could not be run in this environment because the Flutter/Dart SDK is unavailable. Run `flutter pub get`, then `flutter analyze` and the relevant student tests in a Flutter-enabled environment.
- Genkit experiment generation requires `dart pub get` and `dart run build_runner build --delete-conflicting-outputs` inside `experiments/genkit_dart/`.
