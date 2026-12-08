# Improvement 04 — Account Security

## Changes

- Newly created and changed student/staff password hashes use versioned
  `pbkdf2-sha256-20000` metadata.
- The historic unversioned `pbkdf2-sha256` label remains mapped to 15,000 rounds,
  matching the previous implementation.
- Legacy student `legacy-sha256` hashes remain verifiable and are upgraded after a
  successful login. Older PBKDF2 student and staff hashes are also upgraded after
  successful login.
- Staff bootstrap, staff creation, admin password resets, student registration,
  student password changes, and student recovery resets share one hash-creation
  helper, so they cannot silently drift to different work factors.
- Upgrade writes include the previously verified hash in their `WHERE` clause,
  preventing a concurrent password reset/change from being overwritten.
- Unknown, malformed, missing-salt, and over-limit PBKDF2 metadata fails closed.

## Compatibility and migration

No D1 migration is required. Existing algorithm labels are preserved and interpreted
according to their historical work factor. Hashes are upgraded lazily when the user
next authenticates successfully; the user does not need to change their password.

## Runtime constraint

The new 20,000-round work factor is a conservative transitional setting for the
existing Cloudflare Workers Free deployment. It is deliberately not presented as
meeting OWASP's general PBKDF2-HMAC-SHA256 recommendation. Workers also has a hard
100,000-iteration PBKDF2 ceiling, while the Free plan has a 10 ms CPU budget per
request. Further increases require checking actual TRINEX Worker CPU-time metrics
and login latency before rollout.

## Validation

- API JavaScript syntax checks.
- Runtime WebCrypto tests for legacy SHA-256, legacy PBKDF2, versioned PBKDF2,
  incorrect passwords, malformed algorithms, and conditional lazy-upgrade writes.
- Authentication hardening, API contract, database schema, and release checks.

Reference material used for the runtime constraint:
- Cloudflare Workers limits: https://developers.cloudflare.com/workers/platform/limits/
- Cloudflare workerd PBKDF2 iteration discussion: https://github.com/cloudflare/workerd/issues/1346
- Independent real-Worker CPU measurements (Dec 4, 2026): https://devops-daily.com/posts/cloudflare-workers-free-plan-limits-measured
