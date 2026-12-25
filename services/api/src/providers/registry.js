/** Capability-first provider and model registry. No provider is globally mandatory. */
export const EINO_CAPABILITIES = Object.freeze({ TEXT:'text', VISION:'vision', OCR:'ocr', STT:'stt', TTS:'tts', EMBEDDINGS:'embeddings' });

const bool = (v) => String(v || '').trim().toLowerCase() === 'true';
const present = (v) => Boolean(String(v || '').trim());

export function classifyEinoTask(input) {
  const messages = Array.isArray(input) ? input : Array.isArray(input?.messages) ? input.messages : [];
  const text = messages.map((message) => typeof message?.content === 'string' ? message.content : '')
    .join(' ').toLowerCase();
  if (!text) return 'general';
  if (/(\b(code|coding|program|programming|debug|bug|refactor|javascript|typescript|python|dart|flutter|sql|api|compiler)\b|برمج|كود|شفرة|تصحيح|خطأ برمج|دارت|فلاتر|بايثون|جافاسكربت)/i.test(text)) return 'coding';
  if (/(\b(academic|study|learn|teach|quiz|flashcard|research|science|engineering|chemistry|biology)\b|أكاديمي|دراسة|تعلم|علمني|اختبار|بطاقات مراجعة|بحث علمي|علوم|كيمياء|أحياء)/i.test(text)) return 'academic';
  if (/(\b(math|mathematics|calculus|derivative|differentiat|integral|equation|matrix|vector|probability|geometry|physics|solve)\b|رياضيات|تفاضل|تكامل|اشتقاق|مشتق|معادلات|مصفوف|متجه|احتمال|هندسة|فيزياء|احسب|حل المسأ)/i.test(text)) return 'math';
  if (/(\b(reason|reasoning|prove|proof|analy[sz]e|logic|multi.step)\b|استدلال|برهن|اثبت|حلل بعمق|تحليل منطقي)/i.test(text)) return 'reasoning';
  return 'general';
}

export function getProviderRegistry(env = {}) {
  const free = present(env.FREE_AI_BASE_URL) && present(env.FREE_AI_API_KEY);
  const groq = present(env.GROQ_API_KEY);
  const cloudflare = Boolean(env.AI && typeof env.AI.run === 'function') && bool(env.EINO_CLOUDFLARE_AI_ENABLED || 'true');
  const openrouter = present(env.OPENROUTER_API_KEY || env.EINO_OPENROUTER_API_KEY) && bool(env.EINO_OPENROUTER_FREE_ONLY || 'true');
  // Gemini Free-tier prompts may be used to improve Google's products. It is
  // therefore available only to an explicitly enabled, public-data-only path.
  const gemini = present(env.GEMINI_API_KEY || env.EINO_GEMINI_API_KEY) && bool(env.EINO_GEMINI_FREE_TIER_ONLY);
  return Object.freeze({
    cloudflare: { id:'cloudflare', enabled:cloudflare, priority:10, capabilities:['text'], dataTier:'private', privacyProfile:'cloudflare-workers-ai-zero-data-retention' },
    groq: { id:'groq', enabled:groq, priority:20, capabilities:['text','vision','stt','tts'], dataTier:bool(env.EINO_GROQ_ZDR_CONFIRMED) ? 'private' : 'internal', privacyProfile:bool(env.EINO_GROQ_ZDR_CONFIRMED) ? 'zero-data-retention-confirmed' : 'temporary-reliability-retention-until-zdr' },
    'free.ai': { id:'free.ai', enabled:free, priority:30, capabilities:['text','vision','ocr','stt','tts'], dataTier:'internal', privacyProfile:'external-model-provider-routing-review-required' },
    'free-image-to-text': { id:'free-image-to-text', enabled:present(env.FREE_IMAGE_TO_TEXT_API_KEY), priority:40, capabilities:['ocr'], dataTier:'internal', privacyProfile:'uploaded-file-deleted-after-processing-vendor-claim' },
    openrouter: { id:'openrouter', enabled:openrouter, priority:40, capabilities:['text'], requiresPublicData:true, freeOnly:true, privacyProfile:'upstream-provider-dependent-zdr-and-no-data-collection-requested' },
    gemini: { id:'gemini', enabled:gemini, priority:50, capabilities:['text'], requiresPublicData:true, privacyProfile:'may-be-reviewed-and-used-for-product-improvement' },
  });
}

