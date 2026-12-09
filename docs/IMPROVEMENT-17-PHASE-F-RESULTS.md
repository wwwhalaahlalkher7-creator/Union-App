# IMPROVEMENT-17 — Phase F package experiments and comparison

## What was done

- Reviewed the actual Phase E2 source tree and both production manifests.
- Inspected every production image network callsite, the shared `AppNetworkImage` wrapper, admin image compression utility, offline-state/API-client behavior, OTP field, and Eino recording/playback flow.
- Created a separate Flutter lab at `experiments/phase-f/lab` with six candidate packages and side-by-side prototypes.
- Kept the lab outside both production app folders. No candidate is imported by production code.
- Added a reproducible test protocol and an evaluation record.

## Production changes

None. The following remain unchanged:

- `apps/student/pubspec.yaml` and `apps/student/pubspec.lock`.
- `apps/admin/pubspec.yaml`.
- Production API / Worker / D1 contracts.
- Production Dart and Kotlin source files.

The candidate packages exist only in `experiments/phase-f/lab/pubspec.yaml`.

## Decisions

1. **Trial first:** `cached_network_image` in the student `AppNetworkImage` call path, with a bounded cache (7-day stale period, 60 objects) and explicit disk decode width. Only migrate if data transferred during repeated navigation materially drops and the cache remains correct for replaced images.
2. **Conditional Android experiment:** `flutter_image_compress` against the admin `image` + `compute` pipeline, preserving the existing Dart/Windows path. This is strictly an Android performance trial; the package does not list Windows support.
3. **Not recommended now:** `connectivity_plus`, because transport type cannot establish that the Internet or TRINEX API is reachable. Current API-level success/failure state is semantically stronger.
4. **Not recommended now:** `pinput`. Improve the existing six-digit email-code field with built-in widgets first; SMS autofill is not a compelling benefit for an email code.
5. **Future feature only:** `audio_waveforms`, if Eino adds playable voice messages or recorded-audio previews. For live recording feedback, reuse `record.onAmplitudeChanged`.
6. **Optional design tool:** `lottie`, for complex branded celebrations/onboarding only. Existing custom animations cover simpler cases at no added runtime dependency.

## Verification status

The lab source and manifest were created, but the environment has no Flutter or Dart executable. Therefore `flutter pub get`, `dart format`, `flutter analyze`, `flutter test`, `flutter build apk`, and device-side measurements were **not run**. No package is claimed to have passed runtime validation.

Run the lab using Flutter 3.50+ / Dart 3.13+:

```bash
cd experiments/phase-f/lab
flutter pub get
flutter run
```

## Adoption gates

Do not merge a candidate into production until its result record includes:

- release APK/installed-size delta on the same build configuration;
- cold/warm timing over at least five runs (median and p95);
- mobile-data bytes transferred and offline-cache behavior;
- visual quality checks for images/audio/animations;
- memory/CPU/frame-time profile on a lower-end Android device;
- Flutter analyze, tests, Android build, and (where applicable) Windows build.

## External package metadata checked

See pub.dev package pages for the current stable metadata and support notes:

- https://pub.dev/packages/cached_network_image
- https://pub.dev/packages/flutter_image_compress
- https://pub.dev/packages/connectivity_plus
- https://pub.dev/packages/pinput
- https://pub.dev/packages/audio_waveforms
- https://pub.dev/packages/lottie
