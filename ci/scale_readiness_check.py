#!/usr/bin/env python3
"""Guardrails for scale-oriented maintenance and low-cost operation."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
worker = (ROOT / 'services/api/src/index.js').read_text(encoding='utf-8')
maintenance = (ROOT / 'services/api/src/maintenance.js').read_text(encoding='utf-8')
analytics = (ROOT / 'services/api/src/analytics.js').read_text(encoding='utf-8')
eino = (ROOT / 'services/api/src/eino.js').read_text(encoding='utf-8')
wrangler = (ROOT / 'services/api/wrangler.toml').read_text(encoding='utf-8')

checks = {
    'daily maintenance cron is registered': '"0 2 * * *"' in wrangler,
    'daily cleanup is isolated from minute/hour scheduler work': "controller?.cron === '0 2 * * *'" in worker,
    'cleanup uses a strict per-table deletion cap': 'const CLEANUP_BATCH_SIZE = 500' in maintenance,
    'cleanup protects academic, user-generated and audit records': all(name not in maintenance for name in ('DELETE FROM students', 'DELETE FROM materials', 'DELETE FROM audit_logs', 'DELETE FROM auth_audit_events', 'DELETE FROM public_chat_messages')),
    'expired operational datasets have explicit retention': all(value in maintenance for value in ("'-2 days'", "'-7 days'", "'-90 days'", "'-180 days'")),
    'screen views do not update session metadata on every navigation': "if (eventName === 'session_start')" in analytics,
    'idle Eino indexing queue short-circuits before quota and lease work': "reason: 'queue_empty'" in eino and "status IN ('queued','processing') LIMIT 1" in eino,
}
for name, passed in checks.items():
    print(('PASS' if passed else 'FAIL') + ' ' + name)
failed = [name for name, passed in checks.items() if not passed]
if failed:
    raise SystemExit('SCALE READINESS CHECK FAILED: ' + '; '.join(failed))
print('SCALE READINESS CHECK PASSED')
