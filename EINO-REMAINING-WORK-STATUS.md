# Eino and background-work status — 2026-12-26

## Completed in this continuation
- Replaced the student materials screen's foreground-only HTTP transfer path with `background_downloader` native transfers. The task engine is initialized at app startup, persists its task database, and rehydrates unfinished tasks after process restarts.
- Background tasks use authenticated PDF requests, account-scoped SHA-256-derived task/storage namespaces, stable source-version identity, native progress/success/failure notifications, and Wi-Fi constraints.
- Added a one-byte Range probe and only enables resumable pause/retry when the upstream supports byte ranges and supplies an ETag or Last-Modified validator; the validator is sent as `If-Range` on resumed requests.
- Added post-restart reconciliation of completed tasks into the existing account-private downloaded-material store, retaining PDF header/EOF validation and expected-size checks before publishing a completed local copy.
- Notification taps are held across cold app startup, checked against the currently authenticated account, and deep-link to `/downloads?materialId=...`; the downloads page scrolls to the exact saved or active item. These notifications are native OS notifications and do not create student/admin feed rows.
- Connected pause/resume controls and progress updates to the native transfer handles.
- Increased the canonical Eino App Guide to version 2.
- Expanded documented, server-resolved feature guides for home, media, student profile, engineering tools, marketplace, and XP/progress, in addition to downloads, schedule, password, and notifications.
- Included bounded guide steps in the model context; action titles and steps continue to be resolved by the Worker registry, not model-authored payloads.
- Updated Flutter's feature-ID allow-list to accept only the newly registered guide IDs.
- Strengthened the Eino system policy: resolve ambiguous references from the current screen and selected context; ask one clarification when the target is not unique; do not emit actions with clarification questions; never infer confirmation from conversational wording; dangerous mutation tools remain unavailable unless explicitly implemented with a secure contract.
- Kept route/action allow-list validation and existing confirmation UI for non-navigation actions. Safe navigation requested explicitly by the student is executed directly; guided navigation is restricted to a known screen and a registered tour.
- Added message reply/reference selection for both user and assistant messages through the message action sheet/long-press menu. The selected quote is held as UI state and rendered in a dedicated preview directly above the composer, independent of the message list scroll position; it remains part of the composer while the keyboard resizes the screen.
- Reply sends include a bounded (1,200-character) quoted excerpt and speaker identity in the model context, while the visible user bubble retains the original short reply text and renders the quoted excerpt separately. The preview can be dismissed, and is cleared on send, new chat, conversation switch, or deletion of the active conversation. Reply controls and quote labels are localized in Arabic, English, and French.
- Added `ci/eino_reply_reference_check.mjs` and wired it into the main CI workflow.
- Hardened provider routing against cancelled chat requests: an already-aborted request no longer starts provider calls, abort-aware retry waits stop immediately, and cancellation does not trigger another provider fallback. Added a streaming contract test for this behavior.

- Implemented a durable, student-owned Eino generation queue in D1 (`eino_generation_jobs`) with client idempotency keys, authenticated job-status polling, atomic user/assistant history persistence, and bounded payloads.
- Routed authenticated student text turns through the durable queue; the model job now continues after the Eino screen or app process is closed. Guest turns retain the existing SSE path.
- Reused the existing `TrinexScheduler` Durable Object and its alarm (no new DO class or migration tag) to claim and process queued jobs, recover expired leases, and re-arm work from the existing minute cron. A partial unique index prevents more than one active job per conversation; each student is capped at two active jobs.
- Added a transient FCM completion push sent directly to active device tokens, with no `notification_targets`, dispatch-queue, or in-app feed rows. Push delivery has its own bounded retry counter and does not rerun the model.
- Completion notification taps open the exact Eino conversation, including cold-start routing. Foreground local notifications are canceled when tapped; Android system notifications are dismissed by the OS on open.
- Added stable per-conversation message sequencing, 30-day bounded cleanup for old Eino job payloads, and conversation-cascade cleanup for jobs.
- A running job whose lease expires is marked interrupted instead of blindly invoking the provider again; this avoids possible duplicate provider charges after an ambiguous Worker interruption.

