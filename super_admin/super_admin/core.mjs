import { createHash } from 'node:crypto';

export const STORES = Object.freeze({ 'bay-hai': 'Bảy Hải', 'hai-soc': 'Hai Sóc' });
export const COLLECTIONS = Object.freeze({ products: 'Hàng hóa và đơn vị', orders: 'Hóa đơn và giao dịch', customers: 'Khách hàng', deliveries: 'Giao hàng', stockMoves: 'Nhập xuất kho', payroll: 'Lương nhân viên', audit: 'Nhật ký nghiệp vụ', notifications: 'Thông báo', requests: 'Giao dịch đồng bộ', businessEntries: 'Chứng từ quản trị' });
export const COPY_FIELDS = Object.freeze(['code', 'name', 'size', 'images', 'unit', 'secondaryUnit', 'ratio', 'price', 'supplier', 'minimum', 'note']);
export class ApiError extends Error {
  constructor(status, code, message) { super(message); this.status = status; this.code = code; }
}
export function assertStore(store) {
  if (!Object.hasOwn(STORES, store)) throw new ApiError(400, 'INVALID_STORE', 'Cửa hàng không hợp lệ.');
  return store;
}
export function assertCollection(collection) {
  if (!Object.hasOwn(COLLECTIONS, collection) && collection !== 'accounts') throw new ApiError(400, 'INVALID_COLLECTION', 'Loại dữ liệu không được phép.');
  return collection;
}
export function assertId(id) {
  if (typeof id !== 'string' || !id || id.length > 128 || /[\/\\\u0000-\u001f]/u.test(id) || id === '.' || id === '..') throw new ApiError(400, 'INVALID_ID', 'Mã dữ liệu không hợp lệ.');
  return id;
}
export function pageOptions(search) {
  const limit = Number(search.get('limit') ?? 25);
  if (!Number.isInteger(limit) || limit < 1 || limit > 100) throw new ApiError(400, 'INVALID_LIMIT', 'Mỗi trang từ 1 đến 100 dòng.');
  const after = search.get('after');
  if (after !== null) assertId(after);
  return { limit, after };
}
export function inventory(product) {
  if (!Array.isArray(product.lots)) return null;
  let stock = 0, reserved = 0;
  for (const lot of product.lots) {
    if (!lot || typeof lot!=='object' || !Number.isSafeInteger(lot.area) || !Number.isSafeInteger(lot.reserved) || lot.reserved < 0) return null;
    stock += lot.area; reserved += lot.reserved;
    if (!Number.isSafeInteger(stock) || !Number.isSafeInteger(reserved)) return null;
  }
  const available = stock - reserved;
  if (!Number.isSafeInteger(available)) return null;
  return { stock, reserved, available, status: stock < 0 ? 'Tồn âm' : stock === 0 ? 'Hết tồn' : available < 0 ? 'Giữ vượt tồn' : available === 0 ? 'Đã giữ hết' : product.minimum > 0 && available <= product.minimum ? 'Sắp hết khả dụng' : 'Còn hàng' };
}
export function inspectRows(collection, rows) {
  const issues = [];
  const add = (id, message) => issues.push({ id, message });
  const sku = new Map();
  for (const row of rows) {
    const value = row.value;
    if (!value || value.id !== row.id) { add(row.id, 'ID trong dữ liệu không khớp document.'); continue; }
    if (collection === 'products') {
      const inv = inventory(value);
      if (!inv) add(row.id, 'Thiếu hoặc sai số lượng lô; không thể kết luận tồn kho.');
      else if (inv.stock < 0 || inv.available < 0) add(row.id, inv.status);
      if (sku.has(value.code)) add(row.id, `Trùng SKU với ${sku.get(value.code)} trong trang đang xem.`);
      sku.set(value.code, row.id);
    }
    if (collection === 'orders') {
      if (!['total', 'subtotal', 'ship'].every(key => Number.isSafeInteger(value[key]) && value[key] >= 0) || !Number.isSafeInteger(value.discount ?? 0) || (value.discount ?? 0) < 0) { add(row.id, 'Tiền không phải số nguyên VND hợp lệ.'); continue; }
      if (BigInt(value.total) !== BigInt(value.subtotal) + BigInt(value.ship)) add(row.id, 'Tổng thanh toán không khớp tiền hàng sau giảm giá + phí giao.');
      if (Array.isArray(value.lines) && value.lines.every(line => line && Number.isSafeInteger(line.amount))) {
        const goods = value.lines.reduce((sum, line) => sum + BigInt(line.amount), 0n);
        if (goods !== BigInt(value.subtotal) + BigInt(value.discount ?? 0)) add(row.id, 'Tổng dòng hàng không khớp tiền hàng trước giảm giá.');
      }
      if (!Array.isArray(value.lines) || value.lines.some(line=>!line||typeof line!=='object')) add(row.id,'Dòng hàng thiếu hoặc không hợp lệ.');
      if (Array.isArray(value.payments)) {
        if (value.payments.some(payment => !payment || typeof payment!=='object' || !Number.isSafeInteger(payment.amount) || payment.amount < 0)) add(row.id, 'Khoản thu không hợp lệ.');
        else if (value.payments.filter(payment => !payment.voided).reduce((sum, payment) => sum + BigInt(payment.amount), 0n) > BigInt(value.total)) add(row.id, 'Tổng khoản thu hiệu lực vượt giá trị đơn.');
      }
    }
  }
  return { scope: 'Chỉ các dòng đã tải; không phải đối soát toàn kho hoặc Outbox trên thiết bị.', issues };
}
function canonicalUnit(product) {
  const raw = String(product.unit || product.size || '').trim().toLowerCase().replaceAll(' ', '');
  return ['m3', 'm^3', 'm³'].includes(raw) ? 'm³' : ['m2', 'm^2', 'm²'].includes(raw) ? 'm²' : product.unit?.trim() || 'm²';
}
function conversion(product) {
  const base = canonicalUnit(product);
  return [base, product.ratio > 0 ? String(product.secondaryUnit || (base === 'm³' ? '' : 'thùng')) : '', product.ratio ?? 0];
}
function validCatalog(value) {
  return typeof value.id === 'string' && typeof value.code === 'string' && /^[A-Za-z0-9_-]{1,40}$/.test(value.code) && typeof value.name === 'string' && value.name.trim().length > 0 && Number.isSafeInteger(value.price) && value.price > 0 && Number.isSafeInteger(value.ratio) && value.ratio >= 0 && Number.isSafeInteger(value.minimum) && value.minimum >= 0 && Array.isArray(value.images) && value.images.length <= 11 && value.images.every(image => typeof image === 'string') && ['size', 'supplier', 'unit', 'secondaryUnit', 'note'].every(key => value[key] === undefined || typeof value[key] === 'string') && (value.unit?.trim().length ?? 0) <= 40 && (value.secondaryUnit?.trim().length ?? 0) <= 40;
}
export function planCatalogCopy({ source, target, fields, strategy = 'skip', sourceRows, targetRows, revisions }) {
  assertStore(source); assertStore(target);
  if (source === target) throw new ApiError(400, 'SAME_STORE', 'Chọn hai cửa hàng khác nhau.');
  if (!Array.isArray(fields) || !fields.length || new Set(fields).size !== fields.length || fields.some(field => !COPY_FIELDS.includes(field))) throw new ApiError(400, 'INVALID_FIELDS', 'Chỉ sao chép các trường danh mục cho phép.');
  if (!['skip', 'update'].includes(strategy)) throw new ApiError(400, 'INVALID_STRATEGY', 'Chọn bỏ qua hoặc cập nhật các trường đã chọn.');
  const rows = [], seen = new Set();
  for (const row of sourceRows) {
    const value = row.value;
    const conflicts = targetRows.filter(item => item.value?.code === value?.code);
    const existing = conflicts[0];
    if (!value || value.id !== row.id || typeof value.code !== 'string' || !/^[A-Za-z0-9_-]{1,40}$/.test(value.code) || seen.has(value.code) || conflicts.length > 1) { rows.push({ sourceId: row.id, status: 'conflict', reason: 'Sai ID hoặc trùng SKU. Cần đối chiếu thủ công.' }); continue; }
    seen.add(value.code);
    if (value.deleted || value.archivedFromLists) { rows.push({ sourceId: row.id, status: 'conflict', reason: 'Nguồn đã xóa mềm/ẩn; không tự khôi phục sang cửa hàng khác.' }); continue; }
    if (existing && strategy === 'skip') { rows.push({ sourceId: row.id, targetId: existing.id, status: 'skip', reason: 'SKU đã tồn tại.' }); continue; }
    if (existing && (existing.value.deleted || existing.value.archivedFromLists)) { rows.push({ sourceId: row.id, targetId: existing.id, status: 'conflict', reason: 'SKU đích đã xóa hoặc ẩn. Khôi phục/đối chiếu thủ công trước khi cập nhật.' }); continue; }
    if (fields.some(field => ['price', 'ratio', 'minimum'].includes(field) && !Number.isSafeInteger(value[field]))) { rows.push({ sourceId: row.id, status: 'conflict', reason: 'Nguồn thiếu hoặc sai giá/quy đổi/ngưỡng; không tự đoán giá trị.' }); continue; }
    const patch = Object.fromEntries(fields.filter(field => Object.hasOwn(value, field)).map(field => [field, structuredClone(value[field])]));
    // An absent optional source field clears that selected catalog field only.
    for (const field of fields) if (!Object.hasOwn(value, field)) patch[field] = ['images'].includes(field) ? [] : ['ratio', 'minimum'].includes(field) ? 0 : '';
    const after = existing ? { ...structuredClone(existing.value), ...patch } : { id: value.code, code: value.code, name: '', size: '', supplier: '', unit: '', secondaryUnit: '', price: 0, ratio: 0, minimum: 0, active: value.active === true, images: [], ...patch, lots: [] };
    const collision = targetRows.find(item => item.id === after.id && item.id !== existing?.id);
    if (!validCatalog(after) || collision || (existing && existing.value.id !== existing.id)) { rows.push({ sourceId: row.id, status: 'conflict', reason: 'Thiếu trường bắt buộc, sai dữ liệu hoặc ID đích đã dùng.' }); continue; }
    if (existing && JSON.stringify(conversion(existing.value)) !== JSON.stringify(conversion(after))) { rows.push({ sourceId: row.id, targetId: existing.id, status: 'conflict', reason: 'Khác đơn vị/quy đổi: không tự ghi đè sản phẩm đích.' }); continue; }
    rows.push({ sourceId: row.id, targetId: after.id, status: existing ? 'update' : 'create', before: existing ? structuredClone(existing.value) : null, after, patch: existing ? patch : after });
  }
  const plan = { source, target, strategy, fields, revisions, rows, executable: false, warnings: ['Chỉ xem trước; chưa ghi dữ liệu, chưa tạo backup.', 'Outbox trên thiết bị offline chưa thể kiểm chứng từ website.', 'Muốn áp dụng phải có backup, kiểm tra lại revision/generation, checkpoint và idempotency phía server.'] };
  return { ...plan, digest: createHash('sha256').update(JSON.stringify(plan)).digest('hex') };
}
