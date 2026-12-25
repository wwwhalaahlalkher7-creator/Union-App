# Eino — PDF-to-Quiz update

- Added authenticated `POST /api/v1/eino/quizzes/generate-from-file` for PDF uploads (20 MB maximum).
- Extracts PDF text through the configured OCR provider, then asks the configured text-model router to generate 5–20 multiple-choice questions grounded only in extracted text.
- Supports easy, medium, hard, and mixed difficulty; validates generated JSON, requires four distinct options and one valid correct index, and rejects insufficient/invalid output.
- Saves generated quizzes to the student's own quiz records. Correct answers remain server-side and are not returned by the generation endpoint; grading remains server-authoritative.
- Added a Learning Hub flow to choose question count/difficulty, select a PDF, generate and save the quiz, then launch the existing interactive quiz UI.
- No migrations, paid services, manual model selection, local/offline model runtime, production deployment, or backend version changes.

## Validation

- `node --test test/eino_math_engine.test.mjs test/eino_research.test.mjs test/eino_quiz_from_pdf.test.mjs`: 7/7 passed.
- `npm run check` in `services/api`: passed (all API source JavaScript syntax checks).
- `node ci/eino_streaming_contract_test.mjs`: 6/6 passed.
- `node ci/eino_reliability_check.mjs`: passed.
- Flutter Analyze/build were not run because Flutter SDK is unavailable in this environment.