## Validation
- `npm --prefix services/api run check` passed.
- `node ci/eino_background_jobs_check.mjs` passed.
- All runnable JavaScript CI checks passed except the live 1,000-user load test, which requires a configured endpoint and token file.
- All 51 D1 migration files applied successfully in an in-memory SQLite migration sweep, including the new `0051_eino_background_jobs.sql`.
- `ci/scale_maintenance_integration_test.mjs` updated for the new bounded cleanup table and passed.
- `node ci/eino_app_guide_actions_test.mjs` passed: action contract, deterministic password intent (Arabic/English), no-trigger-on-mention, live context, registry consistency, and Flutter guided-coach wiring.
- Replaced the earlier incorrect manual help-button tours: Tools and Downloads no longer expose standalone tour buttons. The password-change example now runs from the Eino conversation: a deterministic explicit-intent check emits the allow-listed `/account-settings?tour=password` navigation, the app moves there automatically, ShowcaseView highlights the actual password fields, and a fixed Eino coach bubble streams localized step narration with the animated Eino face. The tour never submits or changes the password.
- `python3 ci/material_downloads_check.py` passed all 31 checks, including background transfer persistence, auth, account isolation, validators, notifications, reconciliation, and notification deep-link focus.
- `python3 ci/four_packages_integration_check.py`, `python3 ci/workflow_consistency_check.py`, and `python3 ci/verify_project.py` passed.
- `node ci/eino_streaming_contract_test.mjs` passed, including the new pre-cancelled-request assertion.
- `node ci/eino_provider_matrix_check.mjs` and `node ci/eino_reliability_check.mjs` passed.
- All runnable `ci/*.mjs` checks passed except `worker_d1_1000_load_test.mjs`, which requires a configured live endpoint and authentication token file and was therefore not run.
- The Python CI sweep is not clean on this archive: `ci/academic_experience_check.py` fails on the existing check `materials link to subject workspace`. This check concerns the existing materials/subject navigation, not the Eino guide edits. Further Python checks were not represented as passing.
- Flutter/Dart SDK is unavailable; Flutter analyze/test/build were not run. Android cold-start notification routing and background-job flow still require device validation.

## Still pending — not claimed complete
- Device-level validation of the new background download flow: Android notification permissions/channels, background completion, OS process termination/relaunch, pause/resume across network loss, and account switching. Flutter/Dart SDK was unavailable here, so `pubspec.lock` was not regenerated and Flutter analyze/build were not run. A fresh `flutter pub get` is required before building.
- Refreshing/renewing an expired bearer token for a native task that resumes after a long process termination; tasks currently persist the authenticated access token used when enqueued.
- Broader provider-side latency improvements validated against live providers (the cancellation-waste fix above is implemented, but no live-provider latency benchmark has been run).
- Device-level verification of reply/reference composer behavior while the Android keyboard opens, closes, and resizes the viewport.
- Add real per-control anchors to the remaining guided destinations: home, media, profile, notifications, tools, marketplace, XP, settings, more, general chat, and feedback. Schedule, materials, downloads, and password now have screen-specific multi-step targets. The old standalone Tools/Downloads help buttons remain removed.
- Firebase AI / Automatic Function Calling. The existing provider-agnostic Worker router remains authoritative; no Firebase client integration or billing/config changes were introduced.

## Compatibility and deployment
- No app version/build number change.
- Added D1 migration `0051_eino_background_jobs.sql`; it has not been applied remotely. No Worker deployment or secret change, and no new paid service.
- Added `background_downloader: ^9.8.1` and direct `crypto: ^3.0.7` dependencies in the student app; `pubspec.lock` still needs regeneration with `flutter pub get`. The new queue requires applying migration 0051 and deploying the Worker before production use; no paid services were added.

