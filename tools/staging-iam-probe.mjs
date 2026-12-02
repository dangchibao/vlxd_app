import { stagingAdminSession } from './staging-admin-session.mjs';

const encoder = new TextEncoder();
const tokenFormat = /^[a-f0-9]{64}$/;

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname.startsWith('/super-admin-qa/')) return stagingAdminSession(request, env);
    const reply = (status, result) => Response.json({ result }, {
      status,
      headers: { 'Cache-Control': 'no-store' },
    });
    const expected = env.STAGING_PROBE_TOKEN;
    const supplied = request.headers.get('Authorization')?.match(/^Bearer ([a-f0-9]{64})$/i)?.[1];
    if (typeof expected !== 'string' || !tokenFormat.test(expected) || !supplied ||
        !crypto.subtle.timingSafeEqual(encoder.encode(expected), encoder.encode(supplied))) {
      return reply(401, 'unauthorized');
    }

    if (url.pathname !== '/healthz' || url.search) return reply(404, 'not-found');
    if (request.method !== 'GET') return reply(405, 'read-only');

    const project = env.STAGING_PROJECT_ID;
    const token = env.STAGING_ACCESS_TOKEN;
    if (typeof project !== 'string' || !/^vlxd-staging(?:-[a-z0-9]{4,12})?$/.test(project) || !token) {
      return reply(503, 'staging-config-required');
    }

    const name = `projects/${project}/databases/(default)/documents/staging_checks/iam_probe`;
    try {
      const response = await fetch(`https://firestore.googleapis.com/v1/${name}`, {
        headers: { Authorization: `Bearer ${token}` },
        redirect: 'manual',
      });
      if (response.status === 401 || response.status === 403) return reply(503, 'staging-iam-denied');
      if (response.status === 404) return reply(503, 'staging-marker-missing');
      if (!response.ok) return reply(502, `staging-upstream-http-${response.status}`);
      const doc = await response.json().catch(() => null);
      if (!doc) return reply(502, 'staging-upstream-invalid-json');
      if (doc.name !== name || doc.fields?.kind?.stringValue !== 'synthetic-v1') {
        return reply(503, 'staging-marker-mismatch');
      }
      return reply(200, 'staging-read-ok');
    } catch {
      return reply(502, 'staging-upstream-unreachable');
    }
  },
};
