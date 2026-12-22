# Drive material sync hardening

This update hardens the Google Drive → Apps Script → Worker → D1 → student-app path.

## Sync behaviour

- Every manual Drive sync requests `nocache=1` from Apps Script. It no longer reconciles against the 15-minute Apps Script cache.
- The Apps Script index now reports explicit counts and a `complete` marker. The Worker requires this contract and validates every count before writing data; older Apps Script deployments are rejected safely until updated.
- Disabled or unregistered departments/semesters are omitted from the active sync snapshot. Their `drive_folder_index` entries are physically removed after a successful sync. Their semester, subject and material records in D1 are not deactivated merely because they are out of scope. If an old Drive folder shares a label/number with a different active semester and its stable ID mapping is gone, it is treated as ambiguous and skipped rather than being misassigned to the active semester.
- Reconciliation of missing subjects/materials is limited to active semesters represented by a valid Drive snapshot.
- A completely empty Drive snapshot is rejected when active-semester Drive materials already exist in D1.
- All index validation and grouping happens before the first academic/material upsert. Destructive reconciliation happens only after every validated upsert has completed.
- Stale material deactivation, Eino chunk deletion and queue cancellation are performed together in small D1 batches.
- Folder-index freshness uses a millisecond ISO timestamp rather than SQLite's second-resolution `CURRENT_TIMESTAMP`, avoiding same-second stale-row comparisons.

## Student material catalogue

`GET /api/v1/materials` supports `limit` and `offset`, returns a deterministic order and exposes `hasMore`/`nextOffset`. The Flutter repository follows those pages instead of silently stopping after the first 100 PDFs. The offline cache remains network-first and stores each page independently.

## Deployment notes

1. Deploy the updated Cloudflare Worker from `services/api`.
2. Replace the contents of the `TRINEX Drive` Google Apps Script project with `services/api/App Script/TRINEX Drive.gs`, then create a new Web App deployment (or update the existing deployment). The Worker intentionally rejects the prior index response because it lacks a completeness contract. Deploy both pieces together; otherwise manual sync will stop safely without changing academic/material records.
3. No D1 migration is required.
4. No backend version/display-version field was changed.

## Regression checks

Run from the repository root:

```sh
node ci/eino_drive_autoindex_check.mjs
node ci/eino_drive_d1_sync_integration_test.mjs
node ci/materials_pagination_integration_test.mjs
python3 ci/drive_library_reconciliation_check.py
```
