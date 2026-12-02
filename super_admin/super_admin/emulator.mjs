import {resolve,join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {emulatorProfiles} from './profile-admin.mjs';
import { createRequire } from 'node:module';
import { gzipSync, gunzipSync } from 'node:zlib';
import { randomUUID } from 'node:crypto';
import { ApiError, assertStore } from './core.mjs';
import { DATA_COLLECTIONS, clone, committedRecord, emptyData, hash, sameMeta, validateMeta } from './state.mjs';
import { demoAdapter } from './demo.mjs';
import { systemAuthenticator } from './firestore.mjs';

export const EMULATOR_PROJECT = 'demo-vlxd-superadmin';
const names = { plans: 'superAdminSandboxPlans', operations: 'superAdminSandboxOperations', backups: 'superAdminSandboxBackups', jobs: 'superAdminSandboxJobs' };
function documentMeta(doc) {
  const value = doc.exists ? { revision: doc.data().revision, generation: doc.data().generation ?? null } : { revision: 0, generation: null };
  validateMeta(value); return value;
}
function localHost(value) {
  if (!/^(127\.0\.0\.1|localhost):[0-9]{2,5}$/.test(value ?? '') || Number(value.split(':').at(-1)) > 65535) throw new Error('Emulator phải có host loopback rõ ràng; không dùng project/host production.');
  return value;
}
export class FirestoreSandbox {
  constructor(db, admin) { this.db = db; this.admin = admin; this.writable = true; this.isolated = true; }
  reference(kind, id) { if (!names[kind]) throw new Error('Invalid admin collection'); return this.db.collection(names[kind]).doc(id); }
  async snapshots(stores) {
    const result = {};
    for (const store of stores) {
      assertStore(store);
      const metaRef = this.db.doc(`stores/${store}/meta/state`);
      const readMeta = async () => documentMeta(await metaRef.get());
      const meta = await readMeta(), data = emptyData(); let bytes = 0;
      for (const collection of DATA_COLLECTIONS) {
        const stream = this.db.collection(`stores/${store}/${collection}`).limit(2001).stream();
        for await (const doc of stream) {
          const value = doc.data().value;
          if (value?.id !== doc.id) throw new ApiError(422, 'ENVELOPE_ID', `Sai ID envelope tại ${collection}/${doc.id}; chưa ghi dữ liệu.`);
          bytes += Buffer.byteLength(JSON.stringify(value));
          if (bytes > 8 * 1024 * 1024 || data[collection].length >= 2000) { stream.destroy(); throw new ApiError(413, 'SNAPSHOT_LIMIT', 'Snapshot sandbox vượt giới hạn; không tải vô hạn.'); }
          data[collection].push(value);
        }
      }
      if (!sameMeta(meta, await readMeta())) throw new ApiError(409, 'STALE_READ', 'Snapshot thay đổi trong lúc đọc.');
      result[store] = { meta, data };
    }
    return result;
  }
  async get(kind, id) {
    const ref = this.reference(kind, id), doc = await ref.get();
    if (!doc.exists) return null;
    if (kind === 'operations') return doc.data();
    const manifest = doc.data();
    if (!Number.isInteger(manifest.chunks) || manifest.chunks < 1 || manifest.chunks > 64) throw new ApiError(422, 'ADMIN_MANIFEST', 'Manifest quản trị không hợp lệ.');
    const chunks = [];
    for (let index = 0; index < manifest.chunks; index++) {
      const chunk = await ref.collection('chunks').doc(String(index)).get();
      if (!chunk.exists) throw new ApiError(422, 'ADMIN_BLOB', 'Thiếu chunk backup/plan.');
      chunks.push(Buffer.from(chunk.data().bytes));
    }
    const value = JSON.parse(gunzipSync(Buffer.concat(chunks), { maxOutputLength: 16 * 1024 * 1024 }).toString('utf8'));
    if (hash(value) !== manifest.sha256) throw new ApiError(422, 'ADMIN_CHECKSUM', 'Checksum dữ liệu quản trị không khớp.');
    return value;
  }
  async list(kind) {
    const rows = await this.db.collection(names[kind]).orderBy('at', 'desc').limit(500).get();
    if (kind === 'operations') return rows.docs.map(doc => doc.data());
    return rows.docs.map(doc => ({ id: doc.id, ...doc.data().summary }));
  }
  async headHash() { return (await this.db.doc('superAdminSandboxSystem/head').get()).data()?.recordHash ?? null; }
  async put(kind, id, value) {
    const ref = this.reference(kind, id);
    const encoded = gzipSync(Buffer.from(JSON.stringify(value)));
    if (encoded.length > 8 * 1024 * 1024) throw new ApiError(413, 'ADMIN_PAYLOAD', 'Kế hoạch quá lớn; chia nhỏ.');
    const batch = this.db.batch(); let chunks = 0;
    for (let offset = 0; offset < encoded.length; offset += 300000) batch.create(ref.collection('chunks').doc(String(chunks++)), { bytes: encoded.subarray(offset, offset + 300000) });
    batch.create(ref, { at: value.at ?? new Date().toISOString(), chunks, sha256: hash(value), summary: { at: value.at, summary: value.summary ?? null, cursor: value.cursor ?? null, status: value.status ?? null, stores: value.stores ? Object.keys(value.stores) : null } });
    try { await batch.commit(); } catch (error) { if (error.code === 6) throw new ApiError(409, 'EXISTS', 'Plan/job đã tồn tại.'); throw error; }
    return clone(value);
  }
  async commit(plan, { job } = {}) {
    const ref = this.reference('operations', plan.id), head = this.db.doc('superAdminSandboxSystem/head');
    const jobRef = job ? this.reference('jobs', job.id) : null;
    return this.db.runTransaction(async tx => {
      const prior = await tx.get(ref);
      if (prior.exists) { if (prior.data().digest !== plan.digest) throw new ApiError(409, 'IDEMPOTENCY', 'Operation ID có nội dung khác.'); return prior.data(); }
      const auditHead = await tx.get(head);
      if ((auditHead.data()?.recordHash ?? null) !== (plan.previousHash ?? null)) throw new ApiError(409, 'AUDIT_HEAD_CHANGED', 'Nhật ký đã đổi, xem trước lại.');
      const storedPlan = await tx.get(this.reference('plans', plan.id));
      if (!storedPlan.exists || storedPlan.data().sha256 !== hash(plan)) throw new ApiError(409, 'PLAN_CHANGED', 'Kế hoạch/backup chưa được lưu xác thực.');
      const snapshots = {};
      for (const [store, expected] of Object.entries(plan.expected)) {
        const meta = await tx.get(this.db.doc(`stores/${store}/meta/state`));
        const current = documentMeta(meta);
        if (!sameMeta(current, expected)) throw new ApiError(409, 'STALE_PLAN', 'Revision/generation đã thay đổi.');
        snapshots[store] = { meta: current, data: { audit: [] } };
      }
      let jobManifest;
      if (job) {
        const saved = await tx.get(jobRef); jobManifest = saved.data();
        if (jobManifest?.summary.cursor !== job.expectedCursor) throw new ApiError(409, 'STALE_JOB', 'Checkpoint job đã đổi.');
      }
      const rowRefs = [];
      for (const change of plan.changes) {
        const rowRef = this.db.doc(`stores/${change.store}/${change.collection}/${change.id}`);
        const row = await tx.get(rowRef);
        if (hash(row.exists ? row.data().value : null) !== hash(change.before)) throw new ApiError(409, 'ROW_CONFLICT', 'Bản ghi thay đổi ngoài revision.');
        rowRefs.push(rowRef);
      }
      const receipt = committedRecord(plan, snapshots);
      for (const [store, meta] of Object.entries(receipt.afterMeta)) {
        const envelope = { revision: meta.revision, mutationId: plan.id, updatedBy: plan.actor, updatedAt: this.admin.firestore.FieldValue.serverTimestamp() };
        tx.set(this.db.doc(`stores/${store}/meta/state`), { ...envelope, auditId: meta.auditId, ...(typeof meta.generation === 'string' ? { generation: meta.generation } : {}) });
        tx.create(this.db.doc(`stores/${store}/audit/${meta.auditId}`), { ...envelope, value: snapshots[store].data.audit[0] });
      }
      plan.changes.forEach((change, index) => {
        if (change.after === null) tx.delete(rowRefs[index]);
        else tx.set(rowRefs[index], { value: change.after, revision: receipt.afterMeta[change.store].revision, mutationId: plan.id, updatedBy: plan.actor, updatedAt: this.admin.firestore.FieldValue.serverTimestamp() });
      });
      tx.create(ref, receipt); tx.set(head, { recordHash: receipt.recordHash, id: receipt.id });
      if (job) {
        // Job state fits a small manifest; large immutable input stays in chunks.
        const encoded = gzipSync(Buffer.from(JSON.stringify(job.value)));
        if (encoded.length > 300000) throw new ApiError(413, 'JOB_LIMIT', 'Checkpoint quá lớn; giảm quy mô job.');
        tx.set(jobRef.collection('chunks').doc('0'), { bytes: encoded });
        tx.set(jobRef, { at: job.value.at, chunks: 1, sha256: hash(job.value), summary: { at: job.value.at, cursor: job.value.cursor, status: job.value.status } });
      }
      return receipt;
    });
  }
}

export async function emulatorAdapter(env = process.env) {
  const firestoreHost = localHost(env.FIRESTORE_EMULATOR_HOST), authHost = localHost(env.FIREBASE_AUTH_EMULATOR_HOST);
  if (process.env.FIRESTORE_EMULATOR_HOST !== firestoreHost || process.env.FIREBASE_AUTH_EMULATOR_HOST !== authHost) throw new Error('Emulator env phải được đặt rõ trong process.');
  const allowed = new Set((env.SUPER_ADMIN_UIDS ?? '').split(',').map(uid => uid.trim()).filter(Boolean));
  if (!allowed.size) throw new Error('Emulator cần SUPER_ADMIN_UIDS riêng.');
  const require = createRequire(process.env.SUPER_ADMIN_PROJECT_ROOT ? pathToFileURL(join(resolve(process.env.SUPER_ADMIN_PROJECT_ROOT),'tools','vlxd_backup_safe','package.json')) : new URL('../../tools/vlxd_backup_safe/package.json', import.meta.url));
  const admin = require('firebase-admin');
  const app = admin.initializeApp({ projectId: EMULATOR_PROJECT, credential: { getAccessToken: async () => ({ access_token: 'owner', expires_in: 3600 }) } }, `sandbox-${randomUUID()}`);
  // The installed Admin SDK rejects custom credentials for Firestore. Its locked
  // Firestore client supports explicit insecure loopback and emulator-only owner
  // headers directly, so no ADC or service-account is consulted here.
  const { Firestore } = require('@google-cloud/firestore');
  const backend = new FirestoreSandbox(new Firestore({ projectId: EMULATOR_PROJECT, host: firestoreHost, ssl: false }), admin);
  return { ...demoAdapter({ backend }), authenticate: systemAuthenticator(admin.auth(app), allowed), project: EMULATOR_PROJECT, authBase: `http://${authHost}/identitytoolkit.googleapis.com`, backend, app, profileAdmin:emulatorProfiles(backend.db,admin.auth(app),allowed,admin) };
}
