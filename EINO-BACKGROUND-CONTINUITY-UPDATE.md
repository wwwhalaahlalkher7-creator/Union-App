# Eino background continuity update

## Implemented
- Leaving the Eino route no longer explicitly cancels the active SSE subscription.
- The active request continues while the Flutter process remains alive, and the completed answer is persisted to the conversation before checking whether the screen is still mounted.
- Keyboard metric changes preserve the current message-list offset, or keep the view pinned to the newest message when the user was already at the bottom. This keeps reference/source cards attached to their message while the viewport resizes.

## Not implemented in this update
- This is route/background continuity only. It does not survive Android process termination or force-stop.
- No temporary FCM notification is sent on completion, and no tap-to-conversation notification routing is added. Those require a durable server-side generation job and a dedicated data-only FCM path; the existing streaming provider call is currently aborted by the Worker when the request is cancelled. Do not deploy this as if that requirement were complete.
- Provider-side latency has not been changed; this update does not claim faster model inference.

## Validation
- Worker JavaScript syntax check: passed.
- Flutter/Dart analysis and APK build: not run because Flutter/Dart SDK is unavailable in this environment.
