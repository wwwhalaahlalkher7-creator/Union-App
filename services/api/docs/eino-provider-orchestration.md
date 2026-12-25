# Eino provider orchestration

- Provider adapters live under `src/providers/`; `router.js` is the only dispatch layer.
- Private text requests prefer Cloudflare Workers AI (`@cf/zai-org/glm-4.7-flash`) and fail over to the Cloudflare-hosted `@cf/google/gemma-4-26b-a4b-it` model if the primary model is unavailable. Groq joins the private-data pool only after its account-level Zero Data Retention setting is enabled and `EINO_GROQ_ZDR_CONFIRMED=true` is configured; otherwise Groq is internal-only. Cloudflare is accessed through the native `AI` binding; it needs no model-provider API key.
- Free.ai is available only for public/internal content because its request path may involve external model providers; it is explicitly marked for upstream data-practice review.
- OpenRouter Free Router and Gemini Free tier are public-only and appear in the separate privacy-review category: OpenRouter data handling depends on the selected upstream endpoint, while Gemini Free-tier prompts may be reviewed and used to improve Google products. OpenRouter requests additionally enforce `provider.data_collection=deny` and `provider.zdr=true`; the upstream provider remains a separate data processor and eligibility may fail when no matching endpoint exists.
- Missing data classification is treated as `private`. Do not trust a client-supplied classification for student chat. The server marks ordinary student conversations private.
- Groq ZDR is not assumed by the code. Confirm it in the Groq Console before changing `EINO_GROQ_ZDR_CONFIRMED` to true. Groq documents temporary reliability/abuse retention of up to 30 days when ZDR is not enabled.
- Groq specialist routes remain opt-in through `EINO_GROQ_MATH_MODEL`, `EINO_GROQ_CODING_MODEL`, `EINO_GROQ_REASONING_MODEL`, and `EINO_GROQ_ACADEMIC_MODEL`.

## Provider request budgets

- `EINO_PROVIDER_CLOUDFLARE_DAILY_REQUEST_LIMIT` (default 80 in the shipped Worker config)
- `EINO_PROVIDER_GROQ_DAILY_REQUEST_LIMIT`
- `EINO_PROVIDER_FREE_AI_DAILY_REQUEST_LIMIT`
- `EINO_PROVIDER_OPENROUTER_DAILY_REQUEST_LIMIT`
- `EINO_PROVIDER_GEMINI_DAILY_REQUEST_LIMIT`

Cloudflare's free Workers AI allocation is 10,000 Neurons/day on Workers Free. The configured request ceiling is an additional guardrail, not a precise neuron meter; monitor the Cloudflare dashboard and lower the cap if usage approaches the free allocation. Do not switch the account to Workers Paid or configure Unified Billing/prepaid credits.

## Public-only providers

OpenRouter Free models have a 50 requests/day ceiling on accounts with less than $10 lifetime credits purchased, and 20 requests/minute. The application selects `openrouter/free` and applies `data_collection=deny` plus `zdr=true`. Because provider-side data handling differs, OpenRouter and Gemini are never used for private student conversations. Gemini Free-tier prompts may be used to improve Google's products and may be reviewed; it remains public-only.
