#!/usr/bin/env node
/**
 * Staging-only HTTP load test for 1,000 synthetic Union-App students.
 * Required env:
 *   UNION_LOAD_TEST_BASE_URL=https://<staging-host>
 *   UNION_LOAD_TEST_ALLOWED_HOST=<exact staging hostname>
 *   UNION_LOAD_TEST_TOKENS_FILE=/absolute/path/to/1000-test-tokens.json
 * Token file: [{"accessToken":"..."}, ...] (exactly 1,000 entries).
 * This script intentionally refuses to run unless the host is explicitly
 * allow-listed, preventing accidental load against the production API.
 */
import fs from 'node:fs/promises';
import { performance } from 'node:perf_hooks';
import { randomUUID } from 'node:crypto';

const base = process.env.UNION_LOAD_TEST_BASE_URL;
const allowedHost = process.env.UNION_LOAD_TEST_ALLOWED_HOST;
const tokenFile = process.env.UNION_LOAD_TEST_TOKENS_FILE;
if (!base || !allowedHost || !tokenFile) {
  throw new Error('Set UNION_LOAD_TEST_BASE_URL, UNION_LOAD_TEST_ALLOWED_HOST and UNION_LOAD_TEST_TOKENS_FILE.');
}
const baseUrl = new URL(base);
if (baseUrl.protocol !== 'https:' || baseUrl.hostname !== allowedHost || baseUrl.pathname !== '/') {
  throw new Error('Refusing load test: BASE_URL must be HTTPS and its hostname must exactly match UNION_LOAD_TEST_ALLOWED_HOST.');
}
const parsed = JSON.parse(await fs.readFile(tokenFile, 'utf8'));
if (!Array.isArray(parsed) || parsed.length !== 1000 || parsed.some((x) => !x || typeof x.accessToken !== 'string' || !x.accessToken.trim())) {
  throw new Error('Token file must contain exactly 1,000 objects with non-empty accessToken values.');
}
const students = parsed;
const paths = [
  ['profile', 'GET', '/api/v1/student/me'],
  ['subjects', 'GET', '/api/v1/subjects'],
  ['materials', 'GET', '/api/v1/materials?limit=50&offset=0'],
  ['schedule', 'GET', '/api/v1/schedule'],
  ['progress', 'GET', '/api/v1/progress'],
  ['analytics', 'POST', '/api/v1/usage/events'],
];
const results = Object.fromEntries(paths.map(([name]) => [name, []]));
const failures = [];

async function hit(student, [name, method, path], index) {
  const started = performance.now();
  let status = 0;
  try {
    const response = await fetch(new URL(path, baseUrl), {
      method,
      headers: {
        authorization: `Bearer ${student.accessToken}`,
        ...(method === 'POST' ? { 'content-type': 'application/json' } : {}),
      },
      ...(method === 'POST' ? {
        body: JSON.stringify({
          sessionId: `loadtest_${String(index).padStart(4, '0')}_${randomUUID().replaceAll('-', '')}`,
          platform: 'app', eventName: 'screen_view', section: 'home', appVersion: 'load-test',
        }),
      } : {}),
      signal: AbortSignal.timeout(20000),
    });
    status = response.status;
    await response.arrayBuffer();
  } catch (error) {
    failures.push({ operation: name, error: error?.name || 'FetchError' });
  }
  results[name].push({ ms: performance.now() - started, status });
}

console.log(`Starting ${students.length} synthetic students against ${baseUrl.hostname}; production host is not assumed.`);
for (const operation of paths) {
  const waveStart = performance.now();
  await Promise.all(students.map((student, index) => hit(student, operation, index)));
  console.log(`${operation[0]} wave completed in ${(performance.now() - waveStart).toFixed(1)} ms`);
}

function percentile(values, p) {
  if (!values.length) return null;
  const sorted = [...values].sort((a, b) => a - b);
  return Number(sorted[Math.min(sorted.length - 1, Math.ceil(p * sorted.length) - 1)].toFixed(2));
}
const report = {};
for (const [name, rows] of Object.entries(results)) {
  const latencies = rows.map((row) => row.ms);
  const statuses = {};
  for (const row of rows) statuses[row.status || 'network_error'] = (statuses[row.status || 'network_error'] || 0) + 1;
  report[name] = {
    requests: rows.length,
    p50_ms: percentile(latencies, 0.50),
    p95_ms: percentile(latencies, 0.95),
    p99_ms: percentile(latencies, 0.99),
    max_ms: percentile(latencies, 1),
    statuses,
  };
}
const output = {
  generated_at: new Date().toISOString(),
  target_host: baseUrl.hostname,
  synthetic_students: students.length,
  requests_total: Object.values(results).reduce((sum, rows) => sum + rows.length, 0),
  network_failures: failures.length,
  operations: report,
  failure_samples: failures.slice(0, 20),
};
console.log(JSON.stringify(output, null, 2));
await fs.writeFile('union-worker-d1-1000-load-report.json', JSON.stringify(output, null, 2));
const httpFailures = Object.values(results).flat().filter((row) => row.status < 200 || row.status >= 400).length;
if (failures.length || httpFailures) process.exitCode = 2;
