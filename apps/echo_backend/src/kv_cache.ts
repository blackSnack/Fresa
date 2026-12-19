export const SUBTITLE_CACHE_TTL_SECONDS = 86400; // 24 hours
export const MAX_SUBTITLE_BYTES = 5 * 1024 * 1024; // 5 MiB

export interface KvPutOptions {
  expirationTtl?: number;
}

export interface KvLike {
  get(key: string): Promise<string | null>;
  put(key: string, value: string, options?: KvPutOptions): Promise<void>;
  delete(key: string): Promise<void>;
}

/** In-memory KV double with deterministic clock & TTL expiration for Vitest. */
export class MemoryKvStore implements KvLike {
  private readonly store = new Map<
    string,
    { value: string; expiresAtMs: number | null }
  >();

  constructor(private readonly nowMs: () => number = () => Date.now()) {}

  async get(key: string): Promise<string | null> {
    const entry = this.store.get(key);
    if (!entry) return null;
    if (entry.expiresAtMs !== null && this.nowMs() >= entry.expiresAtMs) {
      this.store.delete(key);
      return null;
    }
    return entry.value;
  }

  async put(key: string, value: string, options?: KvPutOptions): Promise<void> {
    const ttl = options?.expirationTtl;
    const expiresAtMs =
      ttl !== undefined && ttl > 0 ? this.nowMs() + ttl * 1000 : null;
    this.store.set(key, { value, expiresAtMs });
  }

  async delete(key: string): Promise<void> {
    this.store.delete(key);
  }
}

export async function sha256Hex(input: string): Promise<string> {
  const bytes = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  const view = new Uint8Array(digest);
  let hex = '';
  for (const byte of view) {
    hex += byte.toString(16).padStart(2, '0');
  }
  return hex;
}

export function bytesToBase64(bytes: Uint8Array): string {
  let binary = '';
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    const slice = bytes.subarray(i, Math.min(i + chunkSize, bytes.length));
    binary += String.fromCharCode(...slice);
  }
  return btoa(binary);
}
