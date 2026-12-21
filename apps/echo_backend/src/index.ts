import { createApp } from './app.js';
import type { KvLike } from './kv_cache.js';
import {
  AssrtProvider,
  OpenSubtitlesProvider,
  SubDlProvider,
} from './providers/subtitle_providers.js';
import { OpenAiCompatibleTranslationProvider } from './providers/translation_provider.js';

export interface WorkerEnv {
  ECHO_CACHE: KVNamespace;
  OPENSUBTITLES_API_KEY?: string;
  SUBDL_API_KEY?: string;
  ASSRT_TOKEN?: string;
  TRANSLATE_API_KEY?: string;
  TRANSLATE_ENDPOINT_URL?: string;
  TRANSLATE_MODEL?: string;
  CACHE_TTL_SECONDS?: string;
  RATE_LIMIT_PER_MIN?: string;
  GATEWAY_API_KEY?: string;
}

function wrapCloudflareKv(ns: KVNamespace): KvLike {
  return {
    get: (key) => ns.get(key),
    put: (key, value, options) => ns.put(key, value, options),
    delete: (key) => ns.delete(key),
  };
}

export default {
  fetch(request: Request, env: WorkerEnv, ctx: ExecutionContext): Promise<Response> {
    const cacheTtl = Number.parseInt(env.CACHE_TTL_SECONDS ?? '86400', 10) || 86400;
    const rateLimit = Number.parseInt(env.RATE_LIMIT_PER_MIN ?? '60', 10) || 60;

    const translator = new OpenAiCompatibleTranslationProvider(
      env.TRANSLATE_API_KEY,
      env.TRANSLATE_ENDPOINT_URL || 'https://api.openai.com/v1/chat/completions',
      env.TRANSLATE_MODEL || 'gpt-4o-mini',
    );

    const app = createApp({
      kv: wrapCloudflareKv(env.ECHO_CACHE),
      subtitleProviders: [
        new OpenSubtitlesProvider(env.OPENSUBTITLES_API_KEY),
        new SubDlProvider(env.SUBDL_API_KEY),
        new AssrtProvider(env.ASSRT_TOKEN),
      ],
      translationProvider: translator.isConfigured() ? translator : undefined,
      cacheTtlSeconds: cacheTtl,
      rateLimitPerMinute: rateLimit,
      gatewayApiKey: env.GATEWAY_API_KEY,
    });

    return Promise.resolve(app.fetch(request, env, ctx));
  },
};
