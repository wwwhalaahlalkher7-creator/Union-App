# TRINEX Operations Monitoring

The Admin application's **System Monitoring** page combines application-side counters with optional Cloudflare analytics. It is intended for operational diagnosis, not as a billing statement.

## What the page measures

- **Google Drive:** most recent reconciliation status, duration, folders/files seen, materials changed and the latest recorded failure message. The existing `/admin/drive/sync-status` endpoint remains available for the latest ten runs.
- **Notifications:** push queue counts by status, due pending pushes, recent failed pushes, and delivery/read totals for announcement targets created in the last 30 days. `in_app` queue rows are not counted as FCM deliveries.
- **Failed push retry:** super-admins and moderators with `notifications.write` may retry up to 50 eligible failed pushes. The API excludes invalid/unregistered device tokens, inactive devices, unpublished announcements and announcements outside their publish/expiry window. Every retry batch is added to `audit_logs`; the request also re-arms the existing scheduler alarm through the common admin-write path.
- **D1:** metadata (`duration`, `rows_read`, `rows_written`) is captured from the same table-count reads already used by the dashboard. The eight highest-read count queries are displayed for investigation. This is a bounded diagnostic sample, not account-wide D1 usage.
- **R2:** `media_quota` exposes the application's own reserved media bytes and current-month media upload counter. These counters cover the application-managed media upload path only; they are not a complete account-wide R2 usage or billing report.
- **Workers:** the existing optional Cloudflare GraphQL Workers Analytics integration reports requests, errors, subrequests and CPU quantiles. Its source and sampling limitations are shown in the page.
- **Eino:** detailed provider/capability telemetry remains in the separate Eino Monitor page. Aggregates exclude prompts, responses, student IDs and IP addresses.

## Optional Cloudflare analytics credentials

The existing deployment workflow accepts a dedicated `CF_ANALYTICS_API_TOKEN` secret. It must be a separate read-only token with Account Analytics Read permission. `CF_ANALYTICS_ACCOUNT_ID` is populated by the deployment workflow from the Cloudflare account ID. Do not reuse the deployment token as the runtime analytics token.

Without the optional token, the application-side Drive, notifications, D1 and R2 indicators remain available. Worker-level analytics will show that the integration is not configured.

## Structured Worker logs

`logEvent()` emits JSON logs with a timestamp, level, event name and allow-listed correlation/operation fields. API exceptions, Drive reconciliation, scheduled notification dispatch and Durable Object scheduler outcomes use this format. Raw request bodies, authorization tokens, student identifiers, prompts, model responses and provider payloads are not included.

API error responses continue to include `requestId` and `x-request-id`. Use that value to correlate an error with the corresponding structured Worker log in Cloudflare Logs/Tail. Logs are emitted to the Worker logging stream; this change does not create a new D1 log table or incur per-request log writes.

## Operational cautions

- Do not interpret application-side R2 counters as the Cloudflare account's entire R2 footprint.
- Do not interpret D1 query metadata from the dashboard's sample as total database consumption.
- Do not retry FCM invalid-token failures; those device registrations are deactivated by the dispatch worker.
- No schema migration is required for this monitoring release.
