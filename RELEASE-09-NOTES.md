# Union-App Release 09 — Admin Imports

## Scope

This release adds bulk student and academic schedule imports to TRINEX Admin.

### Student imports

- Accept UTF-8 CSV and `.xlsx` workbooks.
- Support Arabic and English column headers.
- Resolve departments and semesters by ID, code, or matching name.
- Validate student number, required fields, email, department, and optional semester.
- Flag duplicate student numbers and email conflicts before commit.
- Create active but unregistered student records; no password or authentication secret is generated.

### Schedule imports

- Accept UTF-8 CSV and `.xlsx` workbooks.
- Resolve department, semester, and subject by ID, code, or matching name.
- Accept Arabic/English weekdays and 24-hour time values, including supported Excel time cells.
- Validate active references, subject scope, day range, and start/end order.
- Detect duplicate schedule rows and overlapping cohort, room, or lecturer bookings.

### Safety and limits

- Maximum 250 data rows and 8 MiB per file in the admin client.
- Preview classifies rows as ready, duplicate, conflict, or invalid.
- The Worker repeats validation against current D1 data at commit time; client preview data is never trusted.
- Only valid rows are inserted. Existing records are not updated or deleted.
- Inserted records and the audit entry are committed together using a D1 batch.
- Routes require `academic.write`.
- No database migration or schema change is included in this release.

## Files and documentation

- `docs/ADMIN_IMPORTS.md` — import behavior and supported formats.
- `docs/templates/students-import.csv` — student template.
- `docs/templates/schedules-import.csv` — schedule template.

## Verification

All Python and Node scripts under `ci/` passed in the local validation environment, including the new `ci/admin_import_integration_test.mjs` and the admin contract check. Backend syntax and schema audits passed (42 migrations, 59 tables, 194 indexes).

Flutter/Dart SDKs and Wrangler were not available in the local environment. Therefore `dart format`, `flutter analyze`, `flutter test`, Android APK build, and `wrangler deploy --dry-run` were not run locally; the configured GitHub Actions workflows include the admin parser tests, formatting, analysis, Flutter tests, and Android build.

No production deployment was performed. Application version remains `2.0.4+3`.
