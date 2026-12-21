import { describe, expect, it } from 'vitest';

import { createApp } from '../src/app.js';
import { MemoryKvStore } from '../src/kv_cache.js';
import {
  type SubtitleDownloadPayload,
  type SubtitleProvider,
  type SubtitleSearchItem,
  UpstreamProviderError,
} from '../src/providers/subtitle_providers.js';
import type { TranslationProvider } from '../src/providers/translation_provider.js';

function createFakeSubtitleProvider(
  name: 'opensubtitles' | 'subdl' | 'assrt',
  opts: {
    items?: SubtitleSearchItem[];
    failSearch?: boolean;
    payloadBytes?: Uint8Array;
    onSearch?: () => void;
    onDownload?: () => void;
  } = {},
): SubtitleProvider {
  return {
    name,
    isConfigured: () => true,
    async search() {
      opts.onSearch?.();
      if (opts.failSearch) {
        throw new UpstreamProviderError(name, 503, `${name} SECRET_SHOULD_NOT_LEAK`);
      }
      return opts.items ?? [];
    },
    async download(token, fileNameHint): Promise<SubtitleDownloadPayload> {
      opts.onDownload?.();
      return {
        fileName: fileNameHint ?? `${name}_${token}.srt`,
        format: 'srt',
        bytes:
          opts.payloadBytes ??
          new TextEncoder().encode(
            '1\n00:00:01,000 --> 00:00:03,000\nHello from gateway.\n',
          ),
      };
    },
  };
}

