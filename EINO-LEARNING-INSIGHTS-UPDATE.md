# Eino Learning Insights Update

## Included
- Adds deterministic, explainable learning insights to `GET /api/v1/eino/learning/progress`.
- Classifies scored topics as strong, developing, or needing review; topics without scores remain in progress.
- Calculates a recent-vs-previous quiz score trend when enough attempts exist.
- Returns prioritized study recommendations without inferring sensitive traits.
- Adds `POST /api/v1/eino/learning/remedial-quiz`, which creates a student-private retry quiz from previously missed or unanswered questions, optionally filtered by subject/topic.
- Exposes insights and one-tap remedial quiz actions in the student Learning Hub.
- Hardens quiz submission so null, negative, or out-of-range answer indices cannot accidentally be scored as option zero.

## Data and security
- No schema migration is required; insights are derived from existing learning events, quizzes, and attempts.
- Queries are scoped to the authenticated student. Client-supplied student IDs are ignored.
- Remedial quizzes are saved under the authenticated student's ID and contain no answer keys in the response.
- No production database changes or deployment were performed.

## Validation
- `node --check services/api/src/eino.js`
- `node --check services/api/src/index.js`
- `node --test services/api/test/eino*.test.mjs` (10 tests passing)
- Flutter Analyze/tests were not run because Flutter/Dart SDK is unavailable in this environment.
