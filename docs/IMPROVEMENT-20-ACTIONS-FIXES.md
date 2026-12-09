# Union-App — Actions failure repairs (2026-12-09)

## Scope inspected

The supplied `Union-App-main.zip` matches the repository's current `main` commit `8b2dc602646bd55444f5404142ff041e9ca432e3`.

The most recent failed workflows inspected were:

- `TRINEX Admin CI` run [#23](https://github.com/wwwhalaahlalkher7-creator/Union-App/actions/runs/48330342399), on `main`.
- `TRINEX Admin CI` run [#21](https://github.com/wwwhalaahlalkher7-creator/Union-App/actions/runs/48330036176), for Dependabot PR [#34](https://github.com/wwwhalaahlalkher7-creator/Union-App/pull/34).
- Pub Dependabot update run [#93](https://github.com/wwwhalaahlalkher7-creator/Union-App/actions/runs/48329486318).

The regular student CI run #306 at the same current main commit completed successfully.

## Repairs made

### 1. Admin static-analysis failure on main

The Admin workflow invokes `flutter analyze --no-fatal-infos`. The failed run had two analyzer warnings (fatal to this command), both unused imports of `package:flutter/widgets.dart`:

- `apps/admin/lib/src/navigation_visibility_policy.dart`
- `apps/admin/test/navigation_visibility_policy_test.dart`

Removed those unused imports. The separate `package:flutter/rendering.dart show ScrollDirection;` imports remain, because they provide the `ScrollDirection` type used by the policy and tests.

### 2. CSV package 8 migration and Dependabot PR #34

PR #34 raises `csv` from `^6.0.0` to `^8.0.2`, but the admin parser still instantiated the removed `CsvToListConverter` API. The Admin analyzer therefore failed at `admin_import_parser.dart:71` with `creation_with_non_type`.

Applied the package update (`apps/admin/pubspec.yaml`) and migrated `apps/admin/lib/src/features/imports/admin_import_parser.dart` to the v8 `Csv(...).decode(...)` API. The parser now explicitly:

- auto-detects CSV delimiters;
- keeps empty source lines so reported source row numbers stay accurate;
- keeps CSV cells as strings, preserving leading zeros in student numbers;
- normalizes CRLF and CR line endings before decoding.

Added a regression test for semicolon-delimited CSV with a UTF-8 BOM, a blank source line, a leading-zero student number, and the expected original row number. Updated `ci/admin_app_contract_check.py` so it validates the v8 parser contract instead of the removed v6 converter.

PR #34's sole change is the `csv` dependency bump now included in this patch. After these changes are applied to the repository, that PR should be closed as redundant (or have its branch refreshed); it has not been changed remotely by this local repair.

### 3. Student Pub Dependabot updater crash

Run #93 did not fail because of a project compile or test error. The hosted Dependabot updater logged metadata parsing errors for Flutter SDK pseudo-packages (`flutter`, `flutter_localizations`, `flutter_test`) and then crashed inside its own grouped-update code with `Passed nil into T.must` / `Dependency#requirements_changed?`.

Added explicit `ignore` entries for those SDK-provided pseudo-packages to both Pub update configurations in `.github/dependabot.yml`. Existing protection against major `file_picker` upgrades remains in place. This is a configuration-level mitigation for the observed updater failure; it cannot be considered verified until GitHub runs the next scheduled Pub update.

## Local validation performed

Passed:

- `python3 ci/admin_version_check.py`
- `python3 ci/admin_app_contract_check.py`
- `node ci/admin_import_integration_test.mjs`
- `node ci/marketplace_check.mjs`
- `python3 ci/four_packages_integration_check.py` (15/15)
- `python3 ci/verify_project.py`
- `python3 ci/version_consistency_check.py`
- YAML parsing for `.github/dependabot.yml`, `.github/workflows/ci.yml`, and `.github/workflows/admin-ci.yml`
- ZIP integrity check for the supplied source archive

`flutter analyze`, `flutter test`, and Android/Windows builds could not be run in this local environment because the Flutter and Dart SDK executables are not installed. The GitHub student CI run #306 did pass on the uploaded main commit; the repaired Admin workflow and Dependabot mitigation still need a new GitHub run to verify them end-to-end.

## Files changed

- `.github/dependabot.yml`
- `apps/admin/lib/src/features/imports/admin_import_parser.dart`
- `apps/admin/lib/src/navigation_visibility_policy.dart`
- `apps/admin/pubspec.yaml`
- `apps/admin/test/admin_import_parser_test.dart`
- `apps/admin/test/navigation_visibility_policy_test.dart`
- `ci/admin_app_contract_check.py`

No backend code, migrations, production configuration, or release version was changed.
