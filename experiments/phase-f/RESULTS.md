# Phase F evaluation record

## Environment available for this run

- Source baseline: `Union-App-phase-E2.zip`.
- Flutter SDK: unavailable in the execution environment.
- Dart SDK: unavailable in the execution environment.
- Node.js: available (22.16.0).
- Python: available.
- Android emulator/device: unavailable.
- Windows runtime: unavailable.

Consequently, no Flutter dependency resolution, Dart analysis, widget tests, APK/EXE builds, device benchmarks, or package runtime measurements were performed in this environment. The isolated lab is a runnable test harness for a Flutter workstation; it is not evidence that the packages passed compilation or performance tests here.

## Source inspection findings and decisions

| Candidate | Current production implementation | Expected benefit | Main cost/risk | Decision |
|---|---|---|---|---|
| `cached_network_image` | Student central wrapper `apps/student/lib/shared/widgets/app_network_image.dart` uses `Image.network`, decoded-size limits, placeholders and Flutter's in-memory `ImageCache`. Admin has two image previews in `apps/admin/lib/src/features/content/content_page.dart`. | Persistent disk cache can avoid repeat downloads when navigating back to news, market and content images, especially on metered mobile data. | Several transitive packages; cached stale media can persist; web has minimal support/no package disk cache. | **Best candidate for a controlled Android trial**. Start with the student wrapper; don't blanket-migrate admin/web. Adopt only if repeated navigation/offline measurements show meaningful transferred-byte reduction without unacceptable installed-size/cache storage growth. |
| `flutter_image_compress` | Student Eino Vision already has a native Android optimizer (`EinoVisionImageOptimizer.kt`). Admin image uploads use `image` 4.x inside `compute` in `content_image_compression.dart`, preserving Android/Windows portability. | Native compression may reduce CPU time for large admin uploads on Android. | Package does not list Windows support; requires dual path and adds a plugin. Quality/EXIF/alpha behavior must be compared. | **Conditional Android-only trial** for admin, not student Eino. Do not replace the Windows/Dart fallback. No production adoption until same-device measurements beat the current isolate implementation materially. |
| `connectivity_plus` | `OfflineState` is updated by actual API request outcomes in `ApiClient`; the UI indicator reflects this. | Can detect transport changes early and show that Wi-Fi/mobile is absent. | A Wi-Fi/mobile connection does not prove Internet or TRINEX API reachability; false “online” state possible. Plugin brings platform code and more event handling. | **Do not add now**. Existing API success/failure is a more meaningful reachability signal. If later added, use only as a separate “network interface available” hint and never as proof of Internet/API access. |
| `pinput` | Recovery screen has a six-digit centered numeric `TextField`, maxLength 6, and Arabic/Indic digit normalization in `forgot_password_screen.dart`. | Boxed input, focus animation and completion callback can improve OTP clarity. | Email-delivered recovery code gets limited value from SMS autofill; package migration/SDK requirements need checking; custom UI can achieve the boxes without a package. | **No production package**. Improve the existing widget with built-in Flutter components first; compare Pinput only if the UI prototype provides a clear accessibility/usability gain. |
| `audio_waveforms` | Eino uses `record` to capture speech for STT and `audioplayers` to play TTS; it does not currently have voice-message bubbles or retained audio previews. | Waveform preview/seek becomes useful if voice notes or recorded-audio preview are product features. | Native platform plugin, extra binary footprint and recording/playback overlap; current STT flow doesn't need waveform extraction. Existing `record` supports amplitude stream for light live-meter UI. | **Do not add now**. For a recording indicator, use `record.onAmplitudeChanged` and a small custom bar display. Revisit if Eino gains actual audio-message playback. |
| `lottie` | The project already has custom/implicit animations in Eino orb/face, download button, transitions, badges and onboarding. | Complex branded celebrations or onboarding animation can be authored as compact vector JSON and reused. | Runtime renderer + every JSON asset contributes to app/download size; can cost CPU/GPU/memory if not optimized. | **Optional design tool, not a default dependency**. Use only for one or two complex animations after comparing asset bytes and profile-mode frame performance against existing widgets. |

## Compatibility observations

The latest package metadata checked during this review shows:

- `cached_network_image` 4.1.1 declares Dart 3.12 minimum; the older 3.4.1 line supports Dart 3.0. The app's declared student Dart lower bound is 3.10, so adopting 4.1.1 would require revisiting that lower bound or selecting a compatible release.
- `connectivity_plus` 7.x requires Flutter 3.19 / Dart 3.3; it explicitly warns that network transport availability is not Internet reachability.
- `pinput` 7.0.0 requires Flutter 3.44 / Dart 3.12 and migrated to `material_ui`; older pinput 6.x targets the pre-split Material import, making it less suitable for this app's `material_ui` usage.
- `audio_waveforms` 3.0.0 requires Flutter 3.41 / Dart 3.11 and has native platform setup requirements.
- `lottie` 3.8.2 requires Dart 3.13; older compatible releases exist, but the project can already implement simpler transitions natively.
- `flutter_image_compress` 2.5.1 supports Android/iOS/macOS/web, but not Windows in the package's published platform list.

## Outcome

No candidate package was promoted into `apps/student/pubspec.yaml`, `apps/admin/pubspec.yaml`, or the production lockfiles. This is intentional: the required runtime/device measurements cannot be truthfully produced without Flutter/Dart SDK and a real Android device. The strongest next action is to run the isolated lab on a physical Android device and use the thresholds in the main phase-F report.
