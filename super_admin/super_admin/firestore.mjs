import { createRequire } from 'node:module';
import { ApiError, assertCollection, assertStore } from './core.mjs';

const projections = {
  products: ['id', 'code', 'name', 'size', 'unit', 'secondaryUnit', 'ratio', 'price', 'minimum', 'supplier', 'active', 'deleted', 'archivedFromLists', 'lots'],
  orders: ['id', 'customerName', 'customerId', 'customerPhone', 'customerAddress', 'at', 'soldAt', 'status', 'subtotal', 'discount', 'ship', 'total', 'payments'],
  customers: ['id', 'name', 'phone', 'address', 'active'],
  accounts: ['displayName', 'role', 'active', 'mustChangePassword'],
};
export function systemAuthenticator(auth, allowed) {
  return async token => {
    try {
      const decoded = await auth.verifyIdToken(token, true);
      if (!allowed.has(decoded.uid) || (await auth.getUser(decoded.uid)).disabled) throw new Error('Denied');
      return { uid: decoded.uid, authTime: decoded.auth_time ?? 0 };
    } catch { throw new ApiError(403, 'ACCESS_DENIED', 'Phiên không hợp lệ hoặc chưa được cấp quyền hệ thống.'); }
  };
}
export async function liveAdapter(env = process.env) {
  if (env.FIRESTORE_EMULATOR_HOST || env.FIREBASE_AUTH_EMULATOR_HOST) throw new Error('Live server refuses emulator overrides. Use isolated test adapters.');
  const allowed = new Set((env.SUPER_ADMIN_UIDS ?? '').split(',').map(uid => uid.trim()).filter(Boolean));
  if (!allowed.size) throw new Error('Set SUPER_ADMIN_UIDS on the trusted server. Owner/Sales roles do not grant system access.');
  const require = createRequire(new URL('../tools/vlxd_backup_safe/package.json', import.meta.url));
  const admin = require('firebase-admin'); // Reuse the installed, locked backup-tool dependency.
  const app = admin.initializeApp({ projectId: 'vlxd-bay-hai', credential: admin.credential.applicationDefault() }, 'vlxd-super-admin-read-only');
  const db = admin.firestore(app), auth = admin.auth(app);
  const collectionRef = (store, collection) => {
    assertStore(store); assertCollection(collection);
    return db.collection(collection === 'accounts' ? store === 'bay-hai' ? 'users' : `stores/${store}/members` : `stores/${store}/${collection}`);
  };
  const meta = async store => {
    const snapshot = await db.doc(`stores/${assertStore(store)}/meta/state`).get();
    return { revision: snapshot.data()?.revision ?? 0, generation: snapshot.data()?.generation ?? null };
  };
  return {
    project: 'vlxd-bay-hai', publicReadOnly: true,
    authenticate: systemAuthenticator(auth, allowed),
    meta,
    async list(store, collection, { limit, after }) {
      const before = await meta(store);
      let query = collectionRef(store, collection).orderBy(admin.firestore.FieldPath.documentId()).limit(limit + 1);
      const fields = projections[collection];
      if (fields) query = query.select(...(collection === 'accounts' ? fields : fields.map(field => `value.${field}`)), 'revision');
      if (after) query = query.startAfter(after);
      const snapshot = await query.get();
      if (JSON.stringify(before) !== JSON.stringify(await meta(store))) throw new ApiError(409, 'STALE_READ', 'Dữ liệu vừa thay đổi. Tải lại trang.');
      return { meta: before, rows: snapshot.docs.slice(0, limit).map(doc => ({ id: doc.id, revision: doc.data().revision ?? null, value: collection === 'accounts' ? { id: doc.id, ...doc.data() } : doc.data().value })), next: snapshot.size > limit ? snapshot.docs[limit - 1].id : null };
    },
    async detail(store, collection, id) {
      const reference = collectionRef(store, collection).doc(id);
      const snapshot = collection === 'accounts' ? await db.getAll(reference, { fieldMask: projections.accounts }).then(rows => rows[0]) : await reference.get();
      if (!snapshot.exists) throw new ApiError(404, 'NOT_FOUND', 'Không tìm thấy dữ liệu.');
      return { id, revision: snapshot.data().revision ?? null, value: collection === 'accounts' ? { id, ...snapshot.data() } : snapshot.data().value };
    },
    async overview(store) {
      const before = await meta(store);
      const counts = {};
      for (const collection of ['products', 'orders', 'customers', 'deliveries', 'stockMoves']) counts[collection] = (await collectionRef(store, collection).count().get()).data().count;
      if (JSON.stringify(before) !== JSON.stringify(await meta(store))) throw new ApiError(409, 'STALE_READ', 'Dữ liệu vừa thay đổi. Tải lại tổng quan.');
      return { meta: before, counts, financials: null, telemetry: null, backup: null };
    },
    async copyInputs(source, target, ids) {
      const revisions = { source: await meta(source), target: await meta(target) };
      const sourceRows = [], targetRows = [], known = new Set();
      let bytes = 0;
      for (const id of ids) {
        const row = await this.detail(source, 'products', id);
        if (!/^[A-Za-z0-9_-]{1,40}$/.test(row.value?.code ?? '')) throw new ApiError(422, 'INVALID_SKU', 'SKU nguồn không hợp lệ; cần xử lý thủ công.');
        sourceRows.push(row);
        bytes += Buffer.byteLength(JSON.stringify(row));
        const matches = await collectionRef(target, 'products').where('value.code', '==', row.value.code).limit(3).get();
        const collision = await collectionRef(target, 'products').doc(row.value.code).get();
        for (const doc of [...matches.docs, ...(collision.exists ? [collision] : [])]) if (!known.has(doc.id)) {
          const targetRow = { id: doc.id, revision: doc.data().revision, value: doc.data().value };
          bytes += Buffer.byteLength(JSON.stringify(targetRow));
          known.add(doc.id); targetRows.push(targetRow);
        }
        if (bytes > 4 * 1024 * 1024) throw new ApiError(413, 'PREVIEW_TOO_LARGE', 'Dữ liệu/ảnh xem trước vượt 4 MiB. Chọn ít sản phẩm hơn.');
      }
      if (JSON.stringify(revisions) !== JSON.stringify({ source: await meta(source), target: await meta(target) })) throw new ApiError(409, 'STALE_READ', 'Một cửa hàng vừa thay đổi. Chạy lại xem trước.');
      return { sourceRows, targetRows, revisions };
    },
  };
}
