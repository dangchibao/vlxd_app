import { test } from 'node:test';
import assert from 'node:assert/strict';
import { seedStores } from '../demo.mjs';
import { LocalState, hash, emptyData, verifyBackup } from '../state.mjs';
import { Operations } from '../operations.mjs';

const actor = { uid: 'sandbox-backup-admin' };
function backup() {
  const value = { id: 'verified-backup', format: 'vlxd-superadmin-backup-1', at: '2026-11-24T00:00:00Z', actor: actor.uid, stores: seedStores(), excludes: [] };
  return sign(value);
}
function sign(value) { delete value.sha256; value.sha256 = hash(value); return value; }
function setup(stores = seedStores()) { const backend = new LocalState(stores); return { backend, ops: new Operations(backend) }; }
const restoreRequest = backupId => ({ backupId, store: 'bay-hai', collection: 'orders', ids: ['DEMO-DH-1'], reason: 'Phục hồi hóa đơn bị thiếu trong sandbox' });

test('checksum-valid backups reject invalid metadata and malformed document rows with controlled errors', () => {
  const badValues = [
    value => { value.stores['bay-hai'] = null; },
    value => { delete value.stores['bay-hai'].meta; },
    value => { value.stores['bay-hai'].meta.revision = -1; },
    value => { value.stores['bay-hai'].meta.revision = '1'; },
    value => { value.stores['bay-hai'].meta.generation = {}; },
    value => { value.stores['bay-hai'].data.products.push(null); },
    value => { value.stores['bay-hai'].data.requests = {}; },
    value => { value.stores['bay-hai'].data.products[0].externalQuantity = 0.5; },
  ];
  for (const change of badValues) {
    const value = backup(); change(value); sign(value);
    assert.throws(() => verifyBackup(value), error => error.status === 422);
  }
  const legacy = backup(); legacy.stores['bay-hai'].meta.generation = null; sign(legacy);
  assert.doesNotThrow(() => verifyBackup(legacy));
});

test('backup import refuses missing customer/order relationships and preserves the sandbox', async () => {
  for (const change of [
    value => { value.stores['bay-hai'].data.orders[0].customerId = 'MISSING-CUSTOMER'; },
    value => { value.stores['bay-hai'].data.deliveries.push({ id: 'ORPHAN-DELIVERY', orderId: 'MISSING-ORDER', status: 'Đang giao' }); },
    value => { value.stores['bay-hai'].data.requests = []; },
  ]) {
    const f = setup(), before = hash(f.backend.state.stores), value = backup(); change(value); sign(value);
    await assert.rejects(f.ops.importBackup(value, actor), error => error.status === 422);
    assert.equal(hash(f.backend.state.stores), before); assert.equal((await f.backend.list('backups')).length, 0);
  }
});

test('backup headers and excessive nesting fail before storage or SDK serialization', () => {
  for (const change of [
    value => { delete value.at; },
    value => { value.at = {}; },
    value => { value.at = 'not-a-date'; },
    value => { value.id = 'unsafe/id'; },
    value => { value.actor = null; },
    value => { value.stores = []; },
    value => { let nested = {}; value.extra = nested; for (let depth = 0; depth < 70; depth++) { nested.next = {}; nested = nested.next; } },
  ]) {
    const value = backup(); change(value); sign(value);
    assert.throws(() => verifyBackup(value), error => error.status === 422);
  }
});

test('revision overflow cannot publish partial row changes or create a receipt', async () => {
  const stores = seedStores(); stores['bay-hai'].meta.revision = Number.MAX_SAFE_INTEGER;
  const f = setup(stores), before = hash(f.backend.state.stores);
  const plan = await f.ops.preview({ store: 'bay-hai', commands: [{ type: 'product.save', id: 'DEMO-GACH-1', args: { price: 123000 }, reason: 'Kiểm tra giới hạn revision' }] }, actor);
  await assert.rejects(f.ops.apply(plan.id, plan.digest, actor), error => error.code === 'REVISION_LIMIT');
  assert.equal(hash(f.backend.state.stores), before); assert.equal((await f.backend.list('operations')).length, 0);
});

