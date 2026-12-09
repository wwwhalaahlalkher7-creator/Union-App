# IMPROVEMENT-19 — GitHub Actions failure fixes

**Repository:** `wwwhalaahlalkher7-creator/Union-App`  
**Baseline:** `main` at `226512c8d2be8347b37d5e244361d1b8fed9d72a`  
**Scope:** latest Student CI and TRINEX Admin CI failures, plus prevention for the previously observed breaking `file_picker` major-update PRs.

## Latest failed runs inspected

- CI #300 — run `48322117454` — failed in `Flutter Analyze, Test & Main Artifacts` at `Analyze`. The change detector and backend/website jobs completed; the backend validation/deployment and website build succeeded. Flutter Test and subsequent build/verification steps were skipped because analysis failed.
- TRINEX Admin CI #19 — run `48322117700` — failed in `Analyze and test` at `Static analysis`. Format passed; unit/widget tests and Android/Windows builds were skipped because the verify job failed.

Both runs were triggered by commit `226512c8d2be8347b37d5e244361d1b8fed9d72a`.

## Source errors fixed

### Student app

1. Imported the shared `ApiException` definition in Eino, fixing the missing type and invalid `statusCode` type-check.
2. Copied the streamed `EinoChatResponse?` into a local final value before using it. This permits Dart flow promotion after the stream callback mutates the captured nullable variable.
3. Removed `const` from the vision prompt `InputDecoration` because its localized hint is resolved at runtime.
4. Updated `RecorderSettings.iosEncoderSetting` to `iosEncoderSettings`, the API name in `audio_waveforms` 3.0.0.
5. Changed the More screen's `_MoreItem` collection from `const` to `final`; several entries hold runtime `GlobalKey` references used by the guided tour.
6. Imported `responsive_content.dart` directly in the schedule screen, where `ShimmerBox` is used. Imports inside `list_skeleton.dart` are not re-exported to consumers.
7. Added the missing `DesignTokens.space10` spacing token referenced by the schedule skeleton.
8. Removed invalid const construction from the notification-preferences, public-profile and system loading `ListView`s.
9. Imported `ScrollDirection` from `package:flutter/rendering.dart` in the student shell.
10. Removed the invalid const `MaterialApp` wrapper from the student skeleton widget test.

### Admin app

1. Imported `ScrollDirection` from `package:flutter/rendering.dart` in the admin shell and navigation policy.
2. Added the same import to the navigation-policy test, which directly refers to `ScrollDirection`.
3. Removed the non-constant `Expanded`/`ListView` const wrapper from the academic-page loading state while keeping constant leaf widgets.
4. Removed the invalid const `MaterialApp` wrapper in the admin skeleton widget test.

## Dependabot safeguards

Two older failed PR runs (`45547958523` and `45549297026`) were for major `file_picker` updates. Those PRs (#29 and #32) are now closed; the failures came from the breaking removal of `FilePicker.platform` in the newer major package lines, not from the current main dependency versions. Added a Dependabot ignore rule for `file_picker` major updates in both Flutter apps. Minor and patch updates remain enabled.

## Failure not fixable in application source

Dependabot run `48229377114` failed inside GitHub's Dependabot updater, with package-metadata parsing errors followed by `Passed nil into T.must` in `Dependabot::Dependency#requirements_changed?`. The same internal error signature also appears in older Dependabot run `41774022859`. These are updater-service/runtime errors rather than Dart, Flutter, or repository workflow failures. No source change can safely repair GitHub's hosted updater implementation; the appropriate action is to retry once the service-side failure clears. Dependency updates have not been disabled.

## Checks completed in this workspace

- YAML syntax parsed successfully for `.github/dependabot.yml`, `.github/workflows/ci.yml`, and `.github/workflows/admin-ci.yml`.
- Focused regression assertions passed for all source fixes and the Dependabot major-version guard.
- `python3 ci/four_packages_integration_check.py`: 15/15 passed.
- `python3 ci/verify_project.py`: passed (`2.0.4+3`).
- `python3 ci/version_consistency_check.py`: passed.

## Checks still required on GitHub Actions

Flutter and Dart SDKs are not installed in the current editing environment. Therefore `flutter analyze`, `flutter test`, and Android/Windows builds were not run locally. They must run on the GitHub-hosted Flutter runners after this patch is pushed. The GitHub connection available during this task allowed reading run logs and source files, but rejected branch creation with HTTP 403 (`Resource not accessible by integration`), so this task did not push commits, dispatch workflows, deploy services, or change `main`.
