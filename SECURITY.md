# Security Policy

## Reporting a vulnerability

Please do not report security vulnerabilities through public GitHub issues.

For a private report, contact the project maintainer through the private security
channel configured for this repository. Include enough detail to reproduce the
issue safely, but do not include real student data, credentials, API keys, or
other sensitive information.

## Scope

Security-sensitive areas include:

- Authentication and session handling
- Staff/admin authorization
- Public and admin API endpoints
- Cloudflare Worker and D1 access
- Eino provider credentials and routing
- Website/admin XSS and browser security controls
- Android release signing and update mechanisms

## Secrets

Never commit:

- `.env` files containing real values
- Cloudflare, Groq, Free.ai, OpenRouter, or Google tokens
- Android keystores or `key.properties`
- Student exports or production database dumps
- Access or refresh tokens

See `docs/CONFIGURATION.md` for operational configuration guidance.

## Password hash compatibility

Student and staff passwords use PBKDF2-HMAC-SHA256 with a unique random salt.
New records store a versioned algorithm identifier (`pbkdf2-sha256-<iterations>`)
so verification always uses the exact work factor with which the record was created.
The historical `pbkdf2-sha256` identifier remains mapped to 15,000 iterations, and
legacy student SHA-256 records remain verifiable only to allow an upgrade after a
successful login. Upgrades are conditional on the previously verified hash so a
concurrent password reset is not overwritten.

The current new-record work factor is 20,000 iterations as a conservative
transitional value for the existing Cloudflare Workers Free runtime budget. It is
not the OWASP PBKDF2-HMAC-SHA256 recommendation. Cloudflare Workers also rejects
PBKDF2 derivations above 100,000 iterations, and the Free plan allows 10 ms of CPU
per request. A third-party real-Worker measurement reported 20,000 rounds at a
4 ms median / 7 ms worst case, while higher settings had occasional overruns; this
is a sizing reference, not a measurement of TRINEX's own account. Increasing the
work factor further requires checking CPU time and authentication latency in the
deployed Worker first.

References:
- Cloudflare Workers limits: https://developers.cloudflare.com/workers/platform/limits/
- Cloudflare workerd PBKDF2 iteration discussion: https://github.com/cloudflare/workerd/issues/1346
- Independent real-Worker CPU measurements (Dec 4, 2026): https://devops-daily.com/posts/cloudflare-workers-free-plan-limits-measured