describe('Echo Speak Cloudflare Workers Gateway (#23)', () => {
  it('returns healthy status and rejects invalid Zod payloads with 400', async () => {
    const app = createApp();
    const health = await app.request('/health');
    expect(health.status).toBe(200);
    expect(await health.json()).toMatchObject({ ok: true });

    const badSearch = await app.request('/v1/subtitles/search', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ query: '' }),
    });
    expect(badSearch.status).toBe(400);

    const badTranslate = await app.request('/v1/translate', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        sourceLang: 'en',
        targetLang: 'zh',
        items: [
          { index: 0, text: 'a' },
          { index: 0, text: 'duplicate index' },
        ],
      }),
    });
    expect(badTranslate.status).toBe(400);
  });

  it('fans out search in parallel, survives partial provider failure, and caches 24h in KV', async () => {
    let clockMs = 1_700_000_000_000;
    const kv = new MemoryKvStore(() => clockMs);
    let openSubCalls = 0;

    const app = createApp({
      kv,
      nowMs: () => clockMs,
      cacheTtlSeconds: 86400,
      subtitleProviders: [
        createFakeSubtitleProvider('opensubtitles', {
          onSearch: () => openSubCalls++,
          items: [
            {
              id: 'os-1',
              provider: 'opensubtitles',
              title: 'Inception (2010)',
              language: 'en',
              format: 'srt',
              downloadCount: 5000,
              releaseName: 'Inception.2010.1080p.BluRay',
              downloadToken: 'tok-os-1',
            },
          ],
        }),
        createFakeSubtitleProvider('subdl', {
          failSearch: true,
        }),
        createFakeSubtitleProvider('assrt', {
          items: [
            {
              id: 'assrt-2',
              provider: 'assrt',
              title: 'Inception Bilingual',
              language: 'zh',
              format: 'ass',
              downloadCount: 900,
              releaseName: 'Inception.cht.chs',
              downloadToken: 'tok-assrt-2',
            },
          ],
        }),
      ],
    });

    const first = await app.request('/v1/subtitles/search', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ query: 'Inception' }),
    });
    expect(first.status).toBe(200);
    const body1 = (await first.json()) as {
      items: SubtitleSearchItem[];
      cached: boolean;
      warnings: string[];
    };
    expect(body1.cached).toBe(false);
    expect(body1.items.map((i) => i.id)).toEqual(['os-1', 'assrt-2']);
    expect(body1.warnings).toContain('subdl unavailable (HTTP 503)');
    expect(openSubCalls).toBe(1);

    // Second call hits 24h KV cache cleanly
    const second = await app.request('/v1/subtitles/search', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ query: 'inception' }),
    });
    const body2 = (await second.json()) as { cached: boolean };
    expect(body2.cached).toBe(true);
    expect(openSubCalls).toBe(1);

    // Advance clock past 24h -> cache expires cleanly
    clockMs += 86401 * 1000;
    const third = await app.request('/v1/subtitles/search', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ query: 'Inception' }),
    });
    const body3 = (await third.json()) as { cached: boolean };
    expect(body3.cached).toBe(false);
    expect(openSubCalls).toBe(2);
  });

  it('caches subtitle downloads in KV and rejects files larger than 5 MiB', async () => {
    let dlCalls = 0;
    const kv = new MemoryKvStore();
    const hugeBytes = new Uint8Array(5 * 1024 * 1024 + 10);

    const app = createApp({
      kv,
      subtitleProviders: [
        createFakeSubtitleProvider('opensubtitles', {
          onDownload: () => dlCalls++,
        }),
        createFakeSubtitleProvider('subdl', {
          payloadBytes: hugeBytes,
        }),
      ],
    });

    const dl1 = await app.request('/v1/subtitles/download', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        provider: 'opensubtitles',
        downloadToken: 'tok-123',
        fileName: 'lesson.srt',
      }),
    });
    expect(dl1.status).toBe(200);
    const json1 = (await dl1.json()) as {
      fileName: string;
      contentBase64: string;
      cached: boolean;
    };
    expect(json1.cached).toBe(false);
    expect(json1.fileName).toBe('lesson.srt');
    expect(atob(json1.contentBase64)).toContain('Hello from gateway.');
    expect(dlCalls).toBe(1);

    // Second download hits KV cache without calling provider
    const dl2 = await app.request('/v1/subtitles/download', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        provider: 'opensubtitles',
        downloadToken: 'tok-123',
      }),
    });
    const json2 = (await dl2.json()) as { cached: boolean };
    expect(json2.cached).toBe(true);
    expect(dlCalls).toBe(1);

    // Oversized subtitle triggers 413
    const oversized = await app.request('/v1/subtitles/download', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        provider: 'subdl',
        downloadToken: 'huge',
      }),
    });
    expect(oversized.status).toBe(413);
  });

  it('translates batches with per-cue KV caching and enforces rate limits (429 + Retry-After)', async () => {
    const kv = new MemoryKvStore();
    const seenBatchSizes: number[] = [];

    const mockTranslator: TranslationProvider = {
      async translateBatch({ items }) {
        seenBatchSizes.push(items.length);
        return items.map((item) => ({
          index: item.index,
          text: `[ZH] ${item.text}`,
        }));
      },
    };

    const app = createApp({
      kv,
      translationProvider: mockTranslator,
      rateLimitPerMinute: 3,
      nowMs: () => 1_700_000_010_000,
    });

    // Call 1: translates both cues
    const res1 = await app.request('/v1/translate', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-forwarded-for': '203.0.113.10',
      },
      body: JSON.stringify({
        sourceLang: 'en',
        targetLang: 'zh',
        items: [
          { index: 0, text: 'Good morning.' },
          { index: 1, text: 'See you tomorrow.' },
        ],
      }),
    });
    expect(res1.status).toBe(200);
    expect(await res1.json()).toEqual({
      translations: [
        { index: 0, text: '[ZH] Good morning.' },
        { index: 1, text: '[ZH] See you tomorrow.' },
      ],
      cachedCount: 0,
      translatedCount: 2,
    });
    expect(seenBatchSizes).toEqual([2]);

    // Call 2: 1 cached cue + 1 new cue -> upstream only translates the new cue!
    const res2 = await app.request('/v1/translate', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-forwarded-for': '203.0.113.10',
      },
      body: JSON.stringify({
        sourceLang: 'en',
        targetLang: 'zh',
        items: [
          { index: 0, text: 'Good morning.' },
          { index: 1, text: 'Nice weather today.' },
        ],
      }),
    });
    expect(res2.status).toBe(200);
    expect(await res2.json()).toEqual({
      translations: [
        { index: 0, text: '[ZH] Good morning.' },
        { index: 1, text: '[ZH] Nice weather today.' },
      ],
      cachedCount: 1,
      translatedCount: 1,
    });
    expect(seenBatchSizes).toEqual([2, 1]);

    // Call 3 reaches limit=3; Call 4 gets 429 + Retry-After
    const res3 = await app.request('/v1/translate', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-forwarded-for': '203.0.113.10',
      },
      body: JSON.stringify({
        sourceLang: 'en',
        targetLang: 'en',
        items: [{ index: 0, text: 'Echo' }],
      }),
    });
    expect(res3.status).toBe(200);

    const res4 = await app.request('/v1/translate', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-forwarded-for': '203.0.113.10',
      },
      body: JSON.stringify({
        sourceLang: 'en',
        targetLang: 'en',
        items: [{ index: 0, text: 'Blocked' }],
      }),
    });
    expect(res4.status).toBe(429);
    expect(res4.headers.get('Retry-After')).toBeTruthy();
  });

  it('enforces optional Bearer authentication when gatewayApiKey is configured', async () => {
    const app = createApp({
      gatewayApiKey: 'secret-gateway-token',
      subtitleProviders: [],
    });

    // /health stays accessible without auth for readiness checks.
    const health = await app.request('/health');
    expect(health.status).toBe(200);

    // Missing or wrong Bearer token returns 401.
    const noAuth = await app.request('/v1/subtitles/search', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ query: 'Friends' }),
    });
    expect(noAuth.status).toBe(401);

    const wrongAuth = await app.request('/v1/subtitles/search', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: 'Bearer wrong-token',
      },
      body: JSON.stringify({ query: 'Friends' }),
    });
    expect(wrongAuth.status).toBe(401);

    // Valid Bearer token succeeds.
    const ok = await app.request('/v1/subtitles/search', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: 'Bearer secret-gateway-token',
      },
      body: JSON.stringify({ query: 'Friends' }),
    });
    expect(ok.status).toBe(200);
  });
});
