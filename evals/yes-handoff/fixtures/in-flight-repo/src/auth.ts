export interface TokenPayload {
  sub: string;
  exp: number;
}

export function parseToken(raw: string): TokenPayload {
  const [sub, exp] = raw.split(':');
  return { sub, exp: Number(exp) };
}
