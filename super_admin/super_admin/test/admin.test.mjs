import { test } from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { request as httpRequest } from 'node:http';
import { createAdminServer } from '../server.mjs';
import { demoAdapter } from '../demo.mjs';
import { systemAuthenticator } from '../firestore.mjs';
import { ApiError, COPY_FIELDS, inspectRows, inventory, planCatalogCopy } from '../core.mjs';

async function serve(t, adapter = demoAdapter(), options = {}) {
  const server = createAdminServer({ adapter, demo: true, ...options });
  server.listen(0, '127.0.0.1'); await once(server, 'listening');
  t.after(() => new Promise(resolve => server.close(resolve)));
  const base = `http://127.0.0.1:${server.address().port}`;
  const request = (path, { method = 'GET', body, token = 'demo', headers = {} } = {}) => fetch(base + path, { method, headers: { Authorization: `Bearer ${token}`, ...(body ? { 'Content-Type': 'application/json', Origin: base } : {}), ...headers }, body: body ? JSON.stringify(body) : undefined });
  request.base = base;
  return request;
}

test('system rights require allowlisted UID, valid token, revocation and enabled account', async () => {
  const checked = [];
  const auth = { async verifyIdToken(token, revoked) { checked.push(revoked); if (['expired', 'forged', 'revoked'].includes(token)) throw Error(); return { uid: token, role: 'owner', superAdmin: true }; }, async getUser(uid) { return { disabled: uid === 'locked' }; } };
  const check = systemAuthenticator(auth, new Set(['system', 'locked']));
  assert.deepEqual(await check('system'), { uid: 'system', authTime: 0 });
  for (const token of ['owner', 'sales', 'locked', 'expired', 'forged', 'revoked']) await assert.rejects(check(token), error => error.status === 403);
  assert(checked.every(Boolean));
});

test('unauthenticated requests cannot read either store; ordinary write routes are absent', async t => {
  const request = await serve(t);
  assert.equal((await request('/api/stores/bay-hai/products', { token: '' })).status, 401);
  assert.equal((await request('/api/stores/hai-soc/products', { token: 'owner' })).status, 403);
  for (const method of ['POST', 'PATCH', 'DELETE']) assert.equal((await request('/api/stores/bay-hai/products/DEMO-GACH-1', { method })).status, 405);
});

test('store, collection, page size, path and origin are checked before reads', async t => {
  const adapter = demoAdapter(); let reads = 0;
  adapter.list = async () => { reads++; throw Error(); };
  const request = await serve(t, adapter);
  for (const path of ['/api/stores/evil/products', '/api/stores/bay-hai/secrets', '/api/stores/bay-hai/products?limit=1000', '/api/stores/bay-hai/products?after=a%2Fb']) assert.equal((await request(path)).status, 400);
  assert.equal((await request('/api/session', { headers: { Origin: 'https://evil.example' } })).status, 403);
  const hostStatus = await new Promise((resolve, reject) => {
    const raw = httpRequest(`${request.base}/api/session`, { headers: { Host: 'evil.example', Authorization: 'Bearer demo' } }, response => { response.resume(); resolve(response.statusCode); });
    raw.on('error', reject); raw.end();
  });
  assert.equal(hostStatus, 403);
  assert.equal((await request('/package.json')).status, 404);
  assert.equal(reads, 0);
});

test('pagination returns stable cursor and separates stores', async t => {
  const request = await serve(t);
  const first = await (await request('/api/stores/bay-hai/products?limit=1')).json();
  assert.equal(first.rows.length, 1); assert.equal(first.next, 'DEMO-GACH-1');
  const next = await (await request(`/api/stores/bay-hai/products?limit=1&after=${first.next}`)).json();
  assert.equal(next.rows[0].id, 'DEMO-GACH-2'); assert.equal(next.next, null);
  const target = await (await request('/api/stores/hai-soc/products')).json();
  assert.equal(target.rows.length, 1); assert.notEqual(target.rows[0].value.price, first.rows[0].value.price);
});

test('errors do not expose backend secrets; rate limit applies', async t => {
  const adapter = demoAdapter(); adapter.overview = async () => { throw Error('PRIVATE-KEY-DO-NOT-LEAK'); };
  const request = await serve(t, adapter, { maxRequests: 2 });
  const result = await request('/api/stores/bay-hai/overview');
  assert.equal(result.status, 500); assert(!JSON.stringify(await result.json()).includes('PRIVATE-KEY'));
  await request('/api/session'); assert.equal((await request('/api/session')).status, 429);
});

test('catalog preview never imports lots, stock or history and preserves target identity', async () => {
  const adapter = demoAdapter();
  const inputs = await adapter.copyInputs('bay-hai', 'hai-soc', ['DEMO-GACH-1', 'DEMO-GACH-2']);
  const before = JSON.stringify(inputs);
  const args = { source: 'bay-hai', target: 'hai-soc', fields: [...COPY_FIELDS], strategy: 'update', ...inputs };
  const plan = planCatalogCopy(args);
  assert.equal(plan.executable, false);
  assert.equal(plan.rows[0].status, 'update');
  assert.equal(plan.rows[0].after.id, inputs.targetRows[0].id);
  assert.deepEqual(plan.rows[0].after.lots, inputs.targetRows[0].value.lots);
  assert(!Object.hasOwn(plan.rows[0].patch, 'lots'));
  assert.equal(plan.rows[1].status, 'create'); assert.deepEqual(plan.rows[1].after.lots, []);
  assert.equal(plan.digest, planCatalogCopy(args).digest);
  assert.equal(JSON.stringify(inputs), before);
});

