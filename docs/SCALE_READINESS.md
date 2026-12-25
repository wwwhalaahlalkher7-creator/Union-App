# Union-App scale readiness

## What this pass changes

- Adds a daily, bounded cleanup for expired sessions, obsolete IP-rate buckets,
  anonymous usage telemetry, Eino rate/quota windows and old aggregate telemetry.
- Retains student accounts, academic materials, progress, chat, moderation data,
  audit logs and authentication audit history. Those datasets are deliberately
  excluded from automatic cleanup.
- Caps cleanup at 500 rows per table per daily run so a sudden backlog cannot
  create an unbounded delete transaction. If a backlog develops, subsequent
  daily runs continue draining it.
- Avoids Eino queue quota/lease reads when the queue is empty.
- Writes anonymous session metadata only on `session_start`; ordinary
  `screen_view` events no longer perform a redundant session UPSERT.

## Current low-cost capacity boundaries

The deployment is configured for Cloudflare Workers + D1 on the Free plan.
Cloudflare's published limits currently include:

- Workers: 100,000 requests per day and 10 ms CPU time per invocation.
- D1 Free: 5 million rows read per day, 100,000 rows written per day, 500 MB
  maximum size for an individual database, and 5 GB total D1 storage per account.

These are platform ceilings, not a measured student capacity guarantee. Actual
capacity depends on API calls per active student, data size, query plans,
analytics volume, notification activity and Eino usage. The Worker request
ceiling can be reached before the D1 read ceiling; D1 write usage can become the
constraint when many students generate progress, chat, reactions or analytics.

A useful planning equation is:

`daily active students ≈ available daily API requests / average API requests per student per day`

Do not plan at 100% of any free quota. Keep operational headroom for login
bursts, exams, notifications, imports and retries. Before a major enrollment
increase, inspect Cloudflare Workers request/CPU analytics and D1 rows-read,
rows-written and database-size metrics over representative busy days.

## Next scale gates

1. Measure requests, D1 rows read/written and p95 latency during a real student
   peak; do not infer capacity from local tests.
2. Add load tests using realistic concurrent login, home refresh, materials,
   schedule, chat and progress traffic.
3. If reads dominate, use query diagnostics and `EXPLAIN QUERY PLAN` before
   adding indexes; indexes reduce reads but increase storage and write work.
4. If requests dominate, reduce duplicate client fetches and introduce a
   carefully scoped cache for public, non-personalized content. Never cache
   student-specific or authorization-bearing responses publicly.
5. If writes dominate, batch high-volume writes where semantics allow and
   consider aggregating nonessential analytics. Preserve academic progress and
   user-generated content.
6. If the free quotas are insufficient after optimization, a higher plan or
   separately provisioned capacity will be required. This code change does not
   bypass Cloudflare's account-level limits.

## Validation boundary

The repository checks and Worker syntax checks can validate contracts and
logic. They cannot prove production throughput, because this ZIP does not
contain real Cloudflare usage metrics, production data volume or a deployed
load-test environment. Flutter SDK was not available in the inspection
container, so Android APK build and device performance still require CI/device
validation.
