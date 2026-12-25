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

test('Exa search is used when an API key is configured and returns HTTPS sources with excerpts', async () => {
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (input, init = {}) => {
    assert.equal(String(input), 'https://api.exa.ai/search');
    assert.equal(init.method, 'POST');
    assert.equal(new Headers(init.headers).get('authorization'), 'Bearer test-exa-key');
    return new Response(JSON.stringify({ results: [
      { title: 'Solar energy review', url: 'https://example.org/solar', publishedDate: '2026-04-01', author: 'A. Researcher', highlights: ['A relevant technical finding.'] },
      { title: 'Unsafe URL', url: 'javascript:alert(1)', highlights: ['ignore'] },
    ] }), { status: 200 });
  };
  try {
    const results = await searchEinoPublicResearch('latest solar energy research', { EXA_API_KEY: 'test-exa-key' });
    assert.equal(results.length, 1);
    assert.equal(results[0].source, 'Exa');
    assert.equal(results[0].year, 2026);
    assert.match(results[0].excerpt, /technical finding/);
  } finally { globalThis.fetch = originalFetch; }
});
