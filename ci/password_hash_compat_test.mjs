import assert from 'node:assert/strict';
import { webcrypto } from 'node:crypto';

if (!globalThis.crypto) globalThis.crypto = webcrypto;

const {
  PBKDF2_ALGORITHM,
  PBKDF2_ITERATIONS,
  PBKDF2_LEGACY_ITERATIONS,
  PBKDF2_MAX_ITERATIONS,
  pbkdf2Hash,
  sha256,
} = await import('../services/api/src/core.js');
const {
  createPasswordHash,
  passwordHashIterations,
  passwordHashNeedsUpgrade,
  upgradeStaffHash,
  upgradeStudentHash,
  verifySecret,
} = await import('../services/api/src/auth.js');

const password = 'TRINEX-compatibility-test-password';
const salt = 'historical-salt-value';

// SHA-256-only student records remain verifiable and are marked for lazy upgrade.
const legacyShaHash = await sha256(password);
assert.equal(await verifySecret(password, legacyShaHash, null, 'legacy-sha256'), true);
assert.equal(await verifySecret('wrong-password', legacyShaHash, null, 'legacy-sha256'), false);
assert.equal(passwordHashNeedsUpgrade('legacy-sha256'), true);

// The historical unversioned PBKDF2 label continues to mean 15,000 rounds.
const oldPbkdf2Hash = await pbkdf2Hash(password, salt, PBKDF2_LEGACY_ITERATIONS);
assert.equal(passwordHashIterations('pbkdf2-sha256'), PBKDF2_LEGACY_ITERATIONS);
assert.equal(await verifySecret(password, oldPbkdf2Hash, salt, 'pbkdf2-sha256'), true);
assert.equal(await verifySecret('wrong-password', oldPbkdf2Hash, salt, 'pbkdf2-sha256'), false);
assert.equal(passwordHashNeedsUpgrade('pbkdf2-sha256'), true);

// Newly-created records carry their exact work factor and verify using that value.
const current = await createPasswordHash(password);
assert.equal(PBKDF2_ITERATIONS, 20000);
assert.equal(current.algo, PBKDF2_ALGORITHM);
assert.equal(passwordHashIterations(current.algo), PBKDF2_ITERATIONS);
assert.equal(await verifySecret(password, current.hash, current.salt, current.algo), true);
assert.equal(await verifySecret('wrong-password', current.hash, current.salt, current.algo), false);
assert.equal(passwordHashNeedsUpgrade(current.algo), false);

// Lazy upgrades are conditional on the previously verified hash for both account types.
const statements = [];
const mockContext = {
  env: {
    DB: {
      prepare(sql) {
        return {
          bind(...values) {
            statements.push({ sql, values });
            return { run: async () => ({ meta: { changes: 1 } }) };
          },
        };
      },
    },
  },
};
await upgradeStudentHash(mockContext, { id: 'student-1', auth_secret_hash: 'verified-student-hash' }, password);
await upgradeStaffHash(mockContext, { id: 'staff-1', password_hash: 'verified-staff-hash' }, password);
assert.match(statements[0].sql, /WHERE id = \? AND auth_secret_hash = \?/);
assert.equal(statements[0].values[4], 'verified-student-hash');
assert.match(statements[1].sql, /WHERE id = \? AND password_hash = \?/);
assert.equal(statements[1].values[4], 'verified-staff-hash');
assert.equal(statements[0].values[2], PBKDF2_ALGORITHM);
assert.equal(statements[1].values[2], PBKDF2_ALGORITHM);

// Future stronger records within the Workers platform ceiling are never downgraded.
const strongerHash = await pbkdf2Hash(password, salt, 30000);
assert.equal(passwordHashIterations('pbkdf2-sha256-30000'), 30000);
assert.equal(passwordHashNeedsUpgrade('pbkdf2-sha256-30000'), false);
assert.equal(await verifySecret(password, strongerHash, salt, 'pbkdf2-sha256-30000'), true);
// Unsupported work factors fail closed rather than triggering a platform exception.
assert.equal(passwordHashIterations(`pbkdf2-sha256-${PBKDF2_MAX_ITERATIONS}`), PBKDF2_MAX_ITERATIONS);
assert.equal(passwordHashIterations(`pbkdf2-sha256-${PBKDF2_MAX_ITERATIONS + 1}`), null);
assert.equal(passwordHashIterations('pbkdf2-sha256-600000'), null);
assert.equal(passwordHashIterations('pbkdf2-sha256-9999999'), null);
assert.equal(await verifySecret(password, current.hash, current.salt, 'unknown-algorithm'), false);
assert.equal(await verifySecret(password, current.hash, null, current.algo), false);

console.log('PASSWORD HASH COMPATIBILITY PASSED: legacy SHA-256, legacy PBKDF2, versioned PBKDF2, no downgrade, and fail-closed metadata');
