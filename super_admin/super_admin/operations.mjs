import {validReason} from './public/unit-edit.js';
import { transferInputs, verifyTransferResult, catalogImportCommands, relatedProduct, supplierGroups, supplierCommands } from './workflows.mjs';
import { randomUUID } from 'node:crypto';
import { ApiError, COPY_FIELDS, assertId, assertStore, inspectRows, planCatalogCopy } from './core.mjs';
import { FINAL_COMMANDS, isFinalCommand, calculateFinal, finalWarnings } from './full-control-final.mjs';
import { domainCommand } from './bridge.mjs';
import {isProductionWriter} from './privileged-rest.mjs';
import { DATA_COLLECTIONS, changesBetween, clone, hash, sameMeta, advanceMeta, verifyBackup, assertFreshPlan, validateData as validRows, validateMeta } from './state.mjs';

export const COMMANDS = Object.freeze({
  ...FINAL_COMMANDS,
  'business.expense':'Ghi chi phí', 'business.expenseReverse':'Hoàn chi phí', 'business.salaryPay':'Chi lương', 'business.salaryAdjust':'Điều chỉnh lương', 'business.supplierBill':'Ghi công nợ NCC', 'business.supplierPay':'Trả nợ NCC', 'business.fundOpen':'Thiết lập số dư', 'business.fundClose':'Kiểm tra số dư thực tế', 'business.dueDate':'Hạn thanh toán', 'business.stockCount':'Kiểm kê / hao hụt', 'business.partialReturn':'Trả một phần (chưa nghiệm thu)',
  'business.fundTransfer': 'Chuyển quỹ',
  'business.otherIncome': 'Thu khác',
  'business.otherExpense': 'Chi khác',
  'business.capitalIn': 'Góp vốn',
  'business.capitalOut': 'Rút vốn',
  'business.supplierDueDate': 'Ngày đến hạn nhà cung cấp',
  'business.supplierProfile': 'Lưu hồ sơ nhà cung cấp',
  'business.supplierLink': 'Liên kết nhà cung cấp với phiếu nhập',
  'business.supplierReturn': 'Trả hàng nhà cung cấp',
  'business.financeReverse': 'Hủy giao dịch quỹ',
  'business.productGroup': 'Đổi nhóm hàng hóa',
  'business.quoteSave': 'Lưu báo giá',
  'business.quoteRestore': 'Khôi phục báo giá đã xóa',
  'product.save': 'Tạo/sửa hàng hóa', 'product.archive': 'Ngừng bán', 'product.hide': 'Ẩn hàng ngừng bán hết tồn',
  'product.delete': 'Xóa hàng (giữ lịch sử đồng bộ)', 'product.restore': 'Khôi phục hàng', 'product.purge': 'Xóa vĩnh viễn hàng chưa sử dụng',
  'product.correctUnit': 'Đính chính đơn vị có chứng từ', 'stock.receive': 'Nhập lô hàng', 'lot.correct': 'Điều chỉnh tồn/nhập/giá vốn lô', 'lot.void':'Hủy lô nhập nhầm', 'lot.receiptCorrect':'Đính chính lượng phiếu nhập', 'lot.historicalCost':'Đính chính giá vốn lịch sử',
  'order.create':'Tạo hóa đơn mới', 'order.amend': 'Sửa hóa đơn gốc và tính lại kho, tiền', 'order.metadata': 'Sửa thông tin hóa đơn', 'order.replace': 'Sửa dòng hàng và tính lại kho, tiền', 'order.delete': 'Xóa hóa đơn (bù kho, giữ lịch sử tiền)', 'order.cancel': 'Hủy/trả đơn', 'order.fulfil': 'Xuất đơn giữ',
  'payment.correct': 'Sửa/hủy khoản thu sai', 'payment.receive': 'Thu công nợ', 'debt.adjust': 'Điều chỉnh sổ nợ',
  'customer.save': 'Tạo/sửa khách hàng', 'customer.archive': 'Ngừng dùng khách', 'customer.delete': 'Xóa khách khỏi danh sách', 'customer.restore': 'Khôi phục khách', 'customer.purge': 'Xóa khách chưa có chứng từ',
  'delivery.save': 'Tạo/sửa giao hàng', 'delivery.finish': 'Hoàn tất giao hàng', 'delivery.cancel': 'Hủy giao hàng', 'delivery.delete': 'Xóa chuyến (hủy và giữ lịch sử)', 'delivery.reopen': 'Mở lại chuyến giao',
  'payroll.correct': 'Sửa lương/ứng', 'payroll.save':'Tạo/sửa bảng lương', 'payroll.void':'Hủy bảng lương nhập nhầm', 'json.patch': 'Sửa dữ liệu nâng cao', 'doctor.reservations': 'Đối soát và sửa lượng giữ theo đơn',
});
const retirementCommands = {
  products: 'internal.retireNewProduct',
  customers: 'internal.retireNewCustomer',
  deliveries: 'delivery.cancel',
  payroll: 'internal.retireNewPayroll',
};
function reverseRow(row, reason) {
  if (row.before !== null) return { type: 'internal.restoreRow', id: row.id, args: { collection: row.collection, value: row.before }, reason };
  const type = retirementCommands[row.collection];
  if (!type) throw new ApiError(409, 'UNDO_COMMAND', 'Cần lập chứng từ bù cho bản ghi này.');
  return { type, id: row.id, args: {}, reason };
}
const missing = (value, message) => { if (!value) throw new ApiError(404, 'NOT_FOUND', message); return value; };
// Apply only fields the domain actually changed. Unknown historical fields and
// absent optional fields must not be erased by model serialization defaults.
function domainDelta(raw, before, after) {
  if (hash(before ?? null) === hash(after ?? null)) return clone(raw);
  if (Array.isArray(before) && Array.isArray(after) && [...before, ...after].every(row => row && typeof row.id === 'string')) {
    return after.map(row => { const old = before.find(value => value.id === row.id); return old ? domainDelta(raw?.find(value => value.id === row.id), old, row) : clone(row); });
  }
  if (before && after && !Array.isArray(before) && !Array.isArray(after) && typeof before === 'object' && typeof after === 'object') {
    const result = clone(raw ?? {});
    for (const key of new Set([...Object.keys(before), ...Object.keys(after)])) {
      if (!Object.hasOwn(after, key)) delete result[key];
      else if (!Object.hasOwn(before, key)) result[key] = clone(after[key]);
      else if (hash(before[key]) !== hash(after[key])) result[key] = domainDelta(raw?.[key], before[key], after[key]);
    }
    return result;
  }
  return clone(after);
}
function validateRestoreRelations(data) {
  const customers = new Set(data.customers.map(row => row.id)), orders = new Set(data.orders.map(row => row.id)), requests = new Map(data.requests.map(row => [row.id, row.orderId]));
  for (const order of data.orders) {
    if (order.customerId && !customers.has(order.customerId)) throw new ApiError(422, 'RESTORE_DEPENDENCY', `Đơn ${order.id} thiếu hồ sơ khách gốc; phục hồi khách trước hoặc dùng backup đầy đủ.`);
    if (order.requestId && requests.get(order.requestId) !== order.id) throw new ApiError(422, 'RESTORE_DEPENDENCY', `Đơn ${order.id} thiếu hoặc sai request index gốc; không tự tạo mã mới.`);
  }
  for (const delivery of data.deliveries) if (!orders.has(delivery.orderId)) throw new ApiError(422, 'RESTORE_DEPENDENCY', `Chuyến ${delivery.id} thiếu hóa đơn gốc; phục hồi hóa đơn trước.`);
  const ledger=new Map(data.businessEntries.map(row=>[row.id,row]));
  const stock=new Set(data.stockMoves.map(row=>row.id));
  const supplierIds=new Set(data.businessEntries.filter(row=>row.kind==='supplierProfile').map(row=>row.ref));
  for(const row of data.businessEntries){
    if((['supplierPay','supplierReturn','supplierLink','supplierDueDate'].includes(row.kind)&&ledger.get(row.ref)?.kind!=='supplierBill')||
       (row.kind==='supplierReturn'&&(!stock.has(row.details?.receiptId)||!stock.has(row.id)))||
       (row.kind==='supplierProfile'&&row.details?.previousEventId&&ledger.get(row.details.previousEventId)?.ref!==row.ref)||
       (row.supplierId&&!supplierIds.has(row.supplierId))||
       (row.kind==='productGroup'&&!data.products.some(product=>product.id===row.ref))||
       (row.kind==='financeReverse'&&!['fundTransfer','otherIncome','otherExpense','capitalIn','capitalOut'].includes(ledger.get(row.ref)?.kind))||
       (row.kind==='quoteRevision'&&ledger.get(row.ref)?.kind!=='quote')){
      throw new ApiError(422,'RESTORE_DEPENDENCY','Bản sao thiếu chứng từ liên quan. Phục hồi đầy đủ cùng nguồn trước khi tiếp tục.');
    }
  }
}
function requestIndexes(before, after, restoring = false) {
  after.requests = clone(before.requests ?? []);
  for (const order of after.orders) {
    if (before.orders.some(row => row.id === order.id)) continue;
    const requestId = assertId(order.requestId);
    const prior = after.requests.find(row => row.id === requestId);
    if (prior) { if (restoring && prior.orderId === order.id) continue; throw new ApiError(409, 'RETIRED_REQUEST', 'Request ID đã dùng; không tạo lại giao dịch.'); }
    after.requests.push({ id: requestId, orderId: order.id });
  }
}