## Conversational Eino guided tours — 2026-12-26
- Expanded the server-owned feature registry (version 3) to cover materials, more, and settings in addition to the existing major student sections.
- Eino navigation proposals marked `guide:true` now auto-open the allow-listed destination with a local `tour` query parameter; `show_feature_guide` proposals are resolved to allow-listed routes instead of opening a detached instruction dialog.
- Added deterministic Arabic/English intent routing for explicit requests to open or learn major app sections, including common Sudanese/Gulf phrasing. Mere mention of a section does not trigger navigation.
- Added a reusable shell-level ShowcaseView host for the major in-shell screens. It spotlights the destination page and displays a typewritten Eino narration with her animated face. Password guidance remains on the dedicated account screen flow.
- Automated checks cover the guide registry, intent routing, negative mention-only case, shell ShowcaseView host, typewriter narration, and Eino face.
- Remaining limitation at the time of the initial conversational-guide tranche: tours spotlighted the destination screen as a whole. This has since been refined for schedule, materials, and downloads with individual control anchors; other sections remain whole-screen spotlights.
- Safety refinement: server-side `guide:true` is now accepted for automatic navigation only when the student's own latest message matches an explicit, allow-listed section-opening/learning intent. Mention-only questions do not launch a tour, even if the model attempts to emit a guide action. Legacy detached `show_feature_guide` proposals are normalized to the validated navigation flow and are not surfaced as standalone dialog actions.
- Scope note: the reusable ShowcaseView host now supports ordered per-control steps and narration. Password has four anchors; schedule has up to four; materials has three; downloads has up to two depending on available content. Other screens still use a single focus region.

## Element-level conversational tours — 2026-12-26
- Replaced the single whole-screen spotlight for the schedule, materials, and downloads destinations with real, screen-owned ShowcaseView anchors.
- Schedule tour now walks through week/month mode, period navigation, day selection (when the week view is active), and the selected day's lecture list.
- Materials tour walks through semester selection, search, and the first actual subject/material group.
- Downloads tour walks through active transfer controls when present and the first saved file when present.
- Each step updates the fixed Eino coach bubble narration while the animated Eino face remains visible. The ShowcaseView sequence auto-scrolls to the actual target widgets.
- Targets are filtered by mounted widget context, and the host waits briefly for asynchronously loaded screens before starting. It does not fabricate targets when a section has no corresponding content.
- Added CI assertions that each multi-step guide key is attached to the intended screen widget.
- Other destinations still use the generic single-region spotlight until their own real UI targets are wired; this work does not claim per-control tours for every section.

## 2026-12-26 — Additional element-level conversational tours

Expanded the existing local Showcase target registry and attached real UI anchors for five more Eino guide destinations:

- **Engineering tools:** tool-tab selector and the unit-converter value input.
- **Student profile:** profile identity/header and the level/XP/semester summary card.
- **Home:** schedule summary, quick-access shortcuts, and latest-news heading.
- **Marketplace:** search field, category filters (when categories exist), and the first published listing (when one exists).
- **Media:** news/achievements/activities tabs and the first loaded content card (when one exists).

The tour host continues to omit targets that are not mounted, so empty feeds and unavailable optional controls are not represented by fabricated highlights. No action is executed by a tour; navigation and mutation behavior remain outside these visual explanations.

Verification for this slice: the Eino static contract test now asserts the additional keys are registered and attached to the intended screen widgets. Flutter Analyze/Build remains unavailable in this environment because Flutter/Dart SDK is not installed; device behavior remains unverified. No backend code, database migration, release version, or remote deployment was changed.


## 2026-12-26 — Remaining destination element-level tours

Added real Showcase anchors for the remaining conversational guide destinations:

- **Notifications:** unread-count summary and the first actual notification card (the list target is omitted when the inbox is empty).
- **Settings:** language selector area, the actual light/dark toggle, and the notification-preferences navigation control.
- **XP:** level/total-XP progress card and the badge collection.
- **More:** the actual services grid.
- **General chat:** the loaded message timeline (when available) and the message composer.
- **Feedback:** message category, details field, and submit button. The submit narration explicitly clarifies that Eino explains the control but does not submit on the student's behalf.

The tour registry and static contract test now cover these destinations. Existing routes and actions were not changed. Flutter/Dart compilation and device behavior remain unverified because the SDK is unavailable in this environment.
