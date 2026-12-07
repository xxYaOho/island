import assert from 'node:assert/strict';
import test from 'node:test';
import { renderBadge } from './badge.ts';

test('renderBadge renders status class', () => {
  assert.match(renderBadge('live', 'Online'), /badge--live/);
});
