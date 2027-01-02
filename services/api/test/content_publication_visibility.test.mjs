import test from 'node:test';
import assert from 'node:assert/strict';
import { adminCrud } from '../src/admin.js';
import { publicContentDetail, publicList } from '../src/public.js';

class RecordingDatabase {
  statements = [];

  prepare(sql) {
    const record = { sql, values: [] };
    const statement = {
      bind: (...values) => {
        record.values = values;
        return statement;
      },
      run: async () => {
        this.statements.push({ ...record, method: 'run' });
        return { meta: { changes: 1 } };
      },
      first: async () => {
        this.statements.push({ ...record, method: 'first' });
        return { id: 'content-1', title: 'Test content', status: 'published' };
      },
      all: async () => {
        this.statements.push({ ...record, method: 'all' });
        return { results: [] };
      },
    };
    return statement;
  }
}

function adminContext(body) {
  return {
    request: new Request('https://api.example/api/v1/admin/content', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(body),
    }),
    requestId: 'content-test',
    cors: {},
    env: { DB: new RecordingDatabase() },
  };
}

test('admin creates news, activities and achievements as published by default', async () => {
  for (const table of ['news', 'events', 'achievements']) {
    const ctx = adminContext({ id: 'content-1', title: 'Test content' });
    const response = await adminCrud(ctx, table, null, 'staff-1');
    assert.equal(response.status, 201);
    const insert = ctx.env.DB.statements.find(statement => statement.sql.startsWith(`INSERT INTO ${table} `));
    assert.ok(insert, `expected an INSERT for ${table}`);
    const statusIndex = insert.sql.match(/\(([^)]+)\)/)[1].split(',').indexOf('status');
    assert.notEqual(statusIndex, -1, `expected ${table} to persist status`);
    assert.equal(insert.values[statusIndex], 'published');
  }
});

test('admin preserves an explicit draft choice', async () => {
  const ctx = adminContext({ id: 'content-1', title: 'Private draft', status: 'draft' });
  const response = await adminCrud(ctx, 'news', null, 'staff-1');
  assert.equal(response.status, 201);
  const insert = ctx.env.DB.statements.find(statement => statement.sql.startsWith('INSERT INTO news '));
  const statusIndex = insert.sql.match(/\(([^)]+)\)/)[1].split(',').indexOf('status');
  assert.equal(insert.values[statusIndex], 'draft');
});

test('public lists compare calendar dates in Sudan local time and retain upcoming activities', async () => {
  const cases = [
    { table: 'news', required: "date(publish_at) <= date('now', '+2 hours')", also: "date(expires_at) >= date('now', '+2 hours')" },
    { table: 'achievements', required: "date(achieved_at) <= date('now', '+2 hours')" },
    { table: 'events', forbidden: 'date(event_at)' },
  ];

  for (const scenario of cases) {
    const db = new RecordingDatabase();
    const ctx = {
      request: new Request(`https://api.example/api/v1/public/${scenario.table}`),
      url: new URL(`https://api.example/api/v1/public/${scenario.table}?limit=10`),
      requestId: 'content-test',
      cors: {},
      env: { DB: db },
    };
    const response = await publicList(ctx, scenario.table);
    assert.equal(response.status, 200);
    const query = db.statements.find(statement => statement.method === 'all')?.sql || '';
    assert.match(query, /WHERE status = 'published'/);
    if (scenario.required) assert.ok(query.includes(scenario.required), `${scenario.table} should normalize publication dates`);
    if (scenario.also) assert.ok(query.includes(scenario.also), 'news should remain visible throughout its expiry calendar day');
    if (scenario.forbidden) assert.ok(!query.includes(scenario.forbidden), 'upcoming activities should remain public');
  }
});


test('public detail endpoints apply the same publication-date rules as their lists', async () => {
  const cases = [
    { table: 'news', required: "date(publish_at) <= date('now', '+2 hours')", also: "date(expires_at) >= date('now', '+2 hours')" },
    { table: 'achievements', required: "date(achieved_at) <= date('now', '+2 hours')" },
    { table: 'events', forbidden: 'date(event_at)' },
  ];

  for (const scenario of cases) {
    const db = new RecordingDatabase();
    const url = `https://api.example/api/v1/public/${scenario.table}/content-1`;
    const ctx = {
      request: new Request(url),
      url: new URL(url),
      path: `/public/${scenario.table}/content-1`,
      requestId: 'content-test',
      cors: {},
      env: { DB: db },
    };
    const response = await publicContentDetail(ctx);
    assert.equal(response.status, 200);
    const query = db.statements.find(statement => statement.method === 'first')?.sql || '';
    assert.match(query, /status='published'/);
    if (scenario.required) assert.ok(query.includes(scenario.required), `${scenario.table} detail should normalize publication dates`);
    if (scenario.also) assert.ok(query.includes(scenario.also), 'news detail should remain visible throughout its expiry calendar day');
    if (scenario.forbidden) assert.ok(!query.includes(scenario.forbidden), 'upcoming activity details should remain public');
  }
});
