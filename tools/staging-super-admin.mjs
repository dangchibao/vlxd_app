import http from 'node:http';
import { readFile } from 'node:fs/promises';
import { resolve, join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { Readable } from 'node:stream';
import { verifyStagingAdminBearer } from './staging-admin-session.mjs';

const env = process.env;
const origin = env.STAGING_ADMIN_ORIGIN;
const checks = {
  origin: /^https:\/\/[a-z0-9-]+\.trycloudflare\.com$/.test(origin ?? ''),
  identity: env.STAGING_PROJECT_ID === 'vlxd-staging' && env.STAGING_ADMIN_UID && env.STAGING_ADMIN_EMAIL,
  firebaseKey: /^AIza[0-9A-Za-z_-]{35}$/.test(env.STAGING_FIREBASE_API_KEY ?? ''),
  emulatorProject: env.GCLOUD_PROJECT === 'demo-vlxd-superadmin',
  emulatorEndpoints: env.FIRESTORE_EMULATOR_HOST === '127.0.0.1:18181' && env.FIREBASE_AUTH_EMULATOR_HOST === '127.0.0.1:19181',
  candidate: env.STAGING_CANDIDATE_DIR,
};
const missing = Object.keys(checks).filter(name => !checks[name]);
if (missing.length) throw new Error(`Invalid HTTPS staging settings: ${missing.join(', ')}`);

const candidate = resolve(env.STAGING_CANDIDATE_DIR);
const load = path => import(pathToFileURL(join(candidate, path)).href);
const [{ emulatorAdapter }, { PrivilegedRestSandbox }, { AuthLifecycle, sdkIdentity }, { seedStores },
  { ApiError }, { RELEASE_READY }, { sharedGateway }, { loadCalculator }] = await Promise.all([
  load('super_admin/emulator.mjs'), load('super_admin/privileged-rest.mjs'), load('super_admin/auth-lifecycle.mjs'),
  load('super_admin/demo.mjs'), load('super_admin/core.mjs'), load('super_admin/release-policy.mjs'),
  load('integration/gateway.mjs'), load('integration/domain-js.mjs'),
]);
if (RELEASE_READY !== false) throw new Error('The production release gate must stay locked.');

env.SUPER_ADMIN_UIDS = env.STAGING_ADMIN_UID;
const emulator = await emulatorAdapter();
const db = emulator.backend.db;
const auth = emulator.app.auth();
const marker = db.doc('staging_checks/https_super_admin_fixture');
if (!(await marker.get()).exists) {
  const batch = db.batch();
  for (const [store, { meta, data }] of Object.entries(seedStores())) {
    batch.create(db.doc(`stores/${store}/meta/state`), meta);
    for (const [collection, rows] of Object.entries(data)) {
      if (!Array.isArray(rows)) continue;
      for (const value of rows) batch.create(db.doc(`stores/${store}/${collection}/${value.id}`), { value, revision: 1 });
    }
    const uid = `https-demo-owner-${store}`;
    const email = `${uid}@example.test`;
    await auth.createUser({ uid, email, displayName: 'Chủ cửa hàng mẫu' });
    const profilePath = store === 'bay-hai' ? `users/${uid}` : `stores/${store}/members/${uid}`;
    batch.create(db.doc(profilePath), { displayName: 'Chủ cửa hàng mẫu', role: 'owner', active: true, mustChangePassword: false });
  }
  batch.create(marker, { dataset: 'synthetic-super-admin' });
  await batch.commit();
}

const backend = new PrivilegedRestSandbox({ host: env.FIRESTORE_EMULATOR_HOST });
const authBase = 'https://identitytoolkit.googleapis.com';
const gateway = sharedGateway({ backend, origin, authBase, apiKey: env.STAGING_FIREBASE_API_KEY,
  calculate: await loadCalculator(), profileAdapter: emulator.profileAdmin,
  authLifecycle: new AuthLifecycle({ store: backend.authLifecycleStore(), auth: sdkIdentity(auth) }), cloud: false,
  async authenticate(token) {
    const { actor, status } = await verifyStagingAdminBearer(`Bearer ${token}`, env);
    if (!actor) throw new ApiError(status, 'ACCESS_DENIED', 'Tài khoản hoặc phiên đăng nhập staging không hợp lệ.');
    return actor;
  },
});

const fileNames = new Set(['index.html', 'app.js', 'admin-ui.js', 'business-ui.js', 'form-ui.js',
  'friendly-ui.js', 'workflow-ui.js', 'unit-edit.js', 'style.css', 'pwa.js', 'sw.js', 'manifest.webmanifest',
  'icon-192.png', 'icon-512.png', 'icon-maskable.png']);
const types = { html: 'text/html', js: 'text/javascript', css: 'text/css', png: 'image/png', webmanifest: 'application/manifest+json' };
const headers = { 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'no-referrer',
  'X-Frame-Options': 'DENY', 'Strict-Transport-Security': 'max-age=31536000',
  'Content-Security-Policy': `default-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self' ${authBase}; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; object-src 'none'` };
const host = new URL(origin).host;
http.createServer(async (req, res) => {
  try {
    if (req.headers.host !== host || req.headers['x-forwarded-proto'] !== 'https' ||
        !req.url?.startsWith('/') || req.url.startsWith('//')) return res.writeHead(403, headers).end();
    const url = new URL(req.url, origin);
    if (url.origin !== origin) return res.writeHead(403, headers).end();
    if (url.pathname.startsWith('/api/')) {
      const body = req.method === 'POST' ? Readable.toWeb(req) : undefined;
      const response = await gateway(new Request(url, { method: req.method, headers: req.headers,
        ...(body ? { body, duplex: 'half' } : {}) }));
      return res.writeHead(response.status, { ...headers, ...Object.fromEntries(response.headers) })
        .end(Buffer.from(await response.arrayBuffer()));
    }
    const file = url.pathname === '/' ? 'index.html' : url.pathname.slice(1);
    if (req.method !== 'GET' || !fileNames.has(file)) return res.writeHead(404, headers).end();
    const data = await readFile(join(candidate, 'integration', 'public', file));
    res.writeHead(200, { ...headers, 'Content-Type': types[file.split('.').at(-1)] }).end(data);
  } catch {
    if (!res.headersSent) res.writeHead(500, headers);
    res.end();
  }
}).listen(18889, '127.0.0.1', () => console.log(`Super Admin staging (sample data) ${origin}`));
