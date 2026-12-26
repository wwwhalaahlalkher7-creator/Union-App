# Eino and student UI update

- Kept the existing Home screen `LightweightEntry` staggered entrances.
- Added staggered, reduced-motion-aware entrance animations to media cards, material subject groups, and subject material rows.
- Replaced the settings language-change transition with a full-page shimmer skeleton while the localized widget tree settles.
- Batched rapid Eino SSE deltas into short UI paint intervals to reduce rebuild pressure while preserving incremental streaming.

## Remaining architecture work

Eino generation still belongs to the active chat HTTP/SSE request. Leaving the route disposes its stream subscription, so this update does not claim background completion or completion notifications. Reliable background completion requires a persisted server-side generation job, a Worker-side processor with retry/idempotency, a completion push payload routed to the exact conversation, and client-side transient-notification handling that never writes to the in-app notification tables. That path was not safely completed in this UI-focused patch.

Flutter SDK was not available in the patch environment; Dart formatting, Flutter analyze, and APK build remain required in CI.
