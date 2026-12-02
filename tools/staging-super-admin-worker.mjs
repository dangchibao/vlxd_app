import { verifyStagingAdminBearer } from './staging-admin-session.mjs';
import { LocalState } from './candidate/super_admin/state.mjs';
import { seedStores } from './candidate/super_admin/demo.mjs';
import { localProfiles } from './candidate/super_admin/profile-admin.mjs';
import { ApiError } from './candidate/super_admin/core.mjs';
import { RELEASE_READY } from './candidate/super_admin/release-policy.mjs';
import { sharedGateway } from './candidate/integration/gateway.mjs';
import { loadCalculator } from './candidate/integration/domain-js.mjs';
import { sampleAuthLifecycle } from './staging-super-admin-sample-auth.mjs';

const project = 'vlxd-staging';
const origin = 'https://vlxd-super-admin-staging.ngoc-thanh-161df6.workers.dev';
const authBase = 'https://identitytoolkit.googleapis.com';
const aliasEmail = 'admin@accounts.vlxd-staging.invalid';
const headers = { 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'X-Frame-Options': 'DENY',
  'Referrer-Policy': 'no-referrer', 'Strict-Transport-Security': 'max-age=31536000',
  'Content-Security-Policy': `default-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self' ${authBase}; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; object-src 'none'` };
const error = (status, code, message) => Response.json({ code, message }, { status, headers });

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const from = request.headers.get('Origin');
    if (url.origin !== origin || (from && from !== origin)) return error(403, 'INVALID_ORIGIN', 'Nguồn truy cập không được phép.');
    if (env.STAGING_PROJECT_ID !== project || RELEASE_READY !== false) return error(503, 'CONFIG', 'Cấu hình staging chưa hợp lệ.');
    const writeMode = env.STAGING_WRITE_MODE ?? 'sample'; // Keep the previously deployed configuration compatible.
    if (!['locked', 'sample'].includes(writeMode)) return error(503, 'CONFIG', 'Chế độ ghi staging chưa hợp lệ.');
    if (!url.pathname.startsWith('/api/')) {
      const response = await env.ASSETS.fetch(request);
      return new Response(response.body, { status: response.status, headers: { ...Object.fromEntries(response.headers), ...headers } });
    }
    const safeHeaders = new Headers(request.headers);
    safeHeaders.delete('Authorization');
    if (!(url.pathname === '/api/config' && request.method === 'GET')) {
      const authorization = request.headers.get('Authorization');
      let result = await verifyStagingAdminBearer(authorization, env);
      if (result.status === 403 && writeMode === 'locked' && env.STAGING_ALIAS_UID) {
        result = await verifyStagingAdminBearer(authorization, {
          STAGING_PROJECT_ID: project, STAGING_ADMIN_UID: env.STAGING_ALIAS_UID,
          STAGING_ADMIN_EMAIL: aliasEmail, STAGING_FIREBASE_API_KEY: env.STAGING_FIREBASE_API_KEY,
        });
      }
      if (!result.actor) return error(result.status, 'ACCESS_DENIED', 'Tài khoản hoặc phiên đăng nhập staging không hợp lệ.');
      safeHeaders.set('Authorization', `Bearer ${result.actor.uid}.${result.actor.authTime}`);
    }
    if (writeMode === 'locked' && request.method !== 'GET') {
      return error(503, 'STAGING_WRITES_LOCKED', 'Tạm khóa thao tác ghi dữ liệu mẫu.');
    }
    const internal = new Request(request, { headers: safeHeaders });
    const object = env.SAMPLE_STATE.get(env.SAMPLE_STATE.idFromName('vlxd-staging-sample-v1'));
    const response = await object.fetch(internal);
    if (writeMode === 'locked' && url.pathname === '/api/config' && response.ok) {
      const config = await response.json();
      return Response.json({ ...config, staging: true, loginAlias: env.STAGING_ALIAS_UID ? aliasEmail : null,
        readOnly: true, onlineReadOnly: true, commands: {}, authLifecycle: false, profileMode: null },
        { headers: { ...Object.fromEntries(response.headers), ...headers } });
    }
    return new Response(response.body, { status: response.status, headers: { ...Object.fromEntries(response.headers), ...headers } });
  },
};

export class SampleState {
  constructor(context, env) {
    this.env = env;
    const sql = context.storage.sql;
    this.ready = context.blockConcurrencyWhile(async () => {
      sql.exec('CREATE TABLE IF NOT EXISTS sample (id INTEGER PRIMARY KEY, value TEXT NOT NULL)');
      this.backend = new LocalState(seedStores(), { beforePersist(next) {
        const payload = JSON.stringify(next);
        if (new TextEncoder().encode(payload).byteLength > 1024 * 1024) {
          throw new ApiError(413, 'STAGING_LIMIT', 'Kho mẫu đã đạt giới hạn 1 MiB.');
        }
        sql.exec('INSERT OR REPLACE INTO sample (id, value) VALUES (1, ?)', payload);
      } });
      const saved = sql.exec('SELECT value FROM sample WHERE id = 1').toArray()[0];
      if (saved) this.backend.state = JSON.parse(saved.value);
      const profiles = localProfiles(this.backend);
      const { authLifecycle, profileAdapter } = await sampleAuthLifecycle(this.backend, profiles, env.STAGING_ADMIN_UID);
      this.gateway = sharedGateway({ backend: this.backend, origin, authBase, apiKey: env.STAGING_FIREBASE_API_KEY,
        profileAdapter, authLifecycle, calculate: await loadCalculator(), cloud: false,
        async authenticate(token) {
          const [uid, stamp] = token.split('.');
          const authTime = Number(stamp);
          const allowed = uid === env.STAGING_ADMIN_UID || (env.STAGING_WRITE_MODE === 'locked' && uid === env.STAGING_ALIAS_UID);
          if (!allowed || !Number.isSafeInteger(authTime) || authTime < 1) {
            throw new ApiError(403, 'ACCESS_DENIED', 'Phiên staging không hợp lệ.');
          }
          return { uid, authTime };
        },
      });
    });
  }

  async fetch(request) {
    await this.ready;
    return this.gateway(request);
  }
}
