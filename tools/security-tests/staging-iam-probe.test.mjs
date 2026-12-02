import assert from 'node:assert/strict';
import { timingSafeEqual } from 'node:crypto';
import { test } from 'node:test';
import probe from '../staging-iam-probe.mjs';

const probeToken = 'a'.repeat(64);
const project = 'vlxd-staging';
const name = `projects/${project}/databases/(default)/documents/staging_checks/iam_probe`;

test('only an authenticated staging GET can read the sample marker', async (t) => {
  // Cloudflare exposes this comparison on SubtleCrypto. Node exposes it separately.
  crypto.subtle.timingSafeEqual = timingSafeEqual;
  t.after(() => { delete crypto.subtle.timingSafeEqual; });
  const upstream = t.mock.method(globalThis, 'fetch', async () =>
    Response.json({ name, fields: { kind: { stringValue: 'synthetic-v1' } } }));

  const env = { STAGING_PROJECT_ID: project, STAGING_PROBE_TOKEN: probeToken };
  const googleEnv = { ...env, STAGING_ACCESS_TOKEN: 'google-test-token' };
  async function check({ auth, config = googleEnv, path = '/healthz', method = 'GET' }, status, result) {
    const headers = auth === undefined ? {} : { Authorization: auth };
    const response = await probe.fetch(new Request(`https://example.test${path}`, { headers, method }), config);
    assert.equal(response.status, status);
    assert.equal(response.headers.get('cache-control'), 'no-store');
    assert.deepEqual(await response.json(), { result });
  }

  const auth = `Bearer ${probeToken}`;
  await check({}, 401, 'unauthorized');
  await check({ auth: `Bearer ${'b'.repeat(64)}` }, 401, 'unauthorized');
  await check({ auth: 'Bearer short' }, 401, 'unauthorized');
  await check({ auth, config: { ...googleEnv, STAGING_PROBE_TOKEN: undefined } }, 401, 'unauthorized');
  await check({ auth, config: env }, 503, 'staging-config-required');
  await check({ auth, config: { ...googleEnv, STAGING_PROJECT_ID: 'vlxd-bay-hai' } }, 503, 'staging-config-required');
  await check({ auth, method: 'POST' }, 405, 'read-only');
  await check({ auth, path: '/healthz?token=ignored' }, 404, 'not-found');
  assert.equal(upstream.mock.callCount(), 0);

  await check({ auth }, 200, 'staging-read-ok');
  assert.equal(upstream.mock.callCount(), 1);
  assert.deepEqual(upstream.mock.calls[0].arguments, [`https://firestore.googleapis.com/v1/${name}`, {
    headers: { Authorization: 'Bearer google-test-token' },
    redirect: 'manual',
  }]);

  upstream.mock.mockImplementationOnce(async () => Response.redirect('https://elsewhere.example/'));
  await check({ auth }, 502, 'staging-upstream-http-302');
  upstream.mock.mockImplementationOnce(async () => new Response('not JSON'));
  await check({ auth }, 502, 'staging-upstream-invalid-json');
});