export function getModelRegistry(env = {}) {
  const text = [
    { provider:'cloudflare', model:env.EINO_CLOUDFLARE_TEXT_MODEL || '@cf/zai-org/glm-4.7-flash', priority:10 },
    // Keep a second Cloudflare-hosted, Free-plan-compatible model available
    // when the primary model is unavailable for this account or task.
    { provider:'cloudflare', model:env.EINO_CLOUDFLARE_TEXT_FALLBACK_MODEL || '@cf/google/gemma-4-26b-a4b-it', priority:11 },
    { provider:'groq', model:env.EINO_GROQ_TEXT_MODEL || 'openai/gpt-oss-120b', priority:20 },
    { provider:'free.ai', model:env.EINO_FREE_TEXT_MODEL || env.EINO_TEXT_MODEL || 'auto', priority:30 },
    { provider:'openrouter', model:env.EINO_OPENROUTER_TEXT_MODEL || 'openrouter/free', priority:40, requiresPublicData:true },
  ];
  for (const [task, variable] of [['math','EINO_GROQ_MATH_MODEL'], ['coding','EINO_GROQ_CODING_MODEL'], ['reasoning','EINO_GROQ_REASONING_MODEL'], ['academic','EINO_GROQ_ACADEMIC_MODEL']]) {
    const model = String(env[variable] || '').trim();
    if (model) text.push({ provider:'groq', model, priority:5, task });
  }
  if (present(env.GEMINI_API_KEY || env.EINO_GEMINI_API_KEY) && bool(env.EINO_GEMINI_FREE_TIER_ONLY)) {
    text.push({ provider:'gemini', model:env.EINO_GEMINI_TEXT_MODEL || 'gemini-3.8-flash', priority:50, requiresPublicData:true });
  }
  return {
    text,
    vision: [
      { provider:'groq', model:env.EINO_GROQ_VISION_MODEL || 'qwen/qwen3.8-27b', priority:10 },
      { provider:'free.ai', model:env.EINO_FREE_VISION_MODEL || 'auto', priority:20 },
    ],
    ocr: [
      { provider:'free.ai', model:env.EINO_FREE_OCR_MODEL || 'got-ocr2', priority:10 },
      { provider:'free-image-to-text', model:'free-image-to-text', priority:20 },
    ],
    stt: [
      { provider:'groq', model:env.EINO_GROQ_STT_MODEL || 'whisper-large-v3-turbo', priority:10 },
      { provider:'free.ai', model:env.EINO_FREE_STT_MODEL || 'whisper', priority:20 },
    ],
    tts: [
      { provider:'groq', model:env.EINO_GROQ_TTS_MODEL || 'canopylabs/orpheus-arabic-saudi', priority:10 },
      { provider:'free.ai', model:env.EINO_FREE_TTS_MODEL || 'kokoro', priority:20 },
    ],
  };
}

export function getRoutesForCapability(env, capability, options = {}) {
  const providers = getProviderRegistry(env);
  const task = String(options.task || 'general');
  // Missing classification is treated as private (fail closed).
  const classification = ['public','internal','private'].includes(options.dataClassification) ? options.dataClassification : 'private';
  const models = getModelRegistry(env)[capability] || [];
  return models.filter((route) => {
    const provider = providers[route.provider];
    if (!provider?.enabled || !provider.capabilities.includes(capability)) return false;
    if (route.requiresPublicData || provider.requiresPublicData) return classification === 'public';
    if (provider.dataTier === 'private' && !['private','internal','public'].includes(classification)) return false;
    if (provider.dataTier === 'internal' && classification === 'private') return false;
    if (route.task && route.task !== task) return false;
    return true;
  }).sort((a,b) => a.priority - b.priority);
}

export function getProvidersForCapability(env, capability, options = {}) {
  return [...new Set(getRoutesForCapability(env, capability, options).map((route) => route.provider))];
}
