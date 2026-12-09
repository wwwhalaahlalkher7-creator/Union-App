# Running the four-package integration through GitHub Actions

## Trigger

Push this project snapshot to a feature branch and open a pull request targeting `main`. The workflows already listen to pull requests:

- `.github/workflows/ci.yml` runs the student dependency resolution, format/analyze/tests and contract checks. It now also builds an Android **debug APK** for pull requests and uploads it as an artifact. It does not use production signing secrets on PRs.
- `.github/workflows/admin-ci.yml` runs admin format/analyze/tests, builds the Android APK, and builds the Windows desktop release.

The student release APK/AAB signing path remains restricted to pushes on `main`; no production signing key is generated, changed or exposed by this change.

## Artifacts

Expected artifacts after a green PR run:

- `TRINEX student debug APK-<commit-sha>`
- `trinex-admin-android-apk`
- `trinex-admin-windows`
- `student-pubspec-lock-<commit-sha>`
- `admin-pubspec-lock-<commit-sha>`

The lockfile artifacts capture the exact versions resolved by `flutter pub get`. Review and commit those lockfiles before merging so subsequent builds reproduce the same package graph.

## Acceptance gates

1. Both Flutter verification jobs pass `dart format`, `flutter analyze`, and `flutter test`.
2. Student debug APK build succeeds with `audio_waveforms` and `lottie` included.
3. Admin Android release and Windows release builds both succeed; Android uses `flutter_image_compress`, while Windows compiles with the existing Dart `image` fallback.
4. No `record` dependency remains in the student app after migrating Eino recording to `audio_waveforms`.
5. No Worker, database schema, API contract, or production signing configuration changes are included.

Do not merge or publish a production release until all gates pass and the generated lockfiles have been reviewed.
