# Eino Advanced Learning & Engineering Lab

## Delivered
- Adaptive PDF quiz difficulty (`adaptive`) selected from the authenticated student's latest five quiz scores, optionally scoped to the requested subject. The resolved difficulty and explanation are returned with the generated quiz.
- Adaptive next-difficulty guidance is included in quiz submission results and the learning progress response.
- A deterministic personal study path is derived from recorded topic mastery and exposed through the learning progress API. Each topic receives a transparent three-step path for foundation, guided practice, challenge, or maintenance.
- Engineering Lab API and student UI for Newton's second law, Ohm's law, density, constant-acceleration displacement, 2D vector resultant, and supported unit conversions.
- Engineering calculations validate numeric bounds, reject division by zero and incompatible units, and use no dynamic code evaluation.

## API
- `GET /api/v1/eino/learning/progress` now includes `studyPlan` and `adaptiveDifficulty`.
- `POST /api/v1/eino/engineering/calculate` accepts a calculation `mode` and bounded numeric inputs.
- `POST /api/v1/eino/quizzes/generate-from-file` accepts `difficulty=adaptive`.
- Quiz submission includes a `nextDifficulty` recommendation.

## Data and safety
- No database migration is required; plans and adaptive difficulty are derived from existing student-owned quiz attempts and learning events.
- All endpoints require authenticated student context; student identifiers are never accepted from the client.
- Engineering calculations are deterministic and do not call an AI provider.
- No local/offline model execution or manual model selector was added.
- No production deployment, production migration, or backend version change was performed.

## Validation
- `npm --prefix services/api run check` — PASS.
- `node --test services/api/test/*.test.mjs` — 24 tests PASS.
- `python3 ci/backend_api_contract_check.py` — PASS (64 required routes; 73 Flutter paths).
- Flutter Analyze / Flutter tests were not run because the Flutter/Dart SDK is unavailable in this environment.
