import { loadEntries } from './store.mjs';
import { _formatAmount } from './ledger.mjs';

export function exportSummary(filePath) {
  const entries = loadEntries(filePath);
  return entries.map((e) => `${e.title}: ${_formatAmount(e.amount)}`).join('\n');
}
