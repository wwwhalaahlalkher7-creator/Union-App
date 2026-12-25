# Eino provider orchestration

## Runtime behavior

- Provider adapters remain isolated under `src/providers/`; the router is the only dispatch layer.
- Text tasks are classified conservatively as `general`, `math`, `coding`, or `reasoning` from the submitted message text. The classifier does not inspect student identity or database records.
- Specialist routes are opt-in through `EINO_GROQ_MATH_MODEL`, `EINO_GROQ_CODING_MODEL`, and `EINO_GROQ_REASONING_MODEL`. They are considered only for the matching task and only if the Groq provider key exists. No specialist model is enabled by default because model availability and free/paid entitlement depend on the provider account.
- A specialist failure falls back to the configured general routes. A single provider is called at a time.
- Provider-specific 401/402/403/404 and retryable transient failures can move to the next configured provider. Client/request validation errors (notably 400) do not fan out.
- Streaming may fail over only before the first visible token. After output starts, the existing stream-error behavior is preserved.
- Circuit breakers remain per provider/model in each Worker isolate.

## Optional provider request budgets

After applying migration `0049_eino_provider_budget.sql`, an operator may set any of:

- `EINO_PROVIDER_MISTRAL_DAILY_REQUEST_LIMIT`
- `EINO_PROVIDER_GROQ_DAILY_REQUEST_LIMIT`
- `EINO_PROVIDER_FREE_AI_DAILY_REQUEST_LIMIT`
- `EINO_PROVIDER_GEMINI_DAILY_REQUEST_LIMIT`

The limit is per provider and capability, counted by UTC day. A value of `0` disables that provider's outbound requests. An unset value leaves the provider without this additional cap; an invalid value fails closed and disables that provider. The counter is an atomic D1 upsert and records only aggregate request counts. A denied reservation skips the provider before making an upstream request. Keep these values aligned with the actual account/model quota; they are not inferred automatically from provider dashboards.

## Gemini Free-tier privacy gate

Gemini is not enabled in the shipped Wrangler vars. To make the optional route available, the operator must supply the Worker secret `EINO_GEMINI_API_KEY` (or `GEMINI_API_KEY`) and explicitly set `EINO_GEMINI_FREE_TIER_ONLY=true`. The route is still excluded unless the trusted server-side caller marks the entire request `dataClassification: 'public'`.

This restriction is intentional: Google's Gemini API pricing documentation states that Free-tier content may be used to improve Google's products. Therefore ordinary Eino student chats, private conversations, student uploads, personal information, and university-private materials must not be classified as public and must never be routed to Gemini Free tier. Do not enable a paid/billed project; a billed project can incur charges. The model default is `gemini-3.8-flash`, whose Standard Free-tier input and output are currently listed as free, but project eligibility and rate limits remain account-specific and can change. Verify the account's tier and live limits before enabling it.

## Deployment notes

- No provider key is stored in `wrangler.toml`, Flutter, or D1.
- No provider is enabled by this change in production configuration.
- Apply migration 0049 before setting provider daily request limits.
- No Worker deployment or secret changes are performed by local validation.
