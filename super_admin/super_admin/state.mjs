import { createHash, randomUUID } from 'node:crypto';
import { mkdir, open, readFile, rename, unlink } from 'node:fs/promises';
import { dirname } from 'node:path';
import { ApiError, assertId, assertStore } from './core.mjs';

export const DATA_COLLECTIONS = ['products', 'orders', 'customers', 'deliveries', 'payroll', 'audit', 'notifications', 'stockMoves', 'requests', 'businessEntries'];
export function canonical(value) {
  if (Array.isArray(value)) return value.map(canonical);
  if (value && typeof value === 'object') return Object.fromEntries(Object.keys(value).sort().map(key => [key, canonical(value[key])]));
  return value;
}
export const hash = value => createHash('sha256').update(JSON.stringify(canonical(value))).digest('hex');
export const clone = value => structuredClone(value);
// A reviewed plan is valid for five minutes. An existing receipt is returned
// before this check so retries of an already committed request remain safe.
export function assertFreshPlan(plan, now = Date.now()) {
  const at = typeof plan?.at === 'string' ? Date.parse(plan.at) : NaN;
  if (!Number.isFinite(at) || !Number.isFinite(now) || at > now + 30000 || now - at > 300000) {
    throw new ApiError(409, 'PLAN_EXPIRED', 'Bản xem trước đã hết hạn. Hãy xem trước lại trước khi lưu.');
  }
}

export const emptyData = () => ({ schema: 1, ...Object.fromEntries(DATA_COLLECTIONS.map(key => [key, []])) });
export function parseAdminEpoch(raw) {
  if (raw == null) return 0;
  if (!Number.isSafeInteger(raw) || raw < 0) throw new ApiError(422, 'INVALID_META', 'Phiên bản quản trị không hợp lệ.');
  return raw;
}
export const sameMeta = (a, b) => a?.revision === b?.revision && a?.generation === b?.generation && parseAdminEpoch(a?.adminEpoch) === parseAdminEpoch(b?.adminEpoch);
// Legacy local adapters have no epoch. The REST adapter always supplies one.
export function advanceMeta(previous, changed = true) {
  validateMeta(previous);
  if (!changed) return clone(previous);
  if (previous.revision === Number.MAX_SAFE_INTEGER || parseAdminEpoch(previous.adminEpoch) === Number.MAX_SAFE_INTEGER) throw new ApiError(422, 'REVISION_LIMIT', 'Phiên bản vượt giới hạn tăng an toàn; chưa ghi dữ liệu.');
  return { ...previous, revision: previous.revision + 1, ...(Object.hasOwn(previous, 'adminEpoch') ? {adminEpoch: parseAdminEpoch(previous.adminEpoch) + 1} : {}) };
}
function safeJson(value, depth = 0) {
  if (depth > 64) throw new ApiError(422, 'JSON_DEPTH', 'JSON lồng quá sâu; chưa nhận dữ liệu.');
  if (typeof value === 'number' && !Number.isSafeInteger(value)) throw new ApiError(422, 'UNSAFE_NUMBER', 'Dữ liệu số phải là số nguyên an toàn.');
  if (value && typeof value === 'object') for (const child of Object.values(value)) safeJson(child, depth + 1);
}
export function validateMeta(meta) {
  if (!meta || !Number.isSafeInteger(meta.revision) || meta.revision < 0 || !(meta.generation === null || (typeof meta.generation === 'string' && meta.generation.length > 0 && meta.generation.length <= 256))) throw new ApiError(422, 'INVALID_META', 'Revision/generation không hợp lệ; không tự suy phiên bản.');
  parseAdminEpoch(meta.adminEpoch);
}
export function validateData(data) {
  if (!data || data.schema !== 1 || DATA_COLLECTIONS.some(key => !Array.isArray(data[key]))) throw new ApiError(422, 'INVALID_DATA', 'Snapshot phải có schema 1 và đầy đủ collection dạng danh sách.');
  safeJson(data);
  for (const collection of DATA_COLLECTIONS) {
    const ids = new Set();
    for (const row of data[collection]) {
      try { if (!row || Array.isArray(row)) throw new Error(); assertId(row.id); }
      catch { throw new ApiError(422, 'INVALID_ROW', `Collection ${collection} có bản ghi/ID không hợp lệ.`); }
      if (ids.has(row.id)) throw new ApiError(422, 'DUPLICATE_ID', `Collection ${collection} có ID trùng; không tự gộp.`);
      ids.add(row.id);
    }
  }
}
export function changesBetween(before, after, store) {
  const changes = [];
  for (const collection of DATA_COLLECTIONS) {
    const left = new Map((before[collection] ?? []).map(row => [row.id, row]));
    const right = new Map((after[collection] ?? []).map(row => [row.id, row]));
    for (const id of new Set([...left.keys(), ...right.keys()])) {
      if (typeof id !== 'string' || !id || id.includes('/')) throw new ApiError(422, 'BAD_ID', 'Có bản ghi thiếu/sai ID.');
      if (hash(left.get(id) ?? null) !== hash(right.get(id) ?? null)) changes.push({ store, collection, id, before: left.get(id) ?? null, after: right.get(id) ?? null });
    }
  }
  return changes;
}
export function verifyBackup(backup) {
  if (backup?.format !== 'vlxd-superadmin-backup-1' || typeof backup.sha256 !== 'string') throw new ApiError(422, 'BAD_BACKUP', 'Sai định dạng backup Super Admin.');
  safeJson(backup);
  try { assertId(backup.id); } catch { throw new ApiError(422, 'BAD_BACKUP', 'Backup thiếu hoặc sai mã bản sao.'); }
  if (typeof backup.at !== 'string' || backup.at.length > 128 || !Number.isFinite(Date.parse(backup.at)) || typeof backup.actor !== 'string' || !backup.actor.trim() || backup.actor.length > 128) throw new ApiError(422, 'BAD_BACKUP', 'Ngày tạo/người tạo backup không hợp lệ; chưa lưu bản sao.');
  const { sha256, ...body } = backup;
  if (hash(body) !== sha256) throw new ApiError(422, 'BAD_CHECKSUM', 'Checksum backup không khớp.');
  if (!body.stores || typeof body.stores !== 'object' || Array.isArray(body.stores)) throw new ApiError(422, 'BAD_BACKUP', 'Backup thiếu danh sách cửa hàng hợp lệ.');
  for (const [store, snapshot] of Object.entries(body.stores ?? {})) {
    try { assertStore(store); } catch { throw new ApiError(422, 'BAD_BACKUP', 'Backup chứa cửa hàng không được hỗ trợ.'); }
    validateMeta(snapshot?.meta); validateData(snapshot?.data);
  }
  if (!Object.keys(body.stores ?? {}).length) throw new ApiError(422, 'BAD_BACKUP', 'Backup rỗng.');
  return body;
}

