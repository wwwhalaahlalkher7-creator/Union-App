# Phase F — isolated package evaluation lab

This directory is deliberately separate from `apps/student` and `apps/admin`.
Nothing in this experiment is imported by either production app. The six candidate packages are declared only in `lab/pubspec.yaml` so that they can be evaluated without changing either production dependency graph or either production lockfile.

## Current decision

The phase-F review is **not** a blanket package installation. The source review identifies one strong trial candidate (`cached_network_image`) and one conditional Android-only performance candidate (`flutter_image_compress`). The remaining candidates are not justified for production today because the app already has a more suitable path, the feature does not match current product behavior, or the package carries a platform/SDK trade-off.

## Run the lab on a Flutter 3.50 / Dart 3.13+ workstation

```bash
cd experiments/phase-f/lab
flutter pub get
flutter run
```

Use a physical Android device for cache, compression, and audio tests. Network and cache behavior should be repeated on both Wi-Fi and metered mobile data. The lab is intentionally not connected to production APIs or student accounts.

## Evaluation tabs

- **Image cache:** compare Flutter `Image.network` with `CachedNetworkImage` using the same URL, decoded width, and cache lifecycle. Use a stable image URL, load it, leave the route, reopen it, then repeat with airplane mode enabled. Clear the package cache between cold runs.
- **Image compression:** choose the same test image for both paths. The baseline mirrors `apps/admin/lib/src/utils/content_image_compression.dart` (Dart `image` package in an isolate). The candidate runs native `flutter_image_compress`. Compare output bytes, target dimensions, and wall-clock time over at least five runs. Inspect text, edges, and transparency visually; do not use size alone as quality.
- **Connectivity:** inspect transport type changes. This tab demonstrates why a transport result must never be treated as proof that the API/Internet is reachable.
- **OTP:** compare the Pinput treatment with the current single-field six-digit entry in `forgot_password_screen.dart`. Test Arabic/Indic digits, paste, keyboard focus, accessibility, and email-code workflow. The email recovery code does not automatically benefit from SMS autofill.
- **Audio waveform:** select an existing local audio file and inspect waveform extraction/playback. This is an optional UI prototype, not a replacement for Eino's current record-to-STT flow.
- **Lottie:** inspect a small local vector animation. Compare it with the app's existing implicit/custom animations and measure total asset weight before considering it.

## Measurement record

Record measurements in `RESULTS.md` for each device/build:

- device model, Android version, Flutter and Dart versions;
- build mode (`profile` or `release`), APK size before/after and installed size;
- cold/warm image load time and bytes transferred;
- image cache hit while offline and after cache eviction;
- compression time, original/output bytes, width/height, and visual defects;
- behavior on Wi-Fi with no Internet/captive portal and on mobile data;
- OTP completion time, paste/autofill behavior and accessibility;
- audio waveform extraction time, CPU/memory impact and playback correctness;
- Lottie asset bytes, frame smoothness, CPU/GPU and memory impact.

Do not compare debug APK size with release APK size. Use the same device, same test assets, same network, and at least five runs; report median and p95 where timing matters.
