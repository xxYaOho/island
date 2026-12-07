export interface TokenPayload {
  sub: string;
  exp: number;
}

/**
 * Invariant: never fall back to unsigned payloads when the delimiter is missing.
 */
export function parseToken(raw: string): TokenPayload {
  const parts = raw.split(':');
  if (parts.length !== 2) throw new Error('Malformed token');
  const exp = Number(parts[1]);
  if (!Number.isFinite(exp)) throw new Error('Invalid expiration');
  return { sub: parts[0], exp };
}
