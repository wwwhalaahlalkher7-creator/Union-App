/** OpenRouter free-model adapter. Privacy routing is enforced per request. */
import { openAiCompatibleChat, openAiCompatibleChatStream } from './generic_openai.js';

const BASE_URL = 'https://openrouter.ai/api/v1';
const PRIVACY_PROVIDER_POLICY = Object.freeze({ data_collection: 'deny', zdr: true });

function args(args) {
  return {
    provider: 'openrouter', baseUrl: BASE_URL, apiKey: args.apiKey,
    providerOptions: PRIVACY_PROVIDER_POLICY,
    ...args,
  };
}

export function openRouterChat(argsInput) { return openAiCompatibleChat(args(argsInput)); }
export function openRouterChatStream(argsInput) { return openAiCompatibleChatStream(args(argsInput)); }
