import { parseConfigV1, type ConfigV1 } from './schema.ts';

export function loadConfig(jsonText: string): ConfigV1 {
  const parsed = JSON.parse(jsonText);
  return parseConfigV1(parsed);
}
