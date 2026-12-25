import test from 'node:test';
import assert from 'node:assert/strict';
import { evaluateArithmeticExpression } from '../src/eino.js';

test('Eino arithmetic verifier evaluates precedence and parentheses', () => {
  assert.equal(evaluateArithmeticExpression('2+3*4'), 14);
  assert.equal(evaluateArithmeticExpression('(2+3)*4'), 20);
  assert.equal(evaluateArithmeticExpression('2^3^2'), 512);
  assert.equal(evaluateArithmeticExpression('−8 ÷ 2 + 6'), 2);
});

test('Eino arithmetic verifier rejects executable or unsafe input', () => {
  for (const value of ['process.exit()', '1/0', '2+abc', '1;alert(1)', '']) {
    assert.throws(() => evaluateArithmeticExpression(value));
  }
});