export class Operations {
  constructor(backend, { calculate = domainCommand } = {}) { this.backend = backend; this.calculate = calculate; }
  assertWritable() { if (!this.backend?.writable || (!this.backend.isolated && !isProductionWriter(this.backend))) throw new ApiError(403, 'PRODUCTION_WRITE_DISABLED', 'Chỉ DEMO/Emulator cô lập được ghi. Production vẫn chỉ đọc.'); }
  async preview({ store, commands, reason, selectionMeta }, actor, internal = false, context = {}) {
    this.assertWritable(); assertStore(store);
    if (!Array.isArray(commands) || !commands.length || commands.length > (internal ? 180 : 25)) throw new ApiError(400, 'COMMAND_LIMIT', 'Một kế hoạch từ 1 đến 25 command.');
    if (!internal && commands.length > 1) {
      const type=commands[0]?.type;
      const allowed=['product.save','product.archive','product.delete','product.purge','product.restore','business.productGroup'];
      const ids=new Set(commands.map(command=>command?.id));
      const targets=new Set(commands.map(command=>type==='business.productGroup'?command?.args?.ref:command?.id));
      if(!allowed.includes(type)||commands.some(command=>command?.type!==type)||ids.size!==commands.length||targets.size!==commands.length){
        throw new ApiError(400,'COMMAND_BATCH','Chỉ được xử lý một nhóm hàng khác nhau theo cùng một loại thao tác được hỗ trợ.');
      }
    }
    for (const command of commands) {
      assertId(command.id);
      if ((!internal && !Object.hasOwn(COMMANDS, command.type)) || typeof command.args !== 'object' || Array.isArray(command.args) || !command.args) throw new ApiError(400, 'INVALID_COMMAND', 'Command không được phép.');
      command.reason = command.reason ?? reason;
      if (!validReason(command.reason)) throw new ApiError(400, 'REASON', 'Lý do ít nhất 4 từ, tối đa 1.000 ký tự.');
    }
    const snapshots = await this.backend.snapshots(context.expectedSource ? [store, context.source] : [store]);
    for (const snapshot of Object.values(snapshots)) validateMeta(snapshot.meta);
    if(selectionMeta!==undefined){validateMeta(selectionMeta);if(!sameMeta(snapshots[store].meta,selectionMeta))throw new ApiError(409,'STALE_SELECTION','Danh sách vừa thay đổi. Tải lại và chọn hàng một lần nữa.');}
    const before = snapshots[store].data; validRows(before);
    if(context.expectedDataHash && hash(before)!==context.expectedDataHash)throw new ApiError(409,"UNDO_ROW_CONFLICT","Dữ liệu thay đổi trong lúc chuẩn bị hoàn tác.");
    if(context.expectedProductsHash && hash(before.products)!==context.expectedProductsHash)throw new ApiError(409,"STALE_IMPORT","Danh mục vừa thay đổi. Hãy xem trước lại.");
    const id = context.operationId ?? randomUUID();
    const calculated = commands.some(c=>isFinalCommand(c.type)) ? await calculateFinal(before, commands, actor.uid, id, this.calculate) : await this.calculate(before, commands, actor.uid, id);
    const after = domainDelta(before, calculated.normalizedBefore ?? before, calculated.data); requestIndexes(before, after, internal && commands.every(c=>c.type==='internal.restoreRow')); validRows(after);
    // A restored entity may be absent from the current model baseline (purge
    // undo). Keep its full verified preimage, including unknown legacy fields.
    if (internal) for (const command of commands.filter(row => row.type === 'internal.restoreRow' && row.args.value !== null)) {
      const rows = after[command.args.collection], index = rows.findIndex(row => row.id === command.id);
      if (index >= 0) rows[index] = clone(command.args.value);
    }
    validRows(after);
    const expected = Object.fromEntries(Object.entries(snapshots).map(([key, value]) => [key, value.meta]));
    if (context.expectedTarget && !sameMeta(expected[store], context.expectedTarget)) throw new ApiError(409, 'TARGET_CHANGED', 'Đích thay đổi giữa hai bước job.');
    if (context.expectedSource && !sameMeta(expected[context.source], context.expectedSource)) throw new ApiError(409, 'SOURCE_CHANGED', 'Nguồn copy đã thay đổi; cần xem lại job.');
    const changes = changesBetween(before, after, store);
    if (changes.length > 180) throw new ApiError(413, 'WRITE_LIMIT', 'Kế hoạch quá lớn; chia nhỏ để commit atomic.');
    if (context.job) {
      const target = context.job.value.target;
      context.job.value.targetMeta = advanceMeta(expected[target], changes.some(change => change.store === target));
    }
    const value = {
      id, actor: actor.uid, at: new Date().toISOString(), commands, expected, changes,
      summary: `${commands.map(command => COMMANDS[command.type] ?? command.type).join(' · ')} — ${commands[0].reason}`,
      result: calculated.result, beforeBooks: calculated.beforeBooks, afterBooks: calculated.afterBooks,
      previousHash: await this.backend.headHash(),
      jobId: context.job?.id ?? null, job: context.job ?? null,
      warnings: [...commands.flatMap(c=>finalWarnings(c.type)),this.backend.isolated?'Chỉ ghi sandbox; không thao tác Firebase thật.':'Dữ liệu kinh doanh thật; đối chiếu trước khi lưu.', 'Không thể khẳng định Outbox của thiết bị offline đã trống.', 'Sao lưu before/after được giữ cùng kế hoạch; không xóa nhật ký để khớp số.'],
    };
    value.digest = hash(value);
    await this.backend.put('plans', id, value);
    return value;
  }
  async previewTransfer(input, actor) {
    this.assertWritable(); const source=assertStore(input.source),target=assertStore(input.target);
    if(source===target) throw new ApiError(400,'SAME_STORE','Chọn hai cửa hàng khác nhau.');
    const snapshots=await this.backend.snapshots([source,target]);
    for(const snap of Object.values(snapshots)){validateMeta(snap.meta);validRows(snap.data);}
    const id=randomUUID(), transfer=transferInputs(snapshots,input,id), changes=[];
    for(const store of [source,target]){
      const before=snapshots[store].data;
      const calculated=await this.calculate(before,transfer.commands[store],actor.uid,`${id}-${store}`);
      const after=domainDelta(before,calculated.normalizedBefore??before,calculated.data);
      requestIndexes(before,after);validRows(after);verifyTransferResult(before,after,transfer,store);
      changes.push(...changesBetween(before,after,store));
    }
    if(changes.length>180)throw new ApiError(413,'WRITE_LIMIT','Phiếu chuyển quá lớn.');
    const plan={id,actor:actor.uid,at:new Date().toISOString(),commands:[],expected:Object.fromEntries(Object.entries(snapshots).map(([k,v])=>[k,v.meta])),changes,summary:`Chuyển kho ${transfer.code} — ${transfer.reason}`,transfer,previousHash:await this.backend.headHash(),warnings:['Chuyển kho: giảm kho nguồn, tăng kho đích cùng lúc. Không tạo đơn bán hay công nợ.','Để chuyển lại, tạo phiếu chuyển ngược từ lô nhận còn khả dụng.']};
    plan.digest=hash(plan);await this.backend.put('plans',id,plan);return plan;
  }
  async previewImport({store,rows,mode,reason},actor){
    this.assertWritable();assertStore(store);const snapshot=(await this.backend.snapshots([store]))[store];validateMeta(snapshot.meta);validRows(snapshot.data);
    const commands=catalogImportCommands(snapshot.data,rows,mode,reason,randomUUID);
    return this.preview({store,commands},actor,false,{expectedTarget:snapshot.meta,expectedProductsHash:hash(snapshot.data.products)});
  }
  async suppliers(store){
    this.assertWritable();assertStore(store);
    const snapshot=(await this.backend.snapshots([store]))[store];validateMeta(snapshot.meta);validRows(snapshot.data);
    return {meta:snapshot.meta,groups:supplierGroups(snapshot.data)};
  }
  async previewSupplier({store,from,to,ids,reason,selectionMeta},actor){
    this.assertWritable();assertStore(store);validateMeta(selectionMeta);
    const snapshot=(await this.backend.snapshots([store]))[store];validateMeta(snapshot.meta);validRows(snapshot.data);
    if(!sameMeta(snapshot.meta,selectionMeta))throw new ApiError(409,'STALE_SELECTION','Danh sách vừa thay đổi. Tải lại trước khi sửa.');
    const commands=supplierCommands(snapshot.data,{from,to,ids,reason});
    return this.preview({store,commands,selectionMeta},actor,false,{expectedTarget:snapshot.meta,expectedProductsHash:hash(snapshot.data.products)});
  }
  async related(store,id){this.assertWritable();const snapshot=(await this.backend.snapshots([assertStore(store)]))[store];validRows(snapshot.data);return relatedProduct(snapshot.data,id);}
  async supplierReturnEstimate(store,billId,quantity,actor) {
    this.assertWritable();assertStore(store);assertId(billId);
    if(!Number.isSafeInteger(quantity)||quantity<=0||quantity>10000000000)throw new ApiError(400,'SUPPLIER_QUANTITY','Nhập số lượng hợp lệ.');
    const {data}=(await this.backend.snapshots([store]))[store];
    const {result}=await this.calculate(data,[{type:'internal.supplierReturnEstimate',id:billId,args:{quantity},reason:'Đối chiếu giá trị hàng trả'}],actor.uid,randomUUID());
    return result[0];
  }
  async apply(id, digest, actor) {
    this.assertWritable(); assertId(id);
    const plan = missing(await this.backend.get('plans', id), 'Không có kế hoạch.');
    const { digest: savedDigest, ...body } = plan;
    if (plan.actor !== actor.uid || digest !== savedDigest || hash(body) !== savedDigest) throw new ApiError(403, 'PLAN_MISMATCH', 'Người thực hiện hoặc digest không khớp kế hoạch.');
    const prior = await this.backend.get('operations', id);
    if (prior) return prior; // Lost ACK: do not rerun domain or duplicate a receipt.
    assertFreshPlan(plan);
    return this.backend.commit(plan, { job: plan.job });
  }
  async backup(stores, actor) {
    this.assertWritable();
    if (!Array.isArray(stores) || !stores.length || stores.length > 2) throw new ApiError(400, 'BACKUP_SCOPE', 'Chọn một hoặc hai cửa hàng.');
    stores.forEach(assertStore);
    const snapshots = await this.backend.snapshots(stores);
    for (const value of Object.values(snapshots)) validRows(value.data);
    const value = { id: randomUUID(), format: 'vlxd-superadmin-backup-1', at: new Date().toISOString(), actor: actor.uid, stores: snapshots, excludes: ['Firebase Auth/password/token', 'Outbox/SQLite trên thiết bị', 'Nội dung ảnh URL nằm ngoài Firestore'] };
    value.sha256 = hash(value); verifyBackup(value);
    await this.backend.put('backups', value.id, value); return value;
  }
  async importBackup(backup, actor) {
    this.assertWritable(); verifyBackup(backup);
    // Validate business invariants as well as checksum before accepting imports.
    for (const snapshot of Object.values(backup.stores)) { validateRestoreRelations(snapshot.data); await this.calculate(snapshot.data, [], actor.uid, randomUUID()); }
    const value = clone(backup); value.id = randomUUID(); value.importedBy = actor.uid;
    delete value.sha256; value.sha256 = hash(value);
    await this.backend.put('backups', value.id, value); return value;
  }
  async restore({ backupId, store, collection, ids, reason }, actor) {
    this.assertWritable(); assertStore(store);
    if (!validReason(reason)) throw new ApiError(400, 'REASON', 'Lý do phục hồi ít nhất 4 từ, tối đa 1.000 ký tự.');
    if (collection) {
      if (!DATA_COLLECTIONS.includes(collection) || ['audit', 'requests'].includes(collection) || !Array.isArray(ids) || !ids.length || ids.length > 180 || new Set(ids).size !== ids.length) throw new ApiError(400, 'RESTORE_SCOPE', 'Chọn collection nghiệp vụ và 1–180 ID khác nhau; không phục hồi audit/request trực tiếp.');
      ids.forEach(assertId);
    } else if (ids !== undefined) throw new ApiError(400, 'RESTORE_SCOPE', 'Phải chọn collection khi chỉ định ID; chưa chuyển sang phục hồi đầy đủ.');
    const backup = missing(await this.backend.get('backups', assertId(backupId)), 'Không có backup.'); verifyBackup(backup);
    const original = missing(backup.stores[store], 'Backup không chứa cửa hàng này.');
    const current = (await this.backend.snapshots([store]))[store];
    validateMeta(current.meta); validRows(current.data);
    const empty = DATA_COLLECTIONS.every(key => !current.data[key]?.length);
    if (!empty && !sameMeta(original.meta, current.meta)) throw new ApiError(409, 'RESTORE_CONFLICT', 'Đã có giao dịch sau backup. Dùng undo đúng operation hoặc giao dịch bù; không đè bản cũ.');
    const after = clone(current.data);
    if (collection) {
      for (const id of ids) {
        const row = missing(original.data[collection].find(row => row.id === assertId(id)), 'Không có ID trong backup.');
        const index = after[collection].findIndex(row => row.id === id);
        if (index < 0) after[collection].push(clone(row)); else after[collection][index] = clone(row);
        if (collection === 'orders' && row.requestId) {
          const source = backup.stores[store].data.requests.find(request => request.id === row.requestId && request.orderId === row.id);
          if (!source) throw new ApiError(422, 'RESTORE_DEPENDENCY', `Backup thiếu request index gốc của ${row.id}.`);
          const existing = after.requests.find(request => request.id === row.requestId);
          if (existing && existing.orderId !== row.id) throw new ApiError(409, 'REQUEST_CONFLICT', 'Request ID đã dành cho chứng từ khác; không gán lại.');
          if (!existing) after.requests.push(clone(source));
        }
      }
    } else {
      Object.assign(after, clone(original.data));
      // Never remove an existing audit/request identity during restoration.
      for (const key of ['audit', 'requests']) after[key] = [...new Map([...after[key], ...current.data[key]].map(row => [row.id, row])).values()];
    }
    validRows(after); validateRestoreRelations(after);
    await this.calculate(after, [], actor.uid, randomUUID());
    const plan = { id: randomUUID(), actor: actor.uid, at: new Date().toISOString(), commands: [], restoreBackupId: backupId, expected: { [store]: current.meta }, changes: changesBetween(current.data, after, store), summary: `Phục hồi backup ${backupId}: ${reason}`, warnings: ['Không phục hồi Firebase Auth hoặc Outbox.', 'Đã đối chiếu revision và kiểm tra domain.'] };
    if (plan.changes.length > 180) throw new ApiError(400, 'RESTORE_LIMIT', 'Tối đa 180 thay đổi mỗi lần phục hồi.');
    plan.previousHash = await this.backend.headHash();
    plan.digest = hash(plan); await this.backend.put('plans', plan.id, plan); return plan;
  }
  async undo(id, actor, reason) {
    this.assertWritable();if(!validReason(reason))throw new ApiError(400,'REASON','Nhập lý do ít nhất 4 từ.');
    const operation = missing(await this.backend.get('operations', assertId(id)), 'Không có operation.');
    if (operation.jobId) throw new ApiError(409, 'JOB_UNDO_ROUTE', 'Thao tác thuộc job sao chép. Dùng Hoàn tác chunk trong Job sao chép để giữ đúng checkpoint.');
    const plan = missing(await this.backend.get('plans', id), 'Không có backup operation.');
    if (plan.commands.some(command => ['order.refundIssue','order.refundVoid','payment.receive'].includes(command.type))) {
      throw new ApiError(409,'CASH_CONFIRMATION','Đối chiếu tiền thực tế rồi dùng chức năng đính chính khoản thu hoặc phiếu chi.');
    }
    const stores = Object.keys(operation.afterMeta), current = await this.backend.snapshots(stores);
    if (stores.some(store => !sameMeta(current[store].meta, operation.afterMeta[store]))) throw new ApiError(409, 'UNDO_CONFLICT', 'Có giao dịch mới; không hoàn tác mù quáng.');
    for (const row of plan.changes) {
      const actual = current[row.store]?.data[row.collection]?.find(value => value.id === row.id) ?? null;
      if (hash(actual) !== hash(row.after)) throw new ApiError(409, 'UNDO_ROW_CONFLICT', 'Dữ liệu đã đổi ngoài revision; không hoàn tác đè lên thay đổi đó.');
    }
    if (stores.length !== 1) throw new ApiError(409, 'UNDO_SCOPE', 'Hoàn tác nhiều cửa hàng cần giao dịch bù riêng.');
    const store = stores[0], commands = [];
    for (const command of [...plan.commands].reverse()) {
      const before = plan.changes.find(row => row.collection === 'orders' && row.id === command.id)?.before;
      if (['fundTransfer','otherIncome','otherExpense','capitalIn','capitalOut'].some(kind=>command.type==='business.'+kind)) {
        const entry=current[store].data.businessEntries.find(row=>row.id===command.id);
        if (!entry) throw new ApiError(409,'UNDO_CONFLICT','Không còn chứng từ quỹ để đối chiếu.');
        commands.push({type:'business.financeReverse',id:randomUUID(),args:{ref:entry.id,label:'Hủy '+entry.label,amount:entry.amount,method:entry.method,note:reason,date:new Date().toLocaleDateString('sv-SE',{timeZone:'Asia/Ho_Chi_Minh'})},reason});
      } else if (isFinalCommand(command.type)) {
        for (const row of plan.changes.filter(row => ['products','orders','deliveries','customers','payroll'].includes(row.collection))) commands.push(reverseRow(row, reason));
      } else if (['payment.correct','debt.adjust'].includes(command.type)) {
        for(const row of plan.changes.filter(row=>['orders','customers'].includes(row.collection))) commands.push(reverseRow(row, reason));
      } else if (command.type === 'order.create') {
        const newId=plan.result.find(row=>row.orderId)?.orderId;
        const created=current[store].data.orders.find(row=>row.id===newId);
        if(!created||created.payments.some(row=>!row.voided&&row.amount>0))throw new ApiError(409,'CASH_CONFIRMATION','Đơn đã thu tiền; cần hủy hoặc hoàn tiền theo thực tế.');
        commands.push({type:'order.cancel',id:newId,args:{cashReturned:false},reason});
      } else if (command.type === 'stock.receive') {
        commands.push({type:'lot.void',id:command.id,args:{lotId:command.args.lotId},reason});
      } else if (['order.amend','order.delete','lot.historicalCost','lot.receiptCorrect','lot.void'].includes(command.type)) {
        for (const row of plan.changes.filter(row => ['products','orders','deliveries','customers'].includes(row.collection))) {
          commands.push(reverseRow(row, reason));
        }
      } else if (command.type === 'order.replace') {
        commands.push({ type: 'internal.orderRestore', id: command.id, args: { original: before, replacementId: plan.result.find(row => row.replacementId)?.replacementId }, reason });
        for(const row of plan.changes.filter(row=>row.collection==='deliveries')) commands.push(reverseRow(row, reason));
      } else if (['order.amend', 'order.cancel', 'order.fulfil'].includes(command.type)) {
        if (before && before.payments.some(row => !row.voided && row.amount > 0) && command.type === 'order.cancel') throw new ApiError(409, 'CASH_CONFIRMATION', 'Đã xác nhận chi tiền thật; cần chứng từ thu/bù, không tự giả tiền quay lại.');
        commands.push({ type: 'internal.orderRestore', id: command.id, args: { original: before }, reason });
      } else if (['product.save', 'product.archive', 'product.hide', 'product.delete', 'product.restore', 'product.purge', 'lot.correct', 'product.correctUnit', 'customer.save', 'customer.archive', 'customer.delete', 'customer.restore', 'customer.purge', 'delivery.save', 'delivery.finish', 'delivery.cancel', 'delivery.delete', 'delivery.reopen', 'payroll.correct', 'payroll.save', 'payroll.void', 'order.metadata', 'json.patch'].includes(command.type)) {
        // Only restore entities touched by this command, never audit/stockMoves.
        const collection = command.type.startsWith('product.') || command.type === 'lot.correct' ? 'products' : command.type.startsWith('customer.') ? 'customers' : command.type.startsWith('delivery.') ? 'deliveries' : command.type.startsWith('order.') ? 'orders' : command.type === 'json.patch' ? command.args.collection : 'payroll';
        const row = plan.changes.find(row => row.collection === collection && row.id === command.id);
        if (row) commands.push(reverseRow(row, reason));
      } else throw new ApiError(409, 'UNDO_COMMAND', 'Dùng chứng từ bù hoặc phục hồi có kiểm tra cho command này.');
    }
    if (!commands.length) throw new ApiError(409, 'UNDO_EMPTY', 'Không có command hoàn tác an toàn.');
    return this.preview({ store, commands, selectionMeta:current[store].meta }, actor, true, {expectedTarget:current[store].meta,expectedDataHash:hash(current[store].data)});
  }
  async doctor(store, actor) {
    const snapshot = (await this.backend.snapshots([assertStore(store)]))[store];
    const issues = [];
    for (const collection of ['products', 'orders']) issues.push(...inspectRows(collection, snapshot.data[collection].map(value => ({ id: value.id, value }))).issues.map(issue => ({ collection, ...issue })));
    const products=new Map(snapshot.data.products.map(p=>[p.id,p]));const seenCodes=new Map();const held=new Map();
    for(const p of snapshot.data.products){if(typeof p.code==='string'){const code=p.code.trim().toLowerCase();if(seenCodes.has(code))issues.push({collection:'products',id:p.id,message:`Mã hàng ${p.code} bị trùng. Hãy kiểm tra danh mục.`});else seenCodes.set(code,p.id);}}
    for(const order of snapshot.data.orders){if(!Array.isArray(order.lines))continue;for(const line of order.lines){if(!line||typeof line!=='object'){issues.push({collection:'orders',id:order.id,message:'Dòng hàng không hợp lệ; cần đối chiếu chứng từ gốc.'});continue;}const p=products.get(line.productId);if(!p){issues.push({collection:'orders',id:order.id,message:'Hóa đơn tham chiếu hàng không tồn tại. Cần phục hồi hoặc kiểm tra chứng từ gốc.'});continue;}if(!Array.isArray(line.allocations)){issues.push({collection:'orders',id:order.id,message:'Hóa đơn thiếu thông tin lô đã bán; không tự đoán.'});continue;}for(const a of line.allocations){if(!a||typeof a!=='object'){issues.push({collection:'orders',id:order.id,message:'Phân bổ lô không hợp lệ; cần đối chiếu.'});continue;}if(!Array.isArray(p.lots)||!p.lots.some(l=>l&&l.id===a.lot))issues.push({collection:'orders',id:order.id,message:`Thiếu lô của hàng ${p.name??p.code}; cần đối chiếu bản sao gốc.`});if(order.status==='Giữ hàng'&&Number.isSafeInteger(a.area)){const key=JSON.stringify([p.id,a.lot]);held.set(key,(held.get(key)??0n)+BigInt(a.area));}}}}
    for(const p of snapshot.data.products)for(const lot of Array.isArray(p.lots)?p.lots:[]){if(lot&&Number.isSafeInteger(lot.reserved)&&BigInt(lot.reserved)!==(held.get(JSON.stringify([p.id,lot.id]))??0n))issues.push({collection:'products',id:p.id,message:'Số lượng đang giữ không khớp hóa đơn giữ hàng. Kiểm tra trước khi sửa.'});}
    for (const order of snapshot.data.orders) if (order.customerId && !snapshot.data.customers.some(row => row.id === order.customerId)) issues.push({ collection: 'orders', id: order.id, message: 'Không có hồ sơ khách được tham chiếu; không tự gán sang khách khác.' });
    for (const delivery of snapshot.data.deliveries) if (!snapshot.data.orders.some(row => row.id === delivery.orderId)) issues.push({ collection: 'deliveries', id: delivery.id, message: 'Không có đơn hàng được tham chiếu.' });
    for (const request of snapshot.data.requests) if (!snapshot.data.orders.some(row => row.id === request.orderId)) issues.push({ collection: 'requests', id: request.id, message: 'Request đã dùng nhưng thiếu chứng từ; giữ index chống retry trùng, cần đối chiếu backup.' });
    try { await this.calculate(snapshot.data, [], actor.uid, randomUUID()); }
    catch (error) { issues.push({ collection: 'domain', id: store, message: error instanceof ApiError ? error.message : 'Không chạy được bộ kiểm tra nghiệp vụ. Chưa thể xác nhận toàn bộ dữ liệu.' }); }
    const empty = ['products','orders','customers','deliveries','payroll','stockMoves','requests','businessEntries'].every(key=>!snapshot.data[key].length);
    return { meta: snapshot.meta, issues, empty, scope: 'Kiểm tra dữ liệu nghiệp vụ đã tải của cửa hàng; không bao gồm hàng đợi trên thiết bị offline.' };
  }
  async overview(store, actor) {
    const snapshot = (await this.backend.snapshots([assertStore(store)]))[store];
    const counts = Object.fromEntries(['products', 'orders', 'customers', 'deliveries', 'stockMoves'].map(key => [key, snapshot.data[key].length]));
    try {
      const result = await this.calculate(snapshot.data, [], actor.uid, randomUUID());
      return { meta: snapshot.meta, counts, financials: result.summary, books: result.afterBooks, telemetry: null, backup: null };
    } catch (error) {
      // Read-only counts remain useful after flutter clean or SDK failure;
      // never invent totals or enable writes when the domain is unavailable.
      if (!['DART_UNAVAILABLE', 'DOMAIN_FAILED', 'DOMAIN_TIMEOUT'].includes(error.code)) throw error;
      return { meta: snapshot.meta, counts, financials: null, financialsUnavailable: 'Chưa chạy được Dart domain. Kiểm tra SDK và flutter pub get trước khi sửa dữ liệu.', books: null, telemetry: null, backup: null };
    }
  }
  // The sandbox preview and job use exactly the same snapshot and selection.
  // A digest binds the reviewed fields, IDs, and both stores' metadata/rows.
  async #copySelection({ source, target, ids, scope = 'selected', fields, strategy = 'skip' }) {
    this.assertWritable(); assertStore(source); assertStore(target);
    if (source === target || !['selected', 'all'].includes(scope)) throw new ApiError(400, 'COPY_SCOPE', 'Chọn hai cửa hàng khác nhau và phạm vi hợp lệ.');
    if (scope === 'selected' && (!Array.isArray(ids) || !ids.length || ids.length > 2000 || new Set(ids).size !== ids.length)) throw new ApiError(400, 'COPY_SCOPE', 'Chọn từ 1 đến 2.000 sản phẩm khác nhau.');
    if (scope === 'selected') ids.forEach(assertId);
    if (scope === 'all' && ids !== undefined) throw new ApiError(400, 'COPY_SCOPE', 'Phạm vi toàn bộ không đi cùng danh sách ID.');
    if (!Array.isArray(fields) || !fields.length || new Set(fields).size !== fields.length || fields.some(field => !COPY_FIELDS.includes(field)) || !['skip','update'].includes(strategy)) throw new ApiError(400, 'INVALID_FIELDS', 'Chọn trường danh mục và cách xử lý SKU hợp lệ.');
    const snapshots = await this.backend.snapshots([source, target]);
    for (const value of Object.values(snapshots)) { validateMeta(value.meta); validRows(value.data); }
    const catalog = snapshots[source].data.products;
    if (scope === 'all') ids = catalog.filter(row => !row.deleted && !row.archivedFromLists).map(row => row.id).sort();
    if (!ids.length || ids.length > 2000) throw new ApiError(400, 'COPY_SCOPE', 'Danh mục rỗng hoặc vượt 2.000 sản phẩm; chọn phạm vi nhỏ hơn.');
    const revisions = { source: snapshots[source].meta, target: snapshots[target].meta };
    const dryRun = planCatalogCopy({ source, target, fields, strategy, sourceRows: ids.map(id => ({ id, value: missing(catalog.find(row => row.id === id), 'Không có SKU nguồn.') })), targetRows: snapshots[target].data.products.map(value => ({ id: value.id, value })), revisions });
    const digest = hash({ source, target, ids, fields, strategy, revisions, rows: dryRun.rows });
    return { ids, revisions, dryRun, digest, sourceInfo: new Map(catalog.map(row => [row.id,{code:row.code,name:row.name}])) };
  }
  async previewCopy(input) {
    const { ids, revisions, dryRun, digest, sourceInfo } = await this.#copySelection(input);
    // Keep the full digest even when image arrays are too large for the list UI.
    const summarize = row => {
      if (!row) return null;
      const fields = Object.fromEntries(COPY_FIELDS.filter(key => key !== 'images' && Object.hasOwn(row, key)).map(key => [key, row[key]]));
      return { ...fields, ...(Array.isArray(row.images) ? { imageCount: row.images.length, imageDigest: hash(row.images) } : {}) };
    };
    const rows = dryRun.rows.map(row => ({ sourceId: row.sourceId, sourceInfo: sourceInfo.get(row.sourceId)??null, targetId: row.targetId ?? null, status: row.status, reason: row.reason ?? null, before: summarize(row.before), after: summarize(row.after) }));
    return { digest, revisions, count: ids.length, rows, warnings: dryRun.warnings, executable: false };
  }
  async createCopyJob({ source, target, ids, scope = 'selected', fields, strategy = 'skip', reason, chunkSize = 5, previewDigest }, actor) {
    this.assertWritable();
    if (!Number.isInteger(chunkSize) || chunkSize < 1 || chunkSize > 10) throw new ApiError(400, 'COPY_SCOPE', 'Chunk từ 1 đến 10.');
    if (!validReason(reason)) throw new ApiError(400, 'REASON', 'Lý do sao chép ít nhất 4 từ, tối đa 1.000 ký tự.');
    const id = previewDigest === undefined ? randomUUID() : `copy-${hash({ actor: actor.uid, source, target, ids: ids ?? null, scope, fields, strategy, reason, chunkSize, previewDigest })}`;
    if (previewDigest !== undefined) {
      const prior = await this.backend.get('jobs', id);
      if (prior) return prior;
    }
    const selection = await this.#copySelection({ source, target, ids, scope, fields, strategy });
    if (previewDigest !== undefined && previewDigest !== selection.digest) throw new ApiError(409, 'COPY_PREVIEW_CHANGED', 'Dữ liệu hoặc lựa chọn đã đổi sau xem trước. Hãy phân tích lại.');
    if (selection.dryRun.rows.some(row => row.status === 'conflict')) throw new ApiError(409, 'COPY_CONFLICT', 'Có SKU/quy đổi xung đột. Xem và xử lý dry run trước.');
    const job = { id, actor: actor.uid, source, target, ids: selection.ids, fields, strategy, reason, chunkSize, sourceMeta: selection.revisions.source, targetMeta: selection.revisions.target, cursor: 0, status: 'ready', results: [], at: new Date().toISOString(), previewDigest: selection.digest, reviewedRows: Object.fromEntries(selection.dryRun.rows.map(row => [row.sourceId, hash(row)])) };
    try { await this.backend.put('jobs', job.id, job); return job; }
    catch (error) { if (error.code === 'EXISTS' && previewDigest !== undefined) return missing(await this.backend.get('jobs', id), 'Không có job.'); throw error; }
  }
  async stepCopy(id, cursor, actor) {
    this.assertWritable();
    if (!Number.isSafeInteger(cursor) || cursor < 0) throw new ApiError(400, 'JOB_CURSOR', 'Checkpoint không hợp lệ.');
    const job = missing(await this.backend.get('jobs', assertId(id)), 'Không có job.');
    if (job.actor !== actor.uid) throw new ApiError(403, 'JOB_ACTOR', 'Job thuộc phiên quản trị khác.');
    const operationId = `${job.id}-${cursor}`;
    const completed = await this.backend.get('operations', operationId);
    if (completed) return { operation: completed, job: await this.backend.get('jobs', id) };
    if (cursor !== job.cursor || job.status !== 'ready') throw new ApiError(409, 'JOB_CURSOR', 'Checkpoint/trạng thái job không khớp.');
    const savedPlan = await this.backend.get('plans', operationId);
    if (savedPlan) return { operation: await this.apply(savedPlan.id, savedPlan.digest, actor), job: await this.backend.get('jobs', id) };
    const snapshots = await this.backend.snapshots([job.source, job.target]);
    if (!sameMeta(job.sourceMeta, snapshots[job.source].meta) || !sameMeta(job.targetMeta, snapshots[job.target].meta)) throw new ApiError(409, 'JOB_CONFLICT', 'Nguồn/đích có thay đổi ngoài job; không tự ghi đè.');
    const ids = job.ids.slice(cursor, cursor + job.chunkSize);
    const preview = planCatalogCopy({ ...job, sourceRows: ids.map(id => ({ id, value: missing(snapshots[job.source].data.products.find(row => row.id === id), 'Thiếu SKU nguồn.') })), targetRows: snapshots[job.target].data.products.map(value => ({ id: value.id, value })), revisions: { source: job.sourceMeta, target: job.targetMeta } });
    if (preview.rows.some(row => row.status === 'conflict')) throw new ApiError(409, 'COPY_CONFLICT', 'Chunk có xung đột.');
    if (job.reviewedRows && preview.rows.some(row => job.reviewedRows[row.sourceId] !== hash(row))) throw new ApiError(409, 'COPY_ROW_CHANGED', 'Nội dung SKU nguồn/đích khác bản xem trước; dừng job để đối chiếu.');
    const commands = preview.rows.filter(row => row.status !== 'skip').flatMap(row => {
      const save = { type: 'product.save', id: row.targetId, args: Object.fromEntries(COPY_FIELDS.filter(field => Object.hasOwn(row.patch, field)).map(field => [field, row.patch[field]])), reason: job.reason };
      // A newly copied discontinued product must remain discontinued, exactly
      // as previewed. Existing target activity is not changed by catalog copy.
      return row.status === 'create' && row.after.active === false ? [save, { type: 'product.archive', id: row.targetId, args: {}, reason: job.reason }] : [save];
    });
    // Even a skipped chunk records a checkpoint in the same commit.
    if (!commands.length) commands.push({ type: 'internal.noop', id: job.id, args: {}, reason: job.reason });
    const next = { ...job, cursor: cursor + ids.length, results: [...job.results, ...preview.rows.map(row => ({ sourceId: row.sourceId, status: row.status }))] };
    next.operationIds = [...(job.operationIds ?? []), operationId];
    next.status = next.cursor === next.ids.length ? 'done' : 'ready';
    next.targetMeta = { ...job.targetMeta, revision: job.targetMeta.revision + 1 };
    const plan = await this.#previewJob(job.target, commands, actor, { operationId, source: job.source, expectedSource: job.sourceMeta, expectedTarget: job.targetMeta, job: { id: job.id, expectedCursor: cursor, value: next } });
    const operation = await this.apply(plan.id, plan.digest, actor);
    return { operation, job: await this.backend.get('jobs', id) };
  }
  async rollbackCopy(id, actor, reason, expectedIndex) {
    this.assertWritable();
    if (!Number.isSafeInteger(expectedIndex) || expectedIndex < 0) throw new ApiError(400, 'ROLLBACK_INDEX', 'Cần chỉ số chunk hoàn tác hợp lệ; tải lại trang Super Admin trước khi thực hiện.');
    if (!validReason(reason)) throw new ApiError(400, 'REASON', 'Lý do hoàn tác ít nhất 4 từ, tối đa 1.000 ký tự.');
    const job = missing(await this.backend.get('jobs', assertId(id)), 'Không có job.');
    if (job.actor !== actor.uid) throw new ApiError(403, 'JOB_ACTOR', 'Job thuộc quản trị viên khác.');
    // Bind retries to the chunk chosen by the client, not whichever chunk is
    // latest now. A lost ACK must never undo the preceding chunk as well.
    const operationId = `${job.id}-undo-${expectedIndex}`;
    const completed = await this.backend.get('operations', operationId);
    if (completed) return { operation: completed, job: await this.backend.get('jobs', id) };
    const index = job.rollbackIndex ?? (job.operationIds?.length ?? 0) - 1;
    if (index < 0 || job.status === 'rolledback') throw new ApiError(409, 'JOB_EMPTY', 'Không còn chunk để hoàn tác.');
    if (index !== expectedIndex) throw new ApiError(409, 'JOB_CURSOR', 'Chunk hoàn tác không khớp checkpoint; tải lại job.');
    const savedPlan = await this.backend.get('plans', operationId);
    if (savedPlan) return { operation: await this.apply(savedPlan.id, savedPlan.digest, actor), job: await this.backend.get('jobs', id) };
    const snapshot = (await this.backend.snapshots([job.target]))[job.target];
    if (!sameMeta(snapshot.meta, job.targetMeta)) throw new ApiError(409, 'UNDO_CONFLICT', 'Đích có giao dịch ngoài job; không ghi đè.');
    const original = missing(await this.backend.get('plans', job.operationIds[index]), 'Thiếu backup chunk.');
    for (const row of original.changes.filter(row => row.collection === 'products')) if (hash(snapshot.data.products.find(value => value.id === row.id) ?? null) !== hash(row.after)) throw new ApiError(409, 'UNDO_ROW_CONFLICT', 'SKU đã đổi ngoài revision; không ghi đè.');
    const commands = original.changes.filter(row => row.collection === 'products').map(row => reverseRow(row, reason));
    if (!commands.length) commands.push({ type: 'internal.noop', id, args: {}, reason });
    const next = { ...job, rollbackIndex: index - 1, status: index === 0 ? 'rolledback' : 'rollingback', targetMeta: { ...job.targetMeta, revision: job.targetMeta.revision + 1 } };
    const plan = await this.#previewJob(job.target, commands, actor, { operationId, expectedTarget: job.targetMeta, job: { id, expectedCursor: job.cursor, value: next } });
    return { operation: await this.apply(plan.id, plan.digest, actor), job: await this.backend.get('jobs', id) };
  }
  async #previewJob(store, commands, actor, context) {
    try { return await this.preview({ store, commands }, actor, true, context); }
    catch (error) {
      if (error.code !== 'EXISTS') throw error;
      // Two clients can preview the same deterministic chunk simultaneously.
      // Use the first durable plan; apply still checks its digest, actor and CAS.
      const saved = await this.backend.get('plans', context.operationId);
      if (saved?.actor !== actor.uid || saved.jobId !== context.job.id || saved.job?.expectedCursor !== context.job.expectedCursor || !Object.hasOwn(saved.expected, store)) throw error;
      return saved;
    }
  }
}
