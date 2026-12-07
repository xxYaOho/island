import fs from 'node:fs';

export function loadEntries(filePath) {
  if (!fs.existsSync(filePath)) return [];
  return JSON.parse(fs.readFileSync(filePath, 'utf8'));
}

export function saveEntries(filePath, entries) {
  fs.writeFileSync(filePath, JSON.stringify(entries, null, 2) + '\n', 'utf8');
}
