# IMPROVEMENT-13 — Phase C Results

**Project:** TRINEX / Union-App  
**Scope:** Student Flutter app + Admin Flutter app  
**Baseline:** `Union-App-phase-B.zip`  
**Status:** Source changes prepared; Flutter/Dart and Android compilation remain unverified in this environment.

## Executive summary

Phase C addresses the image pipeline and CPU-heavy data preparation without adding a Flutter package or changing the Worker/API contract.

Implemented in source:

1. Eino Vision now offers a per-image **Balanced** or **High detail / Original** choice. On Android, Balanced mode attempts native JPEG or large-PNG optimization off the UI thread. The original is preserved whenever the input is small, unsupported, high-detail, or optimization fails/is not meaningfully smaller.
2. Large Base64 encoding for Eino Vision runs in a Dart isolate rather than on the UI isolate.
3. Student public-media, content-gallery and marketplace images now share one layout-aware image widget that selects decode width from the actual rendered constraints and provides stable loading/error placeholders.
4. Admin content image previews use bounded decode widths and loading placeholders.
5. Admin CSV/XLSX parsing can run in a background isolate. XLSX is offloaded; CSV is offloaded at 512 KiB or larger. Small CSV remains synchronous to avoid isolate startup overhead. The exact existing parser remains the single parsing implementation.

No package was added. No Worker, API contract, database migration, hosting service or deployment was changed.

## 1. Eino Vision adaptive image pipeline

### Files

- `apps/student/lib/features/eino/eino_screen.dart`
- `apps/student/lib/features/eino/eino_vision_optimizer.dart` (new)
- `apps/student/lib/core/localization/app_localizations.dart`
- `apps/student/android/app/src/main/kotlin/com/leoassociation/app/MainActivity.kt`
- `apps/student/android/app/src/main/kotlin/com/leoassociation/app/EinoVisionImageOptimizer.kt` (new)
- `apps/student/test/eino_vision_optimizer_test.dart` (new)
- `apps/student/test/localization_test.dart`

### Behavior

- The image-analysis dialog exposes two choices:
  - **Balanced:** best-effort optimization for supported large images.
  - **High detail / Original:** bypasses optimization and sends the selected bytes unchanged.
- The Android worker handles JPEG and PNG only. JPEG can be resized to a maximum edge of 2560 pixels and/or recompressed at conservative quality levels. Large PNG images are downscaled only when their longest edge exceeds 3000 pixels, then losslessly encoded at the new dimensions.
- An optimized file is accepted only when it is at least 8% smaller than the original. Otherwise the original is kept.
- Mirrored/unsupported EXIF orientations, older Android versions without the framework EXIF reader, unsupported image formats, decode failures, OOM and method-channel failures all fall back to the original bytes.
- Native bitmap work runs on a background thread. Base64 encoding for payloads of 512 KiB or more uses `Isolate.run`.
- The Worker continues to receive the same `data:<mime>;base64,...` request format. Its quota/vision-work accounting and provider routing were not changed.

### Important limits

- This is a conservative Android implementation, not a universal image transcoder. WebP, GIF/animated images and unsupported formats are left untouched.
- No measured byte-saving percentage or Vision/OCR accuracy result is claimed yet. Those measurements require device runs against a fixed test set containing ordinary photos, an engineering drawing, a circuit, small text and a low-light image.
- High-detail mode is the safe selection for small labels, dense tables, formulae and fine engineering drawings.

## 2. Reusable public-image rendering

### Files

- `apps/student/lib/shared/widgets/app_network_image.dart` (new)
- `apps/student/lib/features/news/media_card.dart`
- `apps/student/lib/features/news/content_detail_screen.dart`
- `apps/student/lib/features/news/content_detail_widgets.dart`
- `apps/student/lib/features/market/market_screen.dart`
- `apps/admin/lib/src/features/content/content_page.dart`

`AppNetworkImage` computes `cacheWidth` from the widget's real layout width multiplied by device-pixel ratio, rather than assuming that every image occupies the full screen. It supplies loading and failure placeholders and uses Flutter's existing in-memory `ImageCache`.

It is now used for Student media cards, content-detail hero/gallery images and marketplace images. Admin's small achievement thumbnails and content preview also specify decode widths suited to their display size.

### Disk-cache comparison

The project currently serves R2 public-media objects with `Cache-Control: public, max-age=86400, s-maxage=86400, immutable` (`services/api/src/media.js`). `Image.network` already participates in Flutter's in-memory image cache; it does not create the persistent file cache supplied by `cached_network_image`.

`cached_network_image` remains a **trial candidate**, not an adopted dependency. A proper decision needs an on-device comparison across app restarts, repeated image views, cache invalidation/URL changes, disk use and offline behavior. It was not added because this environment has no Flutter SDK, so package integration, APK delta and device measurements could not be performed reliably.

