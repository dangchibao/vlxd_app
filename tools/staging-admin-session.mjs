const project = 'vlxd-staging';
const origin = 'https://vlxd-iam-probe-staging.ngoc-thanh-161df6.workers.dev';

export async function stagingAdminSession(request, env) {
  const reply = (status, result) => Response.json({ result }, {
    status,
    headers: { 'Cache-Control': 'no-store', 'Strict-Transport-Security': 'max-age=31536000' },
  });
  const url = new URL(request.url);
  const from = request.headers.get('Origin');
  if (url.origin !== origin || (from && from !== origin)) return reply(403, 'invalid-origin');
  const reauth = url.pathname === '/super-admin-qa/reauth';
  if (url.search || (!reauth && url.pathname !== '/super-admin-qa/session')) return reply(404, 'not-found');
  if (request.method !== 'GET') return reply(405, 'read-only');

  const maxAge = Number(env.STAGING_QA_REAUTH_SECONDS ?? 300);
  if (!Number.isInteger(maxAge) || maxAge < 1 || maxAge > 300) return reply(503, 'staging-admin-not-configured');
  const { status, result, actor } = await verifyStagingAdminBearer(request.headers.get('Authorization'), env);
  if (!actor) return reply(status, result);
  if (reauth && Math.floor(Date.now() / 1000) - actor.authTime > maxAge) return reply(403, 'reauth-required');
  return reply(200, reauth ? 'reauth-ok' : 'session-ok');
}

export async function verifyStagingAdminBearer(authorization, env) {
  const reply = (status, result) => ({ status, result });
  const { STAGING_PROJECT_ID, STAGING_ADMIN_UID: uid, STAGING_ADMIN_EMAIL: email,
    STAGING_FIREBASE_API_KEY: apiKey } = env;
  if (STAGING_PROJECT_ID !== project || !uid || !email || !apiKey) {
    return reply(503, 'staging-admin-not-configured');
  }

  const token = /^Bearer ([A-Za-z0-9_.-]{1,8192})$/.exec(authorization ?? '')?.[1];
  if (!token) return reply(401, 'login-required');
  let claims;
  try {
    const parts = token.split('.');
    if (parts.length !== 3) return reply(403, 'access-denied');
    claims = JSON.parse(atob(parts[1].replace(/-/g, '+').replace(/_/g, '/')));
  } catch {
    return reply(403, 'access-denied');
  }
  const now = Math.floor(Date.now() / 1000);
  if (!claims || claims.sub !== uid || claims.aud !== project ||
      claims.iss !== `https://securetoken.google.com/${project}` ||
      !Number.isSafeInteger(claims.auth_time) || claims.auth_time > now ||
      !Number.isSafeInteger(claims.exp) || claims.exp <= now) {
    return reply(403, 'access-denied');
  }

  for (let attempt = 0; attempt < 3; attempt++) {
    // Google validates the signed token and checks the account on every request.
    const lookup = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(apiKey)}`, {
      method: 'POST', headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify({ idToken: token }),
      redirect: 'manual', signal: AbortSignal.timeout(6000),
    }).catch(() => null);
    if (!lookup || lookup.status >= 500) continue;
    if ([400, 401, 403].includes(lookup.status)) return reply(403, 'access-denied');
    if (!lookup.ok) return reply(502, `staging-auth-upstream-${lookup.status}`);
    const data = await lookup.json().catch(() => null);
    if (!data) continue;
    const account = data.users?.[0];
    const since = Number(account?.validSince);
    if (account?.localId !== uid || account.email !== email || account.disabled === true ||
        !Number.isSafeInteger(since) || since < 1 || claims.auth_time < since) {
      return reply(403, 'access-denied');
    }
    return { status: 200, actor: { uid, authTime: claims.auth_time } };
  }
  return reply(502, 'staging-auth-unreachable');
}
