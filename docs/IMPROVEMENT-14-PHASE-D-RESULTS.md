# Improvement 14 — Phase D Results

**Scope:** navigation behavior, media interactions, content-detail presentation, and selective screen-capture protection.

**Baseline:** `Union-App-phase-C.zip`  
**Status:** implementation completed in source; Flutter/Dart and native platform build verification remains pending.

## What changed

### 1. Context-aware bottom navigation visibility

- Student app: auto-hide is enabled only for `/home`, `/media`, `/materials`, `/downloads`, `/schedule`, and `/notifications` (including their descendant routes).
- Compact admin layout: bottom navigation follows the same down/up scroll behavior. The wide navigation rail is unchanged.
- Navigation hides only when vertical scrolling moves down beyond 48 logical pixels; it returns on upward scrolling, near the top, or after 900 ms idle.
- Navigation remains visible while the keyboard is open and on focused/form routes.
- Both implementations animate their height instead of overlaying page content. The animation is disabled when the operating system requests reduced motion.

### 2. Media-card Hero transition

- A stable Hero tag is derived from content type and content ID, avoiding collisions between news, achievements, and activities.
- The media-card cover transitions into the expanded cover of the matching detail page.
- Fallback/empty images do not create Hero elements.
- Hero motion is disabled when reduced motion is requested.

### 3. Double-tap Like

- Tapping the media image opens its detail page.
- Double-tapping the image likes the content.
- Double-tapping an already-liked item does not send an unlike request; the existing explicit like button retains its toggle behavior.
- The image action has localized Arabic, English, and French accessibility/tooltip hints.

### 4. Sliver-based content details

- The media detail page now uses a pinned `SliverAppBar` with a 224 px expanded cover and parallax collapse.
- The first image is used as the cover; remaining images stay in the gallery.
- Existing title, body, event metadata, achievement highlights, like action, and comments remain in the detail content.

### 5. Conditional password screenshot/recording blocking on Android student app

- `ScreenPrivacy` remains a reference-counted wrapper using a MethodChannel and supports an explicit `enabled` condition.
- Android `MainActivity` applies `WindowManager.LayoutParams.FLAG_SECURE` only while at least one password field is revealed in plaintext.
- The condition is applied on login, registration, password recovery, and account password-change screens; hiding every password field immediately releases the capture block.
- Student profile, Eino, educational content, and other non-password pages remain capturable.
- Nested active password screens do not prematurely clear the secure flag while another enabled password screen remains mounted.
- Native protection is best-effort and Android-only.

### 6. Compact admin navigation policy testability

- Extracted the hide threshold/direction decision into `apps/admin/lib/src/navigation_visibility_policy.dart`.
- Added unit tests for the down-scroll threshold and keyboard/up-scroll/non-compact exclusions.

## New tests added

Student:
- `test/media_hero_test.dart`
- `test/navigation_visibility_policy_test.dart`
- `test/screen_privacy_test.dart`

Admin:
- `test/navigation_visibility_policy_test.dart`

These tests are committed to the source tree but **were not executed** because Flutter/Dart SDKs are unavailable in the current environment.

## Files changed

- `apps/admin/lib/src/shell.dart`
- `apps/admin/lib/src/navigation_visibility_policy.dart` (new)
- `apps/admin/test/navigation_visibility_policy_test.dart` (new)
- `apps/student/android/app/src/main/kotlin/com/leoassociation/app/MainActivity.kt`
- `apps/student/lib/app/router.dart`
- `apps/student/lib/core/localization/app_localizations.dart`
- `apps/student/lib/features/news/content_detail_screen.dart`
- `apps/student/lib/features/news/content_detail_widgets.dart`
- `apps/student/lib/features/news/media_card.dart`
- `apps/student/lib/features/news/media_hero.dart` (new)
- `apps/student/lib/shared/utils/navigation_visibility_policy.dart` (new)
- `apps/student/lib/shared/widgets/screen_privacy.dart` (new)
- `apps/student/lib/shared/widgets/trinex_shell.dart`
- `apps/student/test/media_hero_test.dart` (new)
- `apps/student/test/navigation_visibility_policy_test.dart` (new)
- `apps/student/test/screen_privacy_test.dart` (new)

## Dependencies and backend

- No new package was added.
- Student/admin `pubspec.yaml` and student `pubspec.lock` are unchanged.
- No Worker/API/service or database migration files were modified.
- No paid service or remote dependency was introduced.
- `dist` is byte-for-byte unchanged relative to Phase C after rebuilding.

## Verification performed

| Check | Result |
|---|---|
| `npm run build` | Passed |
| Node CI scripts | 16 passed |
| Python CI scripts (excluding the metadata-mutating `sync_release_metadata.py`) | 35 passed |
| Website `dist` compared with Phase C | No differences |
| Dependency manifests/lockfiles compared with Phase C | No differences |
| Services/API and migration directories compared with Phase C | No differences |

## Verification still required

The environment has no Flutter or Dart executable. Before calling this phase release-ready, run in a Flutter-capable environment:

1. `dart format --output=none --set-exit-if-changed` on the changed Dart files.
2. `flutter analyze` for both `apps/student` and `apps/admin`.
3. `flutter test` for both apps, including the four new test files.
4. Android debug/release builds, including Kotlin compilation of `MainActivity`.
5. Device checks: keyboard open/close, nested scrolling, back navigation, reduced-motion setting, double-tap like idempotency, Hero transition with missing/slow images, and FLAG_SECURE on protected vs public routes.
6. Admin compact phone/tablet layouts and wide navigation rail.

## Deferred items

- The `pinput` candidate was not installed or evaluated. Per the agreed process, it requires a Flutter-capable isolated experiment and a measured comparison against the existing OTP UI before any production dependency decision.
- The admin package in the supplied archive has no Android or Windows runner directories, so native screenshot blocking was not added to admin. Compact admin navigation behavior is implemented; native admin capture protection needs the actual platform runner sources.
- No objective performance numbers are claimed yet; these UI changes require real-device measurements and interaction testing.