Only public media was included in this rendering improvement. Private or account-specific images were not moved into any persistent shared cache.

## 3. Admin CSV/XLSX parser isolate

### Files

- `apps/admin/lib/src/features/imports/admin_import_parser.dart`
- `apps/admin/lib/src/features/imports/admin_import_dialog.dart`
- `apps/admin/test/admin_import_parser_test.dart`

Added a sendable parse request and top-level isolate entry point that call the original `AdminImportParser.parse` implementation. XLSX parsing uses `compute`; CSV files at least 512 KiB also use `compute`; smaller CSV files stay synchronous. The dialog now shows a phase-specific progress label while parsing, previewing on the server and committing the import.

The parser's normalization, 250-row limit, 8 MiB file limit, required columns, row shape and server-side validation/confirmation flow were not changed. A test compares the isolate entry point's output against the canonical parser output using the same request.

No new parser, validation rules or upload format were introduced.

## 4. Profiling and network decisions

### RepaintBoundary / rebuild profiling

No RepaintBoundary was added blindly. This environment has no Flutter Profile runner or device trace, so the planned trace-first work for Eino Orb/Face, waveform/overlay, download button and moving cards remains pending. A boundary should be kept only when a profile trace shows a measurable reduction in repaint/raster work without an unacceptable layer/memory increase.

### Connectivity package

No `connectivity_plus` or `internet_connection_checker_plus` dependency was added. Current `OfflineState` is driven by actual API transport outcomes, and the Android download channel already checks validated Wi-Fi for the Wi-Fi-only download preference. A link-status stream may improve early UI hints, but it cannot establish that the API/Worker is reachable and must never block a request. The package trial is deferred until it can be compared against this behavior on device.

### Import parser

The isolate change is a targeted CPU-offload for XLSX and large CSV files. Frame-time and memory comparisons still need to be recorded on Android and Windows; no exact timing benefit is claimed here.

## 5. Dependency decisions

| Candidate | Phase C decision | Reason |
|---|---|---|
| `flutter_image_compress` | Not added | Student now has a small native Android optimization path without adding a plugin. Compare plugin only if native coverage/quality proves insufficient. |
| `cached_network_image` | Trial pending | Potential persistent disk-cache benefit for public immutable media; needs device/cache/storage measurements. |
| `connectivity_plus` | Trial pending | Existing API-outcome state and Android validated-Wi-Fi check cover current needs; compare only if early link-change signals solve a demonstrated gap. |
| `internet_connection_checker_plus` | Not recommended | A separate reachability poll can duplicate checks and still does not guarantee the specific Worker route is healthy. |
| `image` | Not added to Student | No need to introduce a Dart image dependency for the current Android-only optimization path. |

`apps/student/pubspec.yaml`, `apps/student/pubspec.lock` and `apps/admin/pubspec.yaml` are unchanged.

## 6. Verification actually performed

| Check | Result |
|---|---|
| `npm run build` | Passed |
| Node CI scripts (`ci/*.mjs`) | 16/16 passed |
| Python CI scripts (`ci/*.py`, excluding release-metadata mutation) | 35/35 passed |
| Worker source comparison against original uploaded `Union-App.zip` | 85/85 API files unchanged |
| Student/Admin dependency manifests | unchanged; no package added |
| Flutter analyze / Dart format / Flutter tests | Not run: Flutter and Dart SDK unavailable |
| Android Kotlin/Gradle compile | Not run: Android SDK and Gradle wrapper are unavailable |
| APK size / image payload savings / Vision accuracy / parser frame-time | Not measured; requires Flutter-enabled device builds |

The Node/Python repository checks do not compile the changed Dart or Kotlin sources. The new widget/unit tests are included but have not been executed here.

## 7. Phase C acceptance gates still open

Before treating this phase as release-ready, run in Flutter-enabled CI/device environment:

1. Student: `flutter analyze --fatal-infos`, `dart format --output=none --set-exit-if-changed lib test`, `flutter test`, Android debug/release build.
2. Admin: the same analyze/format/test commands, Android build and Windows build.
3. Vision quality matrix: compare original vs Balanced mode using the fixed image set; record input bytes, output bytes, actual Worker work units, upload time and correctness of recognized text/diagram details.
4. Admin import: use CSV/XLSX test files near 8 MiB/250 rows; record parse duration, frame jank and peak memory on a lower-end Android device and a Windows desktop.
5. Disk-cache and connectivity plugin trials: run isolated package branches, record app-size/transitive-dependency delta and behavior, then remove trials unless benefit is measurable.
6. Repaint profiling: only add `RepaintBoundary` for the specific regions proven expensive by a Profile-mode trace.

## 8. Scope unchanged

- No new paid service or external provider.
- No Worker/API/database changes.
- No deployment or release.
- No dependency added or removed.
- Existing network-first/cache fallback and Eino exclusion from offline cache remain unchanged.
