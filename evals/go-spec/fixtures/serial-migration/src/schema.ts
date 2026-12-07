export interface ConfigV1 {
  host: string;
  port: number;
}

export function parseConfigV1(raw: unknown): ConfigV1 {
  if (!raw || typeof raw !== 'object') {
    throw new Error('Invalid config');
  }
  const obj = raw as Record<string, unknown>;
  if (typeof obj.host !== 'string' || typeof obj.port !== 'number') {
    throw new Error('host and port are required');
  }
  return { host: obj.host, port: obj.port };
}
