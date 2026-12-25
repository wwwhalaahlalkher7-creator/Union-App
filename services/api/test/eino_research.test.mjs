import test from 'node:test';
import assert from 'node:assert/strict';
import { searchEinoPublicResearch } from '../src/eino.js';
import { classifyEinoTask } from '../src/providers/registry.js';

test('Eino task classifier recognizes academic learning requests', () => {
  assert.equal(classifyEinoTask([{ role: 'user', content: 'أنشئ اختباراً في الفيزياء' }]), 'academic');
  assert.equal(classifyEinoTask([{ role: 'user', content: 'حل معادلة تفاضلية' }]), 'math');
});

test('public research uses bounded, HTTPS source records', async () => {
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (input) => {
    const url = String(input);
    if (url.includes('wikipedia.org')) {
      return new Response(JSON.stringify(['quantum', ['Quantum mechanics'], [''], ['https://en.wikipedia.org/wiki/Quantum_mechanics']]), { status: 200 });
    }
    return new Response(JSON.stringify({ message: { items: [
      { title: ['A quantum paper'], URL: 'https://doi.org/10.1000/example', DOI: '10.1000/example', published: { 'date-parts': [[2025]] }, author: [{ given: 'A', family: 'Researcher' }] },
      { title: ['Unsafe'], URL: 'javascript:alert(1)' },
    ] } }), { status: 200 });
  };
  try {
    const results = await searchEinoPublicResearch('quantum mechanics');
    assert.equal(results.length, 2);
    assert.equal(results[0].source, 'Wikipedia');
    assert.equal(results[1].source, 'Crossref');
    assert.equal(results[1].year, 2025);
    assert.ok(results.every((item) => item.url.startsWith('https://')));
  } finally { globalThis.fetch = originalFetch; }
});

test('public research rejects empty and tiny queries without network calls', async () => {
  assert.deepEqual(await searchEinoPublicResearch('  '), []);
  assert.deepEqual(await searchEinoPublicResearch('x'), []);
});
