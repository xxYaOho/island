import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { addEntry, getTotal } from '../src/ledger.mjs';
import { exportSummary } from '../src/export.mjs';
import { saveEntries } from '../src/store.mjs';

test('exportSummary formats existing ledger entries', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mini-ledger-'));
  const file = path.join(dir, 'ledger.json');
  saveEntries(file, [{ id: 1, title: 'Coffee', amount: 4.5 }]);
  assert.equal(exportSummary(file), 'Coffee: $4.50');
  fs.rmSync(dir, { recursive: true, force: true });
});

test('addEntry persists entry and updates total', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mini-ledger-'));
  const file = path.join(dir, 'ledger.json');
  const added = addEntry(file, 'Lunch', 12);
  assert.equal(added.id, 1);
  assert.equal(getTotal(file), 12);
  assert.equal(exportSummary(file), 'Lunch: $12.00');
  fs.rmSync(dir, { recursive: true, force: true });
});