export class LocalState {
  constructor(stores, { file, beforePersist } = {}) {
    this.state = { version: 1, stores: clone(stores), plans: {}, operations: {}, backups: {}, jobs: {} };
    this.file = file; this.beforePersist = beforePersist; this.queue = Promise.resolve();
    this.writable = true; this.isolated = true;
  }
  async initialize() {
    if (!this.file) return;
    try {
      const envelope = JSON.parse(await readFile(this.file, 'utf8'));
      if (hash(envelope.value) !== envelope.sha256 || envelope.value.version !== 1) throw new Error('State checksum');
      this.state = envelope.value;
    } catch (error) { if (error.code !== 'ENOENT') throw new Error('Local Super Admin state không hợp lệ; không tự reset.'); }
  }
  async atomic(operation) {
    const task = this.queue.then(async () => {
      const next = clone(this.state), result = await operation(next);
      await this.beforePersist?.(next);
      if (this.file) {
        const encoded = JSON.stringify({ value: next, sha256: hash(next) });
        if (Buffer.byteLength(encoded) > 64 * 1024 * 1024) throw new ApiError(413, 'STATE_LIMIT', 'Kho journal DEMO vượt 64 MiB; xuất bản sao để quản lý, không tự xóa audit.');
        await mkdir(dirname(this.file), { recursive: true });
        const temp = `${this.file}.${randomUUID()}.tmp`;
        try {
          const handle = await open(temp, 'wx', 0o600);
          try { await handle.writeFile(encoded); await handle.sync(); } finally { await handle.close(); }
          await rename(temp, this.file);
        } catch (error) { await unlink(temp).catch(() => {}); throw error; }
      }
      this.state = next; return clone(result);
    });
    this.queue = task.catch(() => {}); return task;
  }
  async snapshots(stores) { await this.queue; return Object.fromEntries(stores.map(store => [assertStore(store), clone(this.state.stores[store])])); }
  async get(kind, id) { await this.queue; return clone(Object.hasOwn(this.state[kind] ?? {}, id) ? this.state[kind][id] : null); }
  async headHash() { await this.queue; return Object.values(this.state.operations).at(-1)?.recordHash ?? null; }
  async list(kind) { await this.queue; return Object.values(clone(this.state[kind])).map(row => kind === 'plans' ? { id: row.id, at: row.at, summary: row.summary } : kind === 'backups' ? { id: row.id, at: row.at, sha256: row.sha256, stores: Object.keys(row.stores) } : row).reverse(); }
  async put(kind, id, value) { return this.atomic(next => { if (next[kind][id]) throw new ApiError(409, 'EXISTS', 'Bản ghi quản trị đã tồn tại.'); next[kind][id] = clone(value); return value; }); }
  async commit(plan, { job } = {}) {
    return this.atomic(next => {
      const prior = next.operations[plan.id];
      if (prior) { if (prior.digest !== plan.digest) throw new ApiError(409, 'IDEMPOTENCY', 'Operation ID có nội dung khác.'); return prior; }
      if ((Object.values(next.operations).at(-1)?.recordHash ?? null) !== (plan.previousHash ?? null)) throw new ApiError(409, 'AUDIT_HEAD_CHANGED', 'Nhật ký quản trị vừa đổi; xem trước lại.');
      for (const [store, meta] of Object.entries(plan.expected)) if (!sameMeta(next.stores[store].meta, meta)) throw new ApiError(409, 'STALE_PLAN', 'Revision/generation đã đổi; chạy lại xem trước.');
      if (job && next.jobs[job.id]?.cursor !== job.expectedCursor) throw new ApiError(409, 'STALE_JOB', 'Checkpoint job đã thay đổi.');
      for (const change of plan.changes) {
        const rows = next.stores[change.store].data[change.collection];
        const index = rows.findIndex(row => row.id === change.id);
        if (hash(index < 0 ? null : rows[index]) !== hash(change.before)) throw new ApiError(409, 'ROW_CONFLICT', 'Bản ghi đã thay đổi ngoài revision.');
        if (change.after === null) { if (!this.isolated) throw new ApiError(409, 'DELETE_GATE', 'Client chưa hỗ trợ xóa vật lý.'); rows.splice(index, 1); }
        else if (index < 0) rows.push(clone(change.after));
        else rows[index] = clone(change.after);
      }
      const committed = committedRecord(plan, next.stores);
      next.operations[plan.id] = committed;
      if (job) next.jobs[job.id] = clone(job.value);
      return committed;
    });
  }
}

export function committedRecord(plan, stores) {
  const at = new Date().toISOString(), afterMeta = {};
  for (const store of new Set(plan.changes.map(change => change.store))) {
    const previous = stores[store].meta;
    validateMeta(previous);
    if (previous.revision === Number.MAX_SAFE_INTEGER) throw new ApiError(422, 'REVISION_LIMIT', 'Revision vượt giới hạn tăng an toàn; chưa ghi dữ liệu.');
    const auditId = `commit-${plan.id}`;
    const meta = { ...advanceMeta(previous), mutationId: plan.id, updatedBy: plan.actor, updatedAt: at, auditId };
    stores[store].meta = meta; afterMeta[store] = clone(meta);
    stores[store].data.audit.push({ id: auditId, actor: plan.actor, action: 'Super Admin commit', target: plan.id, mutationId: plan.id, at, detail: plan.summary });
  }
  const result = { id: plan.id, digest: plan.digest, actor: plan.actor, at, summary: plan.summary, beforeMeta: plan.expected, afterMeta, changes: plan.changes.length, backupId: plan.id, previousHash: plan.previousHash ?? null, jobId: plan.jobId ?? null };
  return { ...result, recordHash: hash(result) };
}
