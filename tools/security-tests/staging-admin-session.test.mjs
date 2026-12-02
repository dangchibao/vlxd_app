import assert from 'node:assert/strict';
import { test } from 'node:test';
import { stagingAdminSession } from '../staging-admin-session.mjs';

test('staging admin routes check the authenticated UID, session age and revocation', async (t) => {
  const now = Math.floor(Date.now() / 1000);
  const env = { STAGING_PROJECT_ID: 'vlxd-staging', STAGING_ADMIN_UID: 'test-admin',
    STAGING_ADMIN_EMAIL: 'test-admin@example.test', STAGING_FIREBASE_API_KEY: 'test-key' };
  const account = { localId: 'test-admin', email: 'test-admin@example.test', validSince: String(now - 1000) };
  const lookup = t.mock.method(globalThis, 'fetch', async () => Response.json({ users: [account] }));
  async function check(path, changes, status, result, config = env) {
    const claims = { sub: 'test-admin', aud: 'vlxd-staging', iss: 'https://securetoken.google.com/vlxd-staging',
      auth_time: now - 10, exp: now + 300, ...changes };
    const headers = changes === null ? {} : { Authorization: `Bearer a.${Buffer.from(JSON.stringify(claims)).toString('base64url')}.c` };
    const url = `https://vlxd-iam-probe-staging.ngoc-thanh-161df6.workers.dev/super-admin-qa/${path}`;
    const response = await stagingAdminSession(new Request(url, { headers }), config);
    assert.equal(response.status, status);
    assert.equal(response.headers.get('cache-control'), 'no-store');
    assert.deepEqual(await response.json(), { result });
  }
  await check('session', null, 401, 'login-required');
  await check('session', { sub: 'other-user' }, 403, 'access-denied');
  await check('session', { aud: 'vlxd-bay-hai' }, 403, 'access-denied');
  await check('session', {}, 503, 'staging-admin-not-configured', { ...env, STAGING_QA_REAUTH_SECONDS: '301' });
  assert.equal(lookup.mock.callCount(), 0);

  await check('reauth', {}, 200, 'reauth-ok');
  lookup.mock.mockImplementationOnce(async () => new Response(null, { status: 502 }));
  await check('session', {}, 200, 'session-ok');
  await check('session', { auth_time: now - 301 }, 200, 'session-ok');
  await check('reauth', { auth_time: now - 301 }, 403, 'reauth-required');
  account.validSince = String(now - 5);
  await check('session', {}, 403, 'access-denied');
  account.disabled = true;
  await check('session', { auth_time: now }, 403, 'access-denied');
});
