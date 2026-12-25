# Eino streaming reliability fix

## Changes
- Added sanitized per-provider/per-model failure diagnostics to text-stream routing errors, including HTTP status, error code/name, attempt number, candidate routes, and skipped circuits.
- Logged the routing diagnostics for authentication, provider-capacity, and general provider failures without logging API credentials or message contents.
- Improved the Cloudflare Workers AI streaming adapter to validate the stream by its `getReader()` interface instead of `instanceof ReadableStream`, avoiding cross-realm stream rejection.
- Clarified the user-facing provider failure message while preserving the private-data routing boundary.
- Added a regression test proving private student prompts do not fall back to Free.ai or OpenRouter when those providers are not approved for private data.

## Privacy behavior retained
Private student chat remains restricted to providers approved for private data. Groq is eligible only when its zero-data-retention setting is explicitly confirmed. Free.ai, OpenRouter, and Gemini are not silently used for private chat.

## Validation
Passed:
- `node ci/eino_streaming_contract_test.mjs`
- `node ci/eino_reliability_check.mjs`
- `node ci/eino_provider_matrix_check.mjs`
- `python3 ci/eino_observability_check.py`
- `python3 ci/eino_provider_check.py`
- `python3 ci/eino_provider_budget_sql_check.py`
- Node syntax checks for the three changed JavaScript modules.

This patch improves diagnosis and stream compatibility. The exact cause of the reported production 502 still needs the new structured provider failure log from Cloudflare; the supplied request log alone does not identify the upstream provider error.
