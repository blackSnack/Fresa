import type { KvLike } from './kv_cache.js';

export interface RateLimitResult {
  allowed: boolean;
  remaining: number;
  retryAfterSeconds: number;
}

/** Fixed-window per-client minute rate limiter backed by KV. */
export async function checkRateLimit(
  kv: KvLike,
  clientKey: string,
  options?: {
    limitPerMinute?: number;
    nowMs?: number;
  },
): Promise<RateLimitResult> {
  const limit = Math.max(1, options?.limitPerMinute ?? 60);
  const nowMs = options?.nowMs ?? Date.now();
  const windowSeconds = 60;
  const bucket = Math.floor(nowMs / 1000 / windowSeconds);
  const secondsIntoBucket = Math.floor(nowMs / 1000) % windowSeconds;
  const retryAfterSeconds = Math.max(1, windowSeconds - secondsIntoBucket);

  const key = `rl:v1:${clientKey}:${bucket}`;
  const rawCount = await kv.get(key);
  const current = rawCount ? Number.parseInt(rawCount, 10) || 0 : 0;

  if (current >= limit) {
    return {
      allowed: false,
      remaining: 0,
      retryAfterSeconds,
    };
  }

  const next = current + 1;
  await kv.put(key, String(next), { expirationTtl: 120 });
  return {
    allowed: true,
    remaining: Math.max(0, limit - next),
    retryAfterSeconds: 0,
  };
}
