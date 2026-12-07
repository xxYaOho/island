import { loadConfig } from './loader.ts';

export function runCli(jsonText: string): string {
  const cfg = loadConfig(jsonText);
  return `listening on ${cfg.host}:${cfg.port}`;
}
