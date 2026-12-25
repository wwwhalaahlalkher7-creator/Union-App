from pathlib import Path
root = Path(__file__).resolve().parents[1]
index = '\n'.join(p.read_text() for p in (root / 'services/api/src').rglob('*.js'))
registry = (root / 'services/api/src/providers/registry.js').read_text()
workflow_path = root / '.github/workflows/release.yml'
workflow = workflow_path.read_text(encoding='utf-8') if workflow_path.exists() else ''
wrangler = (root / 'services/api/wrangler.toml').read_text()
provider_file = root / 'services/api/src/providers/omniroute.js'
checks = {
    'omniroute adapter removed': not provider_file.exists(),
    'no omniroute runtime references': 'OMNIROUTE' not in index and 'omniroute' not in index.lower(),
    'capability registry exists': 'EINO_CAPABILITIES' in registry and 'getProvidersForCapability' in registry,
    'automatic task classification exists': 'classifyEinoTask' in registry and 'math' in registry and 'coding' in registry,
    'specialist models are opt-in': all(name in registry for name in ('EINO_GROQ_MATH_MODEL', 'EINO_GROQ_CODING_MODEL', 'EINO_GROQ_REASONING_MODEL')),
    'Gemini and OpenRouter are gated to public data': 'requiresPublicData' in registry and 'EINO_GEMINI_FREE_TIER_ONLY' in registry and 'EINO_OPENROUTER_FREE_ONLY' in registry,
    'Cloudflare Workers AI is wired with a private fallback model and no provider key': 'cloudflareChat' in index and 'EINO_CLOUDFLARE_TEXT_MODEL' in registry and 'EINO_CLOUDFLARE_TEXT_FALLBACK_MODEL' in registry and '[ai]' in wrangler,
    'OpenRouter enforces free and privacy routing': 'openrouter/free' in registry and "data_collection: 'deny'" in index and 'zdr: true' in index,
    'Mistral provider and deployment secret are removed': 'mistral' not in registry.lower() and not (root / 'services/api/src/providers/mistral.js').exists() and 'secret delete MISTRAL_API_KEY' in (root / 'ci/deploy_backend.sh').read_text(),
    'provider daily budget reservation exists': 'reserveProviderBudget' in (root / 'services/api/src/providers/router.js').read_text(),
    'provider budget migration exists': (root / 'services/api/migrations/0049_eino_provider_budget.sql').exists(),
    'text uses registry': 'getProvidersForCapability(ctx.env, EINO_CAPABILITIES.TEXT)' in index,
    'media uses capability registry': all(x in index for x in [
        'EINO_CAPABILITIES.VISION', 'EINO_CAPABILITIES.OCR',
        'EINO_CAPABILITIES.STT', 'EINO_CAPABILITIES.TTS'
    ]),
    'Free Image to Text is registered as an internal OCR fallback': 'free-image-to-text' in registry and 'FREE_IMAGE_TO_TEXT_API_KEY' in registry and 'freeImageToTextOcr' in index,
    'Exa public research adapter is key-gated and returns excerpts': 'api.exa.ai/search' in index and 'EXA_API_KEY' in index and 'contents: { highlights:' in index,
    'release workflow exists': bool(workflow),
    'no omniroute workflow references': 'OMNIROUTE' not in workflow and 'OmniRoute' not in workflow,
    'no omniroute wrangler references': 'OMNIROUTE' not in wrangler and 'OmniRoute' not in wrangler,
    'text model is explicit': 'EINO_TEXT_MODEL' in wrangler,
    'embedding provider is separate': 'EINO_EMBEDDING_BASE_URL' in index and 'EINO_EMBEDDING_MODEL' in index,
}
for k, v in checks.items(): print(('PASS' if v else 'FAIL'), k)
if not all(checks.values()): raise SystemExit(1)
print('EINO PROVIDER CHECK PASSED')
