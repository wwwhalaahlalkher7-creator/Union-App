# TRINEX Admin — Bulk Import Guide

The admin app accepts UTF-8 CSV and Excel Open XML (`.xlsx`) files. Legacy binary `.xls` workbooks are not supported by the selected Dart package. The first worksheet is read for Excel workbooks. The interface supports up to 250 data rows and 8 MiB per file per import operation.

## Student import

Required columns: `student_number`, `full_name`, and `department`.

Optional columns: `email`, `semester`.

`department` and `semester` values may be the database ID, department code, or a displayed Arabic/English name that matches an active record. Student numbers must contain digits and may contain one hyphenated suffix. Existing student numbers are reported as duplicates. Duplicate email addresses or invalid references are reported as conflicts/errors. Imported students are created as active, unregistered records; importing does not create or assign passwords.

Example: `docs/templates/students-import.csv`. Keep student-number columns formatted as Text when leading zeros are significant.

## Schedule import

Required columns: `semester`, `department`, `subject`, `day_of_week`, `start_time`, and `end_time`.

Optional columns: `room`, `lecturer`.

Department, semester and subject values may be IDs, department codes, subject codes, or matching displayed names. Days accept `0`–`6` (Sunday through Saturday), Arabic weekday names, or English weekday names. Times use 24-hour `HH:MM`; Excel numeric fractions and typed time-of-day cells are also supported. Formula cells are rejected; convert formula results to fixed values before importing.

An import row is flagged if it duplicates an existing or earlier row, if its subject does not belong to the selected department and semester, or if it overlaps an active schedule for the same department/semester, room, or lecturer.

Example: `docs/templates/schedules-import.csv`.

## Preview and commit behavior

The app asks the backend to validate every row before showing the preview. Rows are classified as ready, duplicate, conflict, or invalid. Commit re-runs validation against the live database to avoid trusting stale preview results. Only ready rows are inserted; existing rows are not updated or deleted. The insert statements and audit entry are submitted in one D1 batch. If a uniqueness race or database failure occurs, the batch is rejected and the UI asks the admin to preview again.

The endpoints require the `academic.write` permission. The client-side role navigation is only a usability layer; the Worker remains authoritative.
