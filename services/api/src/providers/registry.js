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
  const mistral = present(env.MISTRAL_API_KEY);
  const groq = present(env.GROQ_API_KEY);
  // Gemini Free-tier prompts may be used to improve Google's products. It is
  // therefore available only to an explicitly enabled, public-data-only path.
  const gemini = present(env.GEMINI_API_KEY || env.EINO_GEMINI_API_KEY) && bool(env.EINO_GEMINI_FREE_TIER_ONLY);
  return Object.freeze({
    mistral: { id:'mistral', enabled:mistral, priority:10, capabilities:['text','vision','ocr','stt','tts'] },
    groq: { id:'groq', enabled:groq, priority:20, capabilities:['text','vision','stt','tts'] },
    'free.ai': { id:'free.ai', enabled:free, priority:30, capabilities:['text','vision','ocr','stt','tts'] },
    gemini: { id:'gemini', enabled:gemini, priority:40, capabilities:['text'], requiresPublicData:true },
  });
}

export function getModelRegistry(env = {}) {
  const text = [
    { provider:'mistral', model:env.EINO_MISTRAL_TEXT_MODEL || 'mistral-small-2603', priority:10 },
    { provider:'groq', model:env.EINO_GROQ_TEXT_MODEL || 'openai/gpt-oss-120b', priority:20 },
    { provider:'free.ai', model:env.EINO_FREE_TEXT_MODEL || env.EINO_TEXT_MODEL || 'auto', priority:30 },
  ];
  // Specialist routes are opt-in. Do not silently activate models whose current
  // provider plan may be metered; configure only after confirming no-cost access.
  for (const [task, variable] of [['math','EINO_GROQ_MATH_MODEL'], ['coding','EINO_GROQ_CODING_MODEL'], ['reasoning','EINO_GROQ_REASONING_MODEL'], ['academic','EINO_GROQ_ACADEMIC_MODEL']]) {
    const model = String(env[variable] || '').trim();
    if (model) text.push({ provider:'groq', model, priority:5, task });
  }
  if (present(env.GEMINI_API_KEY || env.EINO_GEMINI_API_KEY) && bool(env.EINO_GEMINI_FREE_TIER_ONLY)) {
    text.push({ provider:'gemini', model:env.EINO_GEMINI_TEXT_MODEL || 'gemini-3.8-flash', priority:40, requiresPublicData:true });
  }
  return {
    text,
    vision: [
      { provider:'mistral', model:env.EINO_MISTRAL_VISION_MODEL || 'mistral-small-2603', priority:10 },
      { provider:'groq', model:env.EINO_GROQ_VISION_MODEL || 'qwen/qwen3.8-27b', priority:20 },
      { provider:'free.ai', model:env.EINO_FREE_VISION_MODEL || 'auto', priority:30 },
    ],
    ocr: [
      { provider:'mistral', model:env.EINO_MISTRAL_OCR_MODEL || 'mistral-ocr-latest', priority:10 },
      { provider:'free.ai', model:env.EINO_FREE_OCR_MODEL || 'got-ocr2', priority:30 },
    ],
    stt: [
      { provider:'groq', model:env.EINO_GROQ_STT_MODEL || 'whisper-large-v3-turbo', priority:10 },
      { provider:'mistral', model:env.EINO_MISTRAL_STT_MODEL || 'voxtral-mini-2602', priority:20 },
      { provider:'free.ai', model:env.EINO_FREE_STT_MODEL || 'whisper', priority:30 },
    ],
    tts: [
      { provider:'mistral', model:env.EINO_MISTRAL_TTS_MODEL || 'voxtral-mini-tts-3-0', priority:10 },
      { provider:'groq', model:env.EINO_GROQ_TTS_MODEL || 'canopylabs/orpheus-arabic-saudi', priority:20 },
      { provider:'free.ai', model:env.EINO_FREE_TTS_MODEL || 'kokoro', priority:30 },
    ],
  };
}

export function getRoutesForCapability(env, capability, options = {}) {
  const providers = getProviderRegistry(env);
  const task = String(options.task || 'general');
  const isPublic = options.dataClassification === 'public';
  const models = getModelRegistry(env)[capability] || [];
  return models.filter((route) => {
    const provider = providers[route.provider];
    if (!provider?.enabled || !provider.capabilities.includes(capability)) return false;
    if (route.requiresPublicData || provider.requiresPublicData) return isPublic;
    if (route.task && route.task !== task) return false;
    return true;
  }).sort((a,b) => a.priority - b.priority);
}

export function getProvidersForCapability(env, capability, options = {}) {
  return [...new Set(getRoutesForCapability(env, capability, options).map((route) => route.provider))];
}