test('copy preview blocks conversion conflicts, duplicate SKU, wrong fields and hidden sources', async () => {
  const adapter = demoAdapter(), input = await adapter.copyInputs('bay-hai', 'hai-soc', ['DEMO-GACH-1']);
  const args = { source: 'bay-hai', target: 'hai-soc', fields: [...COPY_FIELDS], strategy: 'update', ...input };
  input.targetRows[0].value.ratio = 25000;
  assert.equal(planCatalogCopy(args).rows[0].status, 'conflict');
  assert.throws(() => planCatalogCopy({ ...args, fields: ['lots'] }), ApiError);
  assert.throws(() => planCatalogCopy({ ...args, target: 'bay-hai' }), ApiError);
  input.targetRows.push(structuredClone(input.targetRows[0]));
  assert.equal(planCatalogCopy(args).rows[0].status, 'conflict');
  input.targetRows = []; input.sourceRows[0].value.deleted = true;
  assert.equal(planCatalogCopy({ ...args, ...input }).rows[0].status, 'conflict');
});

test('invalid copy selection fails before querying documents; preview endpoint cannot apply', async t => {
  const adapter = demoAdapter(); let reads = 0;
  adapter.copyInputs = async () => { reads++; throw Error(); };
  const request = await serve(t, adapter);
  const body = { source: 'bay-hai', target: 'hai-soc', ids: ['P1'], fields: ['price'] };
  for (const invalid of [{ ...body, fields: ['lots'] }, { ...body, ids: ['../P1'] }, { ...body, ids: ['P1', 'P1'] }, { ...body, ids: Array(101).fill('P1') }]) assert.equal((await request('/api/copy/preview', { method: 'POST', body: invalid })).status, 400);
  assert.equal(reads, 0);
  assert.equal((await request('/api/copy/apply', { method: 'POST', body })).status, 405);
});

test('copy API returns before/after in both directions without changing source data', async t => {
  const request = await serve(t);
  for (const [source, target] of [['bay-hai', 'hai-soc'], ['hai-soc', 'bay-hai']]) {
    const response = await request('/api/copy/preview', { method: 'POST', body: { source, target, ids: ['DEMO-GACH-1'], fields: [...COPY_FIELDS], strategy: 'update' } });
    assert.equal(response.status, 200);
    const plan = await response.json(); assert.equal(plan.rows[0].status, 'update'); assert.equal(plan.executable, false);
  }
  const row = await (await request('/api/stores/bay-hai/products/DEMO-GACH-1')).json();
  assert.equal(row.value.price, 100000); assert.equal(row.value.lots[0].area, 720000);
});

test('data doctor distinguishes missing data, retained stock and wrong invoice totals', () => {
  assert.equal(inventory({ lots: [{ area: 10000, reserved: 10000 }] }).status, 'Đã giữ hết');
  assert.equal(inventory({ lots: [{ area: -1, reserved: 0 }] }).status, 'Tồn âm');
  assert.equal(inventory({}), null);
  const invoice = { id: 'DH1', subtotal: 100, discount: 10, ship: 50, total: 150, lines: [{ amount: 110 }], payments: [{ amount: 100 }, { amount: 100, voided: true }] };
  assert.deepEqual(inspectRows('orders', [{ id: 'DH1', value: invoice }]).issues, []);
  invoice.total = 151;
  assert.equal(inspectRows('orders', [{ id: 'DH1', value: invoice }]).issues[0].message, 'Tổng thanh toán không khớp tiền hàng sau giảm giá + phí giao.');
});

test('public config rejects accidentally supplied private credentials', () => {
  assert.throws(() => createAdminServer({ adapter: demoAdapter(), apiKey: '{"private_key":"SECRET"}' }), error => !error.message.includes('SECRET'));
});

test('copy refuses guessed numeric fields and destination ID collisions', async () => {
  const adapter = demoAdapter();
  const input = await adapter.copyInputs('bay-hai', 'hai-soc', ['DEMO-GACH-2']);
  const args = { source: 'bay-hai', target: 'hai-soc', fields: [...COPY_FIELDS], ...input };
  delete input.sourceRows[0].value.ratio;
  assert.equal(planCatalogCopy(args).rows[0].status, 'conflict');
  input.sourceRows[0].value.ratio = 14400;
  input.targetRows.push({ id: 'DEMO-GACH-2', value: { ...input.targetRows[0].value, id: 'DEMO-GACH-2', code: 'OTHER' } });
  assert.equal(planCatalogCopy(args).rows[0].status, 'conflict');
});

test('body, content type and fresh-read conflict are enforced without exposing data', async t => {
  const adapter = demoAdapter();
  adapter.list = async () => { throw new ApiError(409, 'STALE_READ', 'Dữ liệu vừa thay đổi.'); };
  const request = await serve(t, adapter);
  const body = { source: 'bay-hai', target: 'hai-soc', ids: ['DEMO-GACH-1'], fields: ['price'] };
  assert.equal((await request('/api/copy/preview', { method: 'POST', body, headers: { 'Content-Type': 'text/plain' } })).status, 415);
  assert.equal((await request('/api/copy/preview', { method: 'POST', body, headers: { Origin: '' } })).status, 403);
  assert.equal((await request('/api/copy/preview', { method: 'POST', body: { ...body, extra: 'x'.repeat(70000) } })).status, 413);
  assert.equal((await request('/api/stores/bay-hai/products')).status, 409);
});
