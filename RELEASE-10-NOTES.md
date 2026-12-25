# Union-App — Release 10: Academic Experience

## Scope

This release completes the planned academic-experience improvements:

1. A subject workspace that brings together the subject's study files, previous exams, saved files, schedule entries, progress, source freshness, and an Eino entry point.
2. Optional weekly local lecture reminders, scheduled for ten minutes before each lecture.
3. Student notification preferences for general announcements, news, events, achievements, academic updates, and lecture reminders.

## Student experience

- Subject groups in the materials screen link to a dedicated subject page.
- Schedule entries with a subject ID link to the same page.
- The subject page filters downloaded files to the current subject and opens valid local PDFs when available.
- Eino opens with a subject-focused prompt. The student can edit it before sending.
- Notification category preferences are saved to the student account and applied to in-app notification listings and pending push deliveries.
- Existing broadcast categories remain enabled by default. Lecture reminders are opt-in.

## Local reminder behavior

- Android local notifications are used; no external scheduling service or location permission is required.
- The device's IANA time zone is read natively and used for weekly recurrence.
- Reminders use Android's inexact allow-while-idle scheduling to avoid requesting exact-alarm permission. Android may therefore delay delivery under power-management conditions; the reminder is not guaranteed to fire at the exact minute.
- A schedule refresh synchronizes pending reminders. After a timetable change, the student should open or refresh the schedule screen for the device's local reminders to be updated. Disabling reminders cancels them locally without requiring a timetable/network fetch.
- Reminders are cancelled during logout on the current device.

## Backend and migration

- Added `services/api/migrations/0043_student_notification_preferences.sql`.
- The migration creates `student_notification_preferences`, keyed to the student with `ON DELETE CASCADE`.
- New API routes:
  - `GET /api/v1/student/notification-preferences`
  - `PATCH /api/v1/student/notification-preferences`
- The dispatcher skips pending push deliveries for categories the student has disabled. Re-enabling a category does not replay old notifications; it applies to future notifications.
- Apply migration `0043` before deploying the updated Worker. No migration was applied to production as part of this code change.

## Validation performed

Passed local CI and static/integration checks, including:

- Backend JavaScript syntax.
- Backend schema validation: 43 migrations, 60 tables, 195 indexes; foreign keys valid.
- Backend API integrity and contract checks.
- Admin app contract checks.
- Notification preference defaults, category filters, account isolation, and push opt-out checks.
- Academic experience integration checks (22 subject routes, repository and preference-update wiring, reminder planner and local-cancellation wiring, Android manifest, localization keys).
- Eino, Drive/D1, PDF indexing, notification dispatch, observability, cache, PWA, web security, and release checks.

Flutter SDK, Dart SDK, and Wrangler were not available in the editing environment. `flutter analyze`, `flutter test`, APK build, and `wrangler deploy --dry-run` therefore remain to be run in CI or an equipped release environment.

## Versioning and deployment

- Application version remains `2.0.4+3`.
- No production deployment was performed.
- Deploy the backend migration before relying on the new notification-preferences routes; then publish the updated Android application.

## Eino learning tools extension (2026-12-25)

- Added persistent per-student learning activity tracking with topic summaries, study minutes, quiz scores, and activity history.
- Added saved interactive quizzes (1–40 questions), ownership-scoped listing, answer submission, automatic scoring, and review explanations.
- Added a safe arithmetic verification endpoint supporting decimal arithmetic, parentheses, unary signs, and exponentiation. It does not use `eval` or execute user-supplied code.
- Added authenticated Markdown export for an owned Eino conversation.
- Added Flutter repository methods for progress, activity logging, quiz persistence/submission, and arithmetic verification.
- Added migration `0050_eino_learning_tools.sql`.
- Manual model selection and local/offline model execution remain intentionally out of scope.
