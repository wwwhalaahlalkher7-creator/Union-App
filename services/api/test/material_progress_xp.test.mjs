import test from 'node:test';
import assert from 'node:assert/strict';
import { calculateLevel, calculateMaterialXpTarget } from '../src/academic.js';

test('PDF reading XP follows verified page progress proportionally', () => {
  assert.equal(calculateMaterialXpTarget(0), 0);
  assert.equal(calculateMaterialXpTarget(1), 0);
  assert.equal(calculateMaterialXpTarget(12), 7);
  assert.equal(calculateMaterialXpTarget(22), 13);
  assert.equal(calculateMaterialXpTarget(50), 30);
  assert.equal(calculateMaterialXpTarget(75), 45);
  assert.equal(calculateMaterialXpTarget(100), 60);
});

test('PDF reading XP target is bounded for invalid and out-of-range values', () => {
  assert.equal(calculateMaterialXpTarget(-10), 0);
  assert.equal(calculateMaterialXpTarget(150), 60);
  assert.equal(calculateMaterialXpTarget(Number.NaN), 0);
});

test('every level requires exactly 100 XP', () => {
  assert.equal(calculateLevel(0), 1);
  assert.equal(calculateLevel(99), 1);
  assert.equal(calculateLevel(100), 2);
  assert.equal(calculateLevel(199), 2);
  assert.equal(calculateLevel(200), 3);
  assert.equal(calculateLevel(1000), 11);
});
