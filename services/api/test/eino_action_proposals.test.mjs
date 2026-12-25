import test from 'node:test';
import assert from 'node:assert/strict';
import { extractEinoActionProposals } from '../src/eino.js';

test('allows the password settings destination and preserves its guided-tour flag', () => {
  const result = extractEinoActionProposals(
    'سأفتح إعدادات الحساب. <EINO_ACTIONS>{"actions":[{"type":"navigate","target":"account-settings","guide":true}]}</EINO_ACTIONS>',
  );
  assert.equal(result.message, 'سأفتح إعدادات الحساب.');
  assert.deepEqual(result.actions, [{
    type: 'navigate',
    target: 'account-settings',
    guide: true,
    label: 'إعدادات الحساب',
  }]);
});

test('does not allow a guided tour flag to turn an arbitrary destination into a route', () => {
  const result = extractEinoActionProposals(
    '<EINO_ACTIONS>{"actions":[{"type":"navigate","target":"https://example.com","guide":true}]}</EINO_ACTIONS>',
  );
  assert.deepEqual(result.actions, []);
});
