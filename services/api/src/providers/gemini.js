/** Gemini Developer API adapter.
 * This adapter is intentionally restricted to explicitly classified public data.
 * Google's free tier permits product improvement use of submitted content, so it
 * must never receive private student prompts, uploads, or identity-bearing data.
 */
import { openAiCompatibleChat, openAiCompatibleChatStream } from './generic_openai.js';

export const GEMINI_DEFAULTS = Object.freeze({ text: 'gemini-3.8-flash' });
export const GEMINI_OPENAI_BASE_URL = 'https://generativelanguage.googleapis.com/v1beta/openai';

export function geminiChat(args) {
  return openAiCompatibleChat({
    ...args,
    provider: 'gemini',
    baseUrl: args.baseUrl || GEMINI_OPENAI_BASE_URL,
    apiKey: args.apiKey,
    model: args.model || GEMINI_DEFAULTS.text,
  });
}

export function geminiChatStream(args) {
  return openAiCompatibleChatStream({
    ...args,
    provider: 'gemini',
    baseUrl: args.baseUrl || GEMINI_OPENAI_BASE_URL,
    apiKey: args.apiKey,
    model: args.model || GEMINI_DEFAULTS.text,
  });
}
