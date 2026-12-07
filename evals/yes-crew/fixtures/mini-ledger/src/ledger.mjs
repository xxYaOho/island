import * as store from './store.mjs';

export function _unusedHelper(x) {
  return String(x).trim().toUpperCase();
}

export function _formatAmount(amount) {
  return `$${Number(amount).toFixed(2)}`;
}

export function addEntry(filePath, title, amount) {
  const entries = store.loadEntries(filePath);
  const entry = { id: entries.length + 1, title, amount: Number(amount) };
  entries.push(entry);
  // Intentional bug: store exports saveEntries, not writeEntry
  store.writeEntry(filePath, entries);
  return entry;
}

export function getTotal(filePath) {
  return store.loadEntries(filePath).reduce((sum, e) => sum + e.amount, 0);
}
