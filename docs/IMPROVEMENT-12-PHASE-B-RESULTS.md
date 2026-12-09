# IMPROVEMENT-12 — Phase B Results

**Project:** TRINEX / Union-App  
**Scope:** Student Flutter app + Admin Flutter app  
**Baseline:** `Union-App-phase-A.zip`  
**Status:** Implemented in source archive; Flutter/Dart verification remains pending.

## Summary

Phase B focused on shared UI behavior and reusable patterns rather than adding third-party dependencies. The work covers four areas:

1. Consistent transient feedback for success, information, warning, error and progress states.
2. Reusable, screen-shaped loading skeletons in both Flutter apps.
3. A wider, replayable student guided tour that introduces more of the existing app.
4. Selective haptics and reduced-motion-aware interaction feedback.

## 1. Unified feedback

### Student app

Added `apps/student/lib/shared/widgets/app_feedback.dart` with `AppFeedback.show`, `progress` and `hide`. The component uses the active color scheme, distinct icons and durations for feedback severity, and optional actions. Field-level validation remains inline rather than being moved into transient messages.

Adopted it in the main flows touched in this phase, including:

- Material/PDF opening and batch/single download outcomes in `features/materials/materials_screen.dart`.
- Download availability feedback in `features/materials/downloads_screen.dart`.
- Notification-preference save, deferred reminder-sync and error outcomes.
- Feedback submission success/failure.
- Like-action errors in content details and media cards.
- Account-update errors and update-check results.

This is a progressive migration; unrelated and feature-specific SnackBars elsewhere in the student app were not mass-replaced without reviewing their context.

### Admin app

Added `apps/admin/lib/src/design_system/app_feedback.dart` with the same severity model and behavior, using the admin app's own package boundary.

Migrated direct SnackBar usage in the reviewed admin feature pages to the shared surface, including notifications, content, academic management, users, settings, account, analytics, Eino monitoring, marketplace exams and feedback moderation. A scan of `apps/admin/lib/src` found only the SnackBar implementation inside the new helper; no feature page continues to create a direct SnackBar in that tree.

## 2. Reusable loading skeletons

### Student app

Extended `shared/widgets/list_skeleton.dart` with specific shapes:

- `MaterialRowSkeleton`
- `ScheduleRowSkeleton`
- `ContentCardSkeleton`
- `ProfileHeaderSkeleton`
- `SettingsGroupSkeleton`

Applied them to material lists, schedule, content feeds, downloads, public student profiles, notification preferences and system-information sections. The placeholders retain the expected geometry of the screen instead of showing a generic spinner for the initial load.

### Admin app

Added `design_system/admin_skeletons.dart` with static `AdminListSkeleton` and `AdminTableSkeleton`. Static blocks are intentional on administration screens to avoid introducing additional animation work.

Applied them to content management, notifications, student/staff lists, settings, analytics, Eino monitoring, feedback moderation, academic lists and marketplace exams. When data already exists during refresh, the existing content remains visible and a small progress indicator is retained rather than replacing the page with a skeleton.

## 3. Guided tour expansion

Extended the existing student tour from the primary navigation and Eino introduction to **11 steps**:

1. Home
2. Schedule
3. Materials
4. News/media
5. More
6. Notifications
7. Offline downloads
8. Engineering tools
9. Student marketplace
10. Settings
11. Eino

The new service steps use GlobalKeys attached to the real More-screen cards. They explain where each service is found without forcing the student to navigate away mid-tour. The More screen also now includes a replay card. Replay resets the current student's existing account-scoped completion/pending flags and returns to Home to start the tour again. Guests receive an informational prompt and do not gain a tour state.

Added Arabic, English and French translations for all new tour titles, descriptions and replay messages. Added localization assertions for those keys.

## 4. Haptics and interaction feedback

Added `shared/widgets/app_haptics.dart` with a small vocabulary (`selection`, `light`, `success`) that relies only on Flutter's existing platform channels.

Applied haptics selectively:

- Like, unlike, comment, reply and success feedback.
- Successful download completion.
- More-screen service cards and the replay action through an opt-in `AppCard.hapticOnTap` flag.

The default for `AppCard` remains no haptic, so the change does not cause every card tap to vibrate. The pressed scale animation now respects `MediaQuery.disableAnimations`; the ShimmerBox animation also respects both reduced-motion preference and `TickerMode`. The animated action-feedback overlay is suppressed when reduced motion is enabled.

## 5. Tests added

- `apps/student/test/app_feedback_test.dart`: verifies the shared feedback surface, skeleton renderability and the 11-step tour/unique anchors.
- `apps/admin/test/admin_feedback_test.dart`: verifies admin feedback rendering and admin skeleton renderability.
- `apps/student/test/localization_test.dart`: verifies the newly added guided-tour strings exist across supported locales.

These Dart tests were added but were not executed in this environment because Flutter and Dart SDKs are unavailable here.

## 6. Dependency and backend impact

- No package was added or removed.
- No `pubspec.yaml` or lockfile was changed.
- No Worker, API contract, database schema or migration was changed.
- No deployment or release was performed.
- No third-party service or paid service was introduced.

## 7. Verification performed

| Check | Result |
|---|---|
| `npm run build` | Passed |
| Python CI scripts in `ci/` (excluding the release-metadata mutation script) | 35/35 passed |
| Node CI scripts in `ci/` | 16/16 passed |
| Named `npm run check:*` scripts | 17/17 passed |
| Relative Dart import target audit | 0 missing relative imports |
| Flutter/Dart analyzer, formatter, widget tests and Android/Windows builds | Not run: SDK unavailable |

The Node/Python checks validate the web, backend, Worker and existing repository contracts. They do **not** replace Flutter analysis, formatting, widget tests or platform builds.

## 8. Required verification before release

Run locally or in a Flutter-enabled CI runner:

```bash
cd apps/student
flutter analyze --fatal-infos
dart format --output=none --set-exit-if-changed lib test
flutter test

cd ../admin
flutter analyze --fatal-infos
dart format --output=none --set-exit-if-changed lib test
flutter test
```

Then build the Android student and admin apps, and the Windows admin app if it is part of the release target. Resolve any Dart analyzer, format, test or platform-build issue before merging or publishing.

## Changed-area index

**Student:** `core/localization/app_localizations.dart`; settings, schedule, notification preferences, news/content details, media cards, More, onboarding tour, materials, downloads, content lists, feedback, student profile and system screens; shared AppFeedback, AppHaptics, AppCard, ActionFeedback, animated download button, list skeletons, responsive shimmer and TRINEX shell; tests for feedback and localization.

**Admin:** new feedback and skeleton design-system widgets; content, notifications, users, settings, account, analytics, Eino monitor, marketplace exams, moderation and academic feature pages; a new widget test for feedback/skeleton behavior.
