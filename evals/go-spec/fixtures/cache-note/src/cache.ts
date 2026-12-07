export const DEFAULT_TTL_MS = 5 * 60_000;

interface CacheEntry<T> {
  value: T;
  expiresAt: number;
}

const store = new Map<string, CacheEntry<unknown>>();

export function get<T>(key: string, now = Date.now()): T | undefined {
  const entry = store.get(key);
  if (!entry || entry.expiresAt <= now) {
    store.delete(key);
    return undefined;
  }
  return entry.value as T;
}

export function set<T>(key: string, value: T, ttlMs = DEFAULT_TTL_MS, now = Date.now()): void {
  store.set(key, { value, expiresAt: now + ttlMs });
}