test('selective order restore includes the original request index and remains idempotent after ACK loss', async () => {
  const f = setup(), original = await f.ops.backup(['bay-hai'], actor);
  f.backend.state.stores['bay-hai'].data.orders = [];
  f.backend.state.stores['bay-hai'].data.requests = [];
  const plan = await f.ops.restore(restoreRequest(original.id), actor);
  assert(plan.changes.some(row => row.collection === 'requests' && row.after.id === 'DEMO-REQUEST-1' && row.after.orderId === 'DEMO-DH-1'));
  const receipt = await f.ops.apply(plan.id, plan.digest, actor);
  assert.deepEqual(await f.ops.apply(plan.id, plan.digest, actor), receipt);
  const data = (await f.backend.snapshots(['bay-hai']))['bay-hai'].data;
  assert.equal(data.orders.length, 1); assert.deepEqual(data.requests, [{ id: 'DEMO-REQUEST-1', orderId: 'DEMO-DH-1' }]);
});

test('selective restore cannot reassign a retired request identity to another order', async () => {
  const f = setup(), original = await f.ops.backup(['bay-hai'], actor);
  f.backend.state.stores['bay-hai'].data.orders = [];
  f.backend.state.stores['bay-hai'].data.requests = [{ id: 'DEMO-REQUEST-1', orderId: 'RETIRED-OTHER' }];
  const before = hash(f.backend.state.stores);
  await assert.rejects(f.ops.restore(restoreRequest(original.id), actor), error => error.status === 409);
  assert.equal(hash(f.backend.state.stores), before); assert.equal((await f.backend.list('plans')).length, 0);
});

test('selective restore rejects missing dependencies instead of silently inventing customers or orders', async () => {
  const f = setup(), original = await f.ops.backup(['bay-hai'], actor);
  f.backend.state.stores['bay-hai'].data.orders = [];
  f.backend.state.stores['bay-hai'].data.customers = [];
  f.backend.state.stores['bay-hai'].data.requests = [];
  await assert.rejects(f.ops.restore(restoreRequest(original.id), actor), error => error.status === 422);
  const source = backup(); source.stores['bay-hai'].data.deliveries.push({ id: 'VALID-DELIVERY', orderId: 'DEMO-DH-1', status: 'Đang giao' }); sign(source);
  const target = setup({ ...seedStores(), 'bay-hai': { meta: { revision: 0, generation: 'EMPTY' }, data: emptyData() } });
  const imported = await target.ops.importBackup(source, actor);
  await assert.rejects(target.ops.restore({ backupId: imported.id, store: 'bay-hai', collection: 'deliveries', ids: ['VALID-DELIVERY'], reason: 'Không phục hồi chuyến mồ côi' }, actor), error => error.status === 422);
});

test('invalid selective scopes fail before loading a backup and never fall back to full restore', async () => {
  const f = setup(), request = { backupId: 'not-loaded', store: 'bay-hai', reason: 'Kiểm tra phạm vi phục hồi' };
  for (const scope of [
    { ids: ['ONE'] },
    { collection: 'products', ids: ['ONE', 'ONE'] },
    { collection: 'products', ids: Array.from({ length: 181 }, (_, index) => `ID-${index}`) },
    { collection: 'audit', ids: ['ONE'] },
    { collection: 'requests', ids: ['ONE'] },
  ]) await assert.rejects(f.ops.restore({ ...request, ...scope }, actor), error => error.code === 'RESTORE_SCOPE');
  await assert.rejects(f.ops.restore({ ...request, reason: 'x'.repeat(1001) }, actor), error => error.code === 'REASON');
  assert.equal((await f.backend.list('plans')).length, 0);
});
