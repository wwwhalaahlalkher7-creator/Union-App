# Improvement 15 — Eino App Guide, scoped app context, and confirmed actions (Phase E1)

## Scope

This is the first implementation slice of the Eino phase. It adds an application guide and a narrow, allow-listed action proposal flow. It does **not** implement streaming responses yet; streaming is kept as Phase E2 so the provider transport and mobile stream parser can be tested independently without destabilizing the current JSON chat contract.

## What changed

### 1. App Guide

`services/api/src/eino.js` now gives Eino the canonical in-app route map for the existing student application:

- Home, schedule, materials, downloads, media, student profile, notifications, engineering tools, marketplace, XP/progress, More, Settings, general chat, and feedback.
- The model is explicitly instructed not to invent screens or features outside that map.

The device-local timestamp is also included with the current screen context so time-sensitive timetable answers use the device's local clock rather than the Worker's UTC clock. Recent chat context is capped at 4,200 characters to stay below the current Worker request context ceiling.

### 2. Live data retrieval when relevant

The Worker loads a small, bounded data subset only when the user's message appears to ask about that category:

- Schedule: at most 42 active rows, restricted to the authenticated student's department and current semester.
- Notifications: at most 10 unread items, restricted to the authenticated student's notification targets and the same publication/expiry/preferences rules used by the student notifications API.
- Progress: XP total, derived level, started materials, and completed materials, all scoped to the authenticated student.
- Existing catalog and PDF material retrieval remains in place and continues to use the current department/semester restrictions.

Generic academic questions do not trigger these additional schedule, notification, or progress queries. The app does not expose student number, email, IP, or other account secrets to the model through this new context.

### 3. Allow-listed action proposals

The model may return a machine-readable `<EINO_ACTIONS>...</EINO_ACTIONS>` block. The Worker strips the block from the user-visible answer and only returns actions that pass a strict allow-list:

- `navigate` to an existing in-app route from the hard-coded list.
- `mark_notifications_read` for notification IDs that were just loaded from the authenticated student's unread notification list.

Unknown action types, external URLs, unsupported routes, invalid JSON, duplicate IDs, and IDs not found in that student's unread list are discarded. Only two actions and ten notification IDs at most can be returned in one response.

Every action is rendered as a proposal in the chat. The app shows an explicit confirmation dialog before either navigation or a state change. Mark-as-read uses the existing `/student/notifications/read` API path and therefore retains the existing backend student-ownership check; no new mutation endpoint was added.

### 4. Conversation continuity

Normal text turns are now appended to the existing Eino conversation history after a successful answer. Previously, the Flutter screen created conversations and could load their messages, but ordinary text turns were not appended from `_requestAnswer`; media generation already used the append method. Persistence errors are deliberately non-fatal and do not hide a successful assistant answer.

### 5. Flutter UI and localization

- `EinoRepository` parses the structured action list.
- `EinoMessage` can carry proposed actions.
- Eino displays action buttons below the relevant assistant message.
- All confirmation, execution, completion, and notification-count strings are localized in Arabic, English, and French.

## Files changed

- `services/api/src/eino.js`
- `apps/student/lib/data/repositories/eino_repository.dart`
- `apps/student/lib/features/eino/eino_screen.dart`
- `apps/student/lib/features/eino/eino_widgets.dart`
- `apps/student/lib/core/localization/app_localizations.dart`
- `apps/student/test/eino_app_guide_actions_test.dart`
- `apps/student/test/localization_test.dart`
- `ci/eino_app_guide_actions_test.mjs`
- `.github/workflows/ci.yml`

## Validation

Executed successfully in the available environment:

- `services/api`: `npm run check` (JavaScript syntax check for all API source files).
- `node ci/eino_app_guide_actions_test.mjs`: 7/7 action/context checks passed.
- Localization completeness check: 7 new keys × 3 locales passed.
- Full backend contract/security/integration batch from `.github/workflows/ci.yml`: passed, including schema validation, API route contracts, Eino provider matrix, quotas, FTS migration checks, PDF pipeline/indexing, Drive reconciliation, notification preferences, and observability checks.

Not executed because Flutter and Dart SDKs are unavailable in this environment:

- `flutter analyze`
- `dart format`
- `flutter test`
- Android/Windows builds

The new Flutter tests are included in the project but remain unexecuted here. The Worker integration tests use a bounded mock D1 interface; they do not replace a live D1 staging test.

## Dependency, schema, and deployment impact

- No Flutter package was added or removed.
- No `pubspec.yaml` or lockfile change was made.
- No D1 migration or schema change was made.
- No new endpoint was added; the existing notification read endpoint is reused.
- The Cloudflare Worker source changed, but it was not deployed.
- No external paid service or provider was added.

## Remaining work in the Eino phase

Phase E2 should implement true token streaming only after confirming provider stream support and fallback behavior. It should preserve the current JSON endpoint for older clients and add a separate streaming contract, including disconnect cancellation, provider fallback before the first token, usage/telemetry completion, and client parsing tests. Streaming is not claimed as complete in this E1 archive.
