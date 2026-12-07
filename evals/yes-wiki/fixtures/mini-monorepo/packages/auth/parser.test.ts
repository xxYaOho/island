import assert from 'node:assert/strict';
import test from 'node:test';
import { parseToken } from './parser.ts';

test('parseToken parses valid token', () => {
  assert.deepEqual(parseToken('u1:999'), { sub: 'u1', exp: 999 });
});
