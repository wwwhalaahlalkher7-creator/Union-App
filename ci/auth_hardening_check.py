from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
worker = '\n'.join(p.read_text(encoding='utf-8') for p in (root / 'services/api/src').rglob('*.js'))
migration = (root / 'services/api/migrations/0015_auth_hardening.sql').read_text(encoding='utf-8')
core = (root / 'services/api/src/core.js').read_text(encoding='utf-8')
auth = (root / 'services/api/src/auth.js').read_text(encoding='utf-8')
admin = (root / 'services/api/src/admin.js').read_text(encoding='utf-8')

checks = {
    'IP rate-limit constants': all(x in worker for x in [
        'AUTH_IP_WINDOW_SECONDS', 'AUTH_IP_LOGIN_LIMIT', 'AUTH_IP_REFRESH_LIMIT'
    ]),
    'hashed IP persistence': "const ipHash = await sha256(ip)" in worker and 'ip_hash' in migration,
    'login rate limiting': "authIpRateLimit(ctx, 'student_login'" in worker and "authIpRateLimit(ctx, 'staff_login'" in worker,
    'refresh rate limiting': "authIpRateLimit(ctx, 'refresh'" in worker,
    'atomic refresh rotation': "UPDATE sessions SET revoked_at = CURRENT_TIMESTAMP WHERE id = ? AND refresh_token_hash = ? AND revoked_at IS NULL" in worker,
    'refresh reuse detection': "AUTH_REFRESH_REUSED" in worker and "refresh_reuse_or_invalid" in worker,
    'disabled account refresh guard': "AUTH_ACCOUNT_DISABLED" in worker and "SELECT active FROM staff_users" in worker and "SELECT active FROM students" in worker,
    'staff user_id login': "lower(su.user_id) = ?" in worker and "user_id TEXT NOT NULL" in (root / 'services/api/migrations/0018_staff_user_id.sql').read_text(encoding='utf-8'),
    'Eino text model': "EINO_CAPABILITIES.TEXT" in worker and "EINO_TEXT_MODEL = \"auto\"" in (root / 'services/api/wrangler.toml').read_text(encoding='utf-8'),
    'rate-limit migration': 'CREATE TABLE IF NOT EXISTS auth_rate_limits' in migration and 'CREATE INDEX IF NOT EXISTS idx_auth_rate_limits_window' in migration,
    'session expiry index': 'idx_sessions_expiry' in migration,
    'versioned PBKDF2 work factor': 'PBKDF2_LEGACY_ITERATIONS = 15000' in core and 'PBKDF2_ITERATIONS = 20000' in core and 'PBKDF2_MAX_ITERATIONS = 100000' in core and 'PBKDF2_ALGORITHM' in core,
    'legacy PBKDF2 compatibility': "algo === 'pbkdf2-sha256'" in auth and 'PBKDF2_LEGACY_ITERATIONS' in auth,
    'bounded PBKDF2 metadata': 'iterations <= PBKDF2_MAX_ITERATIONS' in auth and 'iterations >= 1000' in auth,
    'student lazy rehash': 'passwordHashNeedsUpgrade(student.auth_secret_algo)' in auth and 'upgradeStudentHash(ctx, student, secret)' in auth,
    'staff lazy rehash': 'passwordHashNeedsUpgrade(staff.password_algo)' in auth and 'upgradeStaffHash(ctx, staff, password)' in auth,
    'concurrency-safe password upgrades': 'WHERE id = ? AND auth_secret_hash = ?' in auth and 'WHERE id = ? AND password_hash = ?' in auth,
    'new staff hashes use shared versioned helper': 'createPasswordHash(password)' in auth and 'createPasswordHash(password)' in admin and 'createPasswordHash(nextPassword)' in admin,
}

failed = [name for name, ok in checks.items() if not ok]
if failed:
    raise SystemExit('AUTH HARDENING CHECK FAILED: ' + ', '.join(failed))

print('AUTH HARDENING CHECK PASSED: rate limits, session rotation/reuse guards, versioned PBKDF2, compatibility and lazy hash upgrades')
