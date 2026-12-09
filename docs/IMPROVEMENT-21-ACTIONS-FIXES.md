# Improvement 21 — GitHub Actions repairs

Date: 2026-12-09
Base commit: `d53f068aaf2f2ee6e7b7e8be795d78afb3909f4b`

## Repairs

### 1. Invalid image bytes no longer crash the Dart fallback

Updated `apps/admin/lib/src/utils/content_image_compression.dart` so malformed image data that makes the `image` decoders throw `FormatException`, `ArgumentError`/`RangeError`, or `StateError` is treated as an undecodable image (`null`). The async compressor then returns the existing, deliberate `FormatException` to the caller. This prevents truncated/untrusted uploads from leaking a decoder `RangeError`.

Added a regression test in `apps/admin/test/content_image_compression_test.dart` for a truncated GIF signature, matching the decoder failure seen in Actions.

### 2. Flutter change-detection gate now fails open to validation

Updated `.github/workflows/ci.yml`. If the event's base SHA is absent from the checkout, or `git diff` cannot be computed, the gate sets `run=true` and lets full Flutter validation run. It no longer fails before analysis/tests due to `fatal: bad object <sha>`.

### 3. Dependabot Pub grouped-update crash mitigation

Removed Pub update groups for `/apps/student` and `/apps/admin`, while keeping both Pub ecosystems enabled and retaining the existing open PR limits. The failing Dependabot job entered its grouped-update path and crashed in GitHub-managed code at `Dependabot::Dependency#requirements_changed?` with `Passed nil into T.must`. Individual Pub updates avoid that grouped-update path and keep updates reviewable separately.

Kept `file_picker` on the known-compatible 8.x line by ignoring versions `>= 9.0.0` for both apps. Also ignored major `flutter_secure_storage` updates for both apps; the attempted admin PR moved 10.3.4 to 11.2.0 and combined it with the incompatible `file_picker` major update. Minor/patch updates remain enabled.

### 4. File Picker major upgrade was not applied

The `file_picker` 13.6.0 Dependabot PR was closed without merging. The app stays on its existing compatible `file_picker` 8.x constraint. Its current usage of `FilePicker.platform`, `PlatformFile.size`, and `PlatformFile.bytes` was deliberately left intact rather than partially migrating an API-breaking major upgrade.

## Validation performed

Passed locally:

- YAML parsing for `dependabot.yml`, `ci.yml`, `admin-ci.yml`, and `release.yml`.
- Focused regression assertions for decoder error handling, truncated-GIF test presence, missing-base fallback, Pub grouping removal, and major-version safeguards.
- `python3 ci/workflow_consistency_check.py`
- `python3 ci/four_packages_integration_check.py` (15/15)
- `python3 ci/verify_project.py`
- `python3 ci/version_consistency_check.py`
- `python3 ci/admin_app_contract_check.py`
- `python3 ci/admin_version_check.py`
- `node ci/admin_import_integration_test.mjs`
- `node ci/marketplace_check.mjs`

Not run locally: `flutter analyze`, `flutter test`, and Android/Windows builds. Flutter/Dart SDKs are not installed in this environment. The new Flutter test must be confirmed by GitHub Actions after the patch is pushed.

## GitHub status

The changes are in this source archive but were not pushed. Creating a branch through the connected GitHub integration returned HTTP 403 (`Resource not accessible by integration`). No repository branch, PR, release, or deployment was changed by this repair session.
