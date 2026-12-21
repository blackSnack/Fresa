import { Hono } from 'hono';

import {
  bytesToBase64,
  type KvLike,
  MAX_SUBTITLE_BYTES,
  MemoryKvStore,
  sha256Hex,
  SUBTITLE_CACHE_TTL_SECONDS,
} from './kv_cache.js';
import {
  type SubtitleProvider,
  type SubtitleSearchItem,
  SubtitlePayloadTooLargeError,
  UpstreamProviderError,
} from './providers/subtitle_providers.js';
import {
  type TranslationCueOutput,
  type TranslationProvider,
  TranslationUpstreamError,
} from './providers/translation_provider.js';
import { checkRateLimit } from './rate_limit.js';
import {
  SubtitleDownloadRequestSchema,
  type SubtitleProviderName,
  SubtitleSearchRequestSchema,
  TranslateRequestSchema,
} from './schemas.js';

export interface AppDeps {
  kv?: KvLike;
  subtitleProviders?: SubtitleProvider[];
  translationProvider?: TranslationProvider;
  cacheTtlSeconds?: number;
  rateLimitPerMinute?: number;
  gatewayApiKey?: string;
  nowMs?: () => number;
}

export function createApp(deps: AppDeps = {}): Hono {
  const app = new Hono();
  const kv = deps.kv ?? new MemoryKvStore(deps.nowMs);
  const providers = deps.subtitleProviders ?? [];
  const ttlSeconds = deps.cacheTtlSeconds ?? SUBTITLE_CACHE_TTL_SECONDS;
  const rateLimitPerMinute = deps.rateLimitPerMinute ?? 60;
  const requiredApiKey = (deps.gatewayApiKey ?? '').trim();
  const nowMs = deps.nowMs ?? (() => Date.now());

  if (requiredApiKey.length > 0) {
    app.use('/v1/*', async (c, next) => {
      const auth = (c.req.header('authorization') ?? '').trim();
      if (auth !== `Bearer ${requiredApiKey}`) {
        return c.json({ error: 'Unauthorized' }, 401);
      }
      await next();
    });
  }

  const getClientKey = (req: Request): string => {
    const forwarded =
      req.headers.get('cf-connecting-ip') ??
      req.headers.get('x-forwarded-for') ??
      'anonymous';
    return forwarded.split(',')[0].trim() || 'anonymous';
  };

  app.get('/health', (c) =>
    c.json({ ok: true, service: 'echo-speak-gateway', version: '0.2.0' }),
  );

  app.post('/v1/subtitles/search', async (c) => {
    const rl = await checkRateLimit(kv, getClientKey(c.req.raw), {
      limitPerMinute: rateLimitPerMinute,
      nowMs: nowMs(),
    });
    if (!rl.allowed) {
      c.header('Retry-After', String(rl.retryAfterSeconds));
      return c.json({ error: 'Rate limit exceeded' }, 429);
    }

    let rawJson: unknown;
    try {
      rawJson = await c.req.json();
    } catch {
      return c.json({ error: 'Invalid JSON request body' }, 400);
    }

    const parsed = SubtitleSearchRequestSchema.safeParse(rawJson);
    if (!parsed.success) {
      return c.json(
        { error: 'Validation failed', details: parsed.error.issues },
        400,
      );
    }

    const reqData = parsed.data;
    const cacheKeyHash = await sha256Hex(
      JSON.stringify({
        q: reqData.query.toLowerCase(),
        l: reqData.language ?? '',
        s: reqData.season ?? 0,
        e: reqData.episode ?? 0,
        lim: reqData.limit,
      }),
    );
    const cacheKey = `sub:search:v1:${cacheKeyHash}`;

    const cachedRaw = await kv.get(cacheKey);
    if (cachedRaw) {
      const cached = JSON.parse(cachedRaw) as {
        items: SubtitleSearchItem[];
        warnings: string[];
      };
      return c.json({
        items: cached.items,
        cached: true,
        warnings: cached.warnings,
      });
    }

    const activeProviders = providers.filter((p) => p.isConfigured());
    const warnings: string[] = providers
      .filter((p) => !p.isConfigured())
      .map((p) => `${p.name} skipped: not configured`);

    const controller = new AbortController();
    const settled = await Promise.allSettled(
      activeProviders.map((p) => p.search(reqData, controller.signal)),
    );

    const dedup = new Map<string, SubtitleSearchItem>();
    let successCount = 0;

    for (let i = 0; i < settled.length; i++) {
      const outcome = settled[i];
      const providerName = activeProviders[i].name;
      if (outcome.status === 'fulfilled') {
        successCount++;
        for (const item of outcome.value) {
          const key = `${item.provider}:${item.downloadToken}`;
          if (!dedup.has(key)) {
            dedup.set(key, item);
          }
        }
      } else {
        const msg =
          outcome.reason instanceof UpstreamProviderError
            ? `${providerName} unavailable (HTTP ${outcome.reason.statusCode})`
            : `${providerName} search failed`;
        warnings.push(msg);
      }
    }

    const items = Array.from(dedup.values())
      .sort((a, b) => b.downloadCount - a.downloadCount)
      .slice(0, reqData.limit);

    if (successCount > 0) {
      await kv.put(cacheKey, JSON.stringify({ items, warnings }), {
        expirationTtl: ttlSeconds,
      });
    }

    return c.json({ items, cached: false, warnings });
  });

  app.post('/v1/subtitles/download', async (c) => {
    const rl = await checkRateLimit(kv, getClientKey(c.req.raw), {
      limitPerMinute: rateLimitPerMinute,
      nowMs: nowMs(),
    });
    if (!rl.allowed) {
      c.header('Retry-After', String(rl.retryAfterSeconds));
      return c.json({ error: 'Rate limit exceeded' }, 429);
    }

    let rawJson: unknown;
    try {
      rawJson = await c.req.json();
    } catch {
      return c.json({ error: 'Invalid JSON request body' }, 400);
    }

    const parsed = SubtitleDownloadRequestSchema.safeParse(rawJson);
    if (!parsed.success) {
      return c.json(
        { error: 'Validation failed', details: parsed.error.issues },
        400,
      );
    }

    const reqData = parsed.data;
    const tokenHash = await sha256Hex(reqData.downloadToken);
    const cacheKey = `sub:dl:v1:${reqData.provider}:${tokenHash}`;

    const cachedRaw = await kv.get(cacheKey);
    if (cachedRaw) {
      const cached = JSON.parse(cachedRaw) as {
        fileName: string;
        encoding: string;
        contentBase64: string;
        format: string;
      };
      return c.json({ ...cached, cached: true });
    }

    const provider = providers.find(
      (p) => p.name === (reqData.provider as SubtitleProviderName),
    );
    if (!provider || !provider.isConfigured()) {
      return c.json(
        { error: `Subtitle provider ${reqData.provider} is not configured` },
        503,
      );
    }

    const controller = new AbortController();
    try {
      const payload = await provider.download(
        reqData.downloadToken,
        reqData.fileName,
        controller.signal,
      );
      if (payload.bytes.byteLength > MAX_SUBTITLE_BYTES) {
        throw new SubtitlePayloadTooLargeError(payload.bytes.byteLength);
      }
      const responsePayload = {
        fileName: payload.fileName,
        encoding: 'base64',
        contentBase64: bytesToBase64(payload.bytes),
        format: payload.format,
      };
      await kv.put(cacheKey, JSON.stringify(responsePayload), {
        expirationTtl: ttlSeconds,
      });
      return c.json({ ...responsePayload, cached: false });
    } catch (err) {
      if (err instanceof SubtitlePayloadTooLargeError) {
        return c.json({ error: 'Subtitle file exceeds 5 MiB limit' }, 413);
      }
      if (err instanceof UpstreamProviderError) {
        return c.json(
          { error: `Upstream subtitle error (${err.statusCode})` },
          502,
        );
      }
      return c.json({ error: 'Failed to download subtitle' }, 502);
    }
  });

  app.post('/v1/translate', async (c) => {
    const rl = await checkRateLimit(kv, getClientKey(c.req.raw), {
      limitPerMinute: rateLimitPerMinute,
      nowMs: nowMs(),
    });
    if (!rl.allowed) {
      c.header('Retry-After', String(rl.retryAfterSeconds));
      return c.json({ error: 'Rate limit exceeded' }, 429);
    }

    let rawJson: unknown;
    try {
      rawJson = await c.req.json();
    } catch {
      return c.json({ error: 'Invalid JSON request body' }, 400);
    }

    const parsed = TranslateRequestSchema.safeParse(rawJson);
    if (!parsed.success) {
      return c.json(
        { error: 'Validation failed', details: parsed.error.issues },
        400,
      );
    }

    const reqData = parsed.data;
    const src = reqData.sourceLang.toLowerCase();
    const dst = reqData.targetLang.toLowerCase();

    if (src === dst) {
      return c.json({
        translations: reqData.items.map((item) => ({
          index: item.index,
          text: item.text,
        })),
        cachedCount: reqData.items.length,
        translatedCount: 0,
      });
    }

    const resolved = new Map<number, string>();
    const cacheKeysByIndex = new Map<number, string>();
    const misses: Array<{ index: number; text: string }> = [];

    for (const item of reqData.items) {
      const textHash = await sha256Hex(item.text);
      const cacheKey = `trans:v1:${src}:${dst}:${textHash}`;
      cacheKeysByIndex.set(item.index, cacheKey);
      const hit = await kv.get(cacheKey);
      if (hit !== null) {
        resolved.set(item.index, hit);
      } else {
        misses.push(item);
      }
    }

    let translatedCount = 0;
    if (misses.length > 0) {
      if (!deps.translationProvider) {
        return c.json({ error: 'Translation provider is not configured' }, 503);
      }
      try {
        const controller = new AbortController();
        const fresh = await deps.translationProvider.translateBatch(
          {
            sourceLang: src,
            targetLang: dst,
            items: misses,
          },
          controller.signal,
        );
        for (const out of fresh) {
          resolved.set(out.index, out.text);
          const k = cacheKeysByIndex.get(out.index);
          if (k) {
            await kv.put(k, out.text, { expirationTtl: ttlSeconds });
          }
          translatedCount++;
        }
      } catch (err) {
        if (err instanceof TranslationUpstreamError) {
          const code = err.statusCode === 503 ? 503 : 502;
          return c.json({ error: err.message }, code);
        }
        return c.json({ error: 'Translation failed' }, 502);
      }
    }

    const translations: TranslationCueOutput[] = reqData.items.map((item) => ({
      index: item.index,
      text: resolved.get(item.index) ?? item.text,
    }));

    return c.json({
      translations,
      cachedCount: reqData.items.length - misses.length,
      translatedCount,
    });
  });

  return app;
}
