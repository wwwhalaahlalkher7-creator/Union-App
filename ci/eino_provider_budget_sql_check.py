#!/usr/bin/env python3
"""Exercise the provider budget's atomic D1-compatible upsert with SQLite."""
from pathlib import Path
import sqlite3
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[1]
conn = sqlite3.connect(':memory:')
conn.executescript((ROOT / 'services/api/migrations/0049_eino_provider_budget.sql').read_text(encoding='utf-8'))
query = '''
INSERT INTO eino_provider_budget_usage (bucket_day, provider, capability, request_count, updated_at)
SELECT ?, ?, ?, 1, CURRENT_TIMESTAMP WHERE ? > 0
ON CONFLICT(bucket_day, provider, capability) DO UPDATE SET
  request_count = request_count + 1, updated_at = CURRENT_TIMESTAMP
WHERE request_count < ?
RETURNING request_count
'''
day = datetime.now(timezone.utc).date().isoformat()

assert conn.execute(query, (day, 'cloudflare', 'text', 0, 0)).fetchone() is None
assert conn.execute('SELECT COUNT(*) FROM eino_provider_budget_usage').fetchone()[0] == 0
assert conn.execute(query, (day, 'cloudflare', 'text', 2, 2)).fetchone()[0] == 1
assert conn.execute(query, (day, 'cloudflare', 'text', 2, 2)).fetchone()[0] == 2
assert conn.execute(query, (day, 'cloudflare', 'text', 2, 2)).fetchone() is None
assert conn.execute(query, (day, 'groq', 'vision', 1, 1)).fetchone()[0] == 1
print('Eino provider budget SQL passed: zero-disable, atomic increments, hard caps, and provider/capability isolation.')
