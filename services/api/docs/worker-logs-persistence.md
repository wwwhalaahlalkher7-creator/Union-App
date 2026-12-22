# Worker log persistence

The Worker now enables Cloudflare Workers Logs in `wrangler.toml` with full
head sampling and query-string redaction. This stores invocation logs, custom
`console` logs, errors, and uncaught exceptions in Cloudflare rather than
making the temporary Live/Tail stream the only way to inspect activity.

## Important distinction

A stopped Live/Tail view does not mean the Worker stopped. Cloudflare's
real-time tail is a temporary streaming session (Wrangler tail sessions may
reconnect/expire); the Worker itself is event-driven and does not need manual
restarts. Open **Workers & Pages → leo-association-api → Observability** to
query persisted logs after the live stream disconnects.

## Retention and free allowance

Cloudflare currently documents a maximum retention of 7 days and a Free-plan
account ingestion allowance of 500 MB/day shared across observability data.
Sampling is set to 100% here for useful diagnostics. If account-wide ingestion
approaches the allowance, reduce `head_sampling_rate` rather than enabling a
paid destination. Query strings are redacted to reduce accidental exposure.

## Deployment

Deploy the Worker from `services/api` using the existing CI deployment path or
`npx wrangler deploy`. No D1 migration, secret, binding, application version,
or backend displayed-version change is required.
