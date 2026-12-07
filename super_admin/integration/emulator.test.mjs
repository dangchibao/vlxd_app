import test from 'node:test';import assert from 'node:assert/strict';
import {emulatorAdapter,EMULATOR_PROJECT} from '../super_admin/emulator.mjs';import {PrivilegedRestSandbox} from '../super_admin/privileged-rest.mjs';import {seedStores} from '../super_admin/demo.mjs';import {createGateway} from './gateway.mjs';import {loadCalculator} from './domain-js.mjs';
import {supplierBillBalances} from './public/business-ui.js';
// Separate fresh emulator required. Never clears a project or touches credentials.
test('compiled business engine through Web API and actual REST emulator: amend invoice, stock/debt, reviewed apply, undo', {skip:process.env.VLXD_UNIFIED_TEST!=='1',timeout:180000},async t=>{
 assert.equal(process.env.GCLOUD_PROJECT,EMULATOR_PROJECT);for(const k of ['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST'])assert.match(process.env[k]??'',/^127\.0\.0\.1:\d+$/);
 const adapter=await emulatorAdapter({...process.env,SUPER_ADMIN_UIDS:'unified-test-a,unified-test-b'});t.after(async()=>{await adapter.backend.db.terminate();await adapter.app.delete();});const db=adapter.backend.db,auth=adapter.app.auth();
 for(const store of ['bay-hai','hai-soc'])assert.equal((await db.doc(`stores/${store}/meta/state`).get()).exists,false,'Use a fresh empty test emulator.');
 const seed=async store=>{const snapshot=seedStores()[store],batch=db.batch();batch.create(db.doc(`stores/${store}/meta/state`),snapshot.meta);for(const [coll,rows] of Object.entries(snapshot.data))if(Array.isArray(rows))for(const value of rows)batch.create(db.doc(`stores/${store}/${coll}/${value.id}`),{value,revision:1});await batch.commit();};
 await seed('hai-soc');
 const sign=async uid=>{const email=uid+'@example.test',password='Synthetic-test-only-2026';await auth.createUser({uid,email,password});const r=await fetch(`${adapter.authBase}/v1/accounts:signInWithPassword?key=fake`,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email,password,returnSecureToken:true})});assert.equal(r.status,200);return(await r.json()).idToken;};
 const a=await sign('unified-test-a'),b=await sign('unified-test-b'),ordinary=await sign('unified-test-other');const backend=new PrivilegedRestSandbox({host:process.env.FIRESTORE_EMULATOR_HOST}),calculate=await loadCalculator(),origin='http://127.0.0.1:8798';const gateway=createGateway({backend,authenticate:adapter.authenticate,calculate,origin,authBase:adapter.authBase,apiKey:'fake',profileAdapter:adapter.profileAdmin});
 const req=async(path,body,token=a)=>gateway(new Request(origin+'/api/'+path,{method:body===undefined?'GET':'POST',headers:{Authorization:'Bearer '+token,...(body===undefined?{}:{Origin:origin,'Content-Type':'application/json'})},...(body===undefined?{}:{body:JSON.stringify(body)})}));const result=async(r,status=200)=>{const x=await r.json();assert.equal(r.status,status,JSON.stringify(x).slice(0,500));return x;};
 await result(await req('session',undefined,b));assert.equal((await req('session',undefined,ordinary)).status,403);
 const empty=await result(await req('admin/doctor?store=bay-hai'));
 assert.equal(empty.empty,true);assert.deepEqual(empty.issues,[]);
 assert.equal((await result(await req('admin/doctor?store=hai-soc'))).empty,false);
 for(const path of ['admin/operations','admin/backups','admin/jobs'])assert.deepEqual(await result(await req(path+'?limit=1')),{rows:[],next:null});
 await seed('bay-hai');
 // Existing sandbox identity can receive store permissions. The other store stays untouched.
 const profilePayload={store:'bay-hai',email:'unified-test-other@example.test',displayName:'Nhân viên thử nghiệm',role:'sales',active:true,reason:'Cấp quyền nhân viên thử nghiệm'};
 const profile=await result(await req('admin/profiles/preview',profilePayload));
 assert.equal((await req('admin/profiles/apply',{id:profile.id,digest:profile.digest,confirm:true},b)).status,403);
 assert.equal((await req('admin/profiles/apply',{id:profile.id,digest:profile.digest,confirm:false})).status,403);
 await result(await req('admin/profiles/apply',{id:profile.id,digest:profile.digest,confirm:true}));
 assert.equal((await db.doc('users/unified-test-other').get()).data().role,'sales');
 assert.equal((await db.doc('stores/hai-soc/members/unified-test-other').get()).exists,false);
 assert.equal((await result(await req('admin/profiles?store=bay-hai'))).rows.length,1);
 assert.equal((await req('admin/profiles/preview',{...profilePayload,email:'unified-test-b@example.test'})).status,422);
 const initial=(await backend.snapshots(['bay-hai','hai-soc']));const original=initial['bay-hai'].data.orders[0];
 const payload={store:'bay-hai',commands:[{type:'order.amend',id:original.id,reason:'Đính chính số lượng nhập nhầm',args:{lines:[{productId:'DEMO-GACH-1',area:30000,basePrice:100000,saleUnit:'m²',saleQuantity:'3'}],ship:50000,discount:0}}]};
 const plan=await result(await req('admin/preview',payload));assert.equal(plan.afterBooks['DEMO-KH-1'].receivable,350000);assert.equal((await req(`admin/plans/${plan.id}/apply`,{digest:plan.digest,accepted:true},b)).status,403);assert.equal((await req(`admin/plans/${plan.id}/apply`,{digest:plan.digest})).status,400);
 const apply={digest:plan.digest,accepted:true},receipt=await result(await req(`admin/plans/${plan.id}/apply`,apply));assert.deepEqual(await result(await req(`admin/plans/${plan.id}/apply`,apply)),receipt);
 const after=(await backend.snapshots(['bay-hai','hai-soc']));assert.equal(after['bay-hai'].meta.adminEpoch,1);assert.equal(after['hai-soc'].meta.adminEpoch,0);assert.equal(receipt.afterMeta['bay-hai'].adminEpoch,1);const order=after['bay-hai'].data.orders[0];assert.equal(order.id,original.id);assert.equal(order.requestId,original.requestId);assert.equal(order.total,350000);assert.deepEqual(order.payments,original.payments);assert.equal(after['bay-hai'].data.products[0].lots[0].area,718800);assert.deepEqual(after['hai-soc'],initial['hai-soc']);
 const undo=await result(await req(`admin/undo/${plan.id}`,{reason:'Hoàn tác đính chính thử'}));await result(await req(`admin/plans/${undo.id}/apply`,{digest:undo.digest,accepted:true}));const restoredSnapshot=(await backend.snapshots(['bay-hai']))['bay-hai'];assert.equal(restoredSnapshot.meta.adminEpoch,2);const restored=restoredSnapshot.data;assert.deepEqual(restored.orders,initial['bay-hai'].data.orders);assert.equal(restored.products[0].lots[0].area,720000);
 const backup=await result(await req('admin/backups',{stores:['bay-hai','hai-soc']}));assert.equal((await backend.get('backups',backup.id)).sha256,backup.sha256);
 // Physical deletion of an unused product must be committed with epoch increment.
 const purge=await result(await req('admin/preview',{store:'bay-hai',commands:[{type:'product.purge',id:'DEMO-GACH-2',reason:'Xóa hàng mẫu chưa sử dụng',args:{}}]}));
 const purged=await result(await req(`admin/plans/${purge.id}/apply`,{digest:purge.digest,accepted:true}));
 assert.equal(purged.afterMeta['bay-hai'].adminEpoch,3);
 assert.equal((await db.doc('stores/bay-hai/products/DEMO-GACH-2').get()).exists,false);
 assert.equal((await db.doc('stores/bay-hai/meta/state').get()).data().adminEpoch,3);
 assert.equal((await backend.snapshots(['hai-soc']))['hai-soc'].meta.adminEpoch,0);
 const beforeDelete=(await backend.snapshots(['bay-hai']))['bay-hai'];
 const hard=await result(await req('admin/preview',{store:'bay-hai',commands:[{type:'order.purge',id:original.id,reason:'Xóa hóa đơn thử nghiệm',args:{}}]}));
 const hardReceipt=await result(await req(`admin/plans/${hard.id}/apply`,{digest:hard.digest,accepted:true}));
 assert.equal(hardReceipt.afterMeta['bay-hai'].adminEpoch,4);
 assert.equal((await db.doc(`stores/bay-hai/orders/${original.id}`).get()).exists,false);
 assert.equal((await db.doc(`stores/bay-hai/requests/${original.requestId}`).get()).exists,true);
 assert.equal((await backend.snapshots(['bay-hai']))['bay-hai'].data.products[0].lots[0].area,748800);
 const restore=await result(await req(`admin/undo/${hard.id}`,{reason:'Khôi phục hóa đơn thử nghiệm'}));
 await result(await req(`admin/plans/${restore.id}/apply`,{digest:restore.digest,accepted:true}));
 const afterDeleteUndo=(await backend.snapshots(['bay-hai']))['bay-hai'];
 assert.equal(afterDeleteUndo.meta.adminEpoch,5);
 for(const c of ['orders','requests','products','deliveries'])assert.deepEqual(afterDeleteUndo.data[c],beforeDelete.data[c]);
 // Reconcile cash on an active invoice and restore the verified backup.
 const previewCash = args => req('admin/preview',{store:'bay-hai',commands:[{type:'payment.reconcile',id:original.id,reason:'Đối chiếu tiền thật đã nhận và hoàn trên dữ liệu thử',args:{paymentId:original.payments[0].id,...args}}]});
 const extra = await result(await previewCash({amount:400000,refund:10000,refundMethod:'Tiền mặt'}));
 assert.equal(extra.afterBooks['DEMO-KH-1'].received,338000);
 const cash = await result(await req(`admin/plans/${extra.id}/apply`,{digest:extra.digest,accepted:true}));
 assert.equal(cash.afterMeta['bay-hai'].adminEpoch,6);
 const partial = await result(await previewCash({amount:400000,refund:90000,refundMethod:'Tiền mặt'}));
 assert.equal(partial.afterBooks['DEMO-KH-1'].received,310000);
 await result(await req(`admin/plans/${partial.id}/apply`,{digest:partial.digest,accepted:true}));
 assert.equal((await previewCash({amount:100000,refund:100001,refundMethod:'Tiền mặt'})).status,422);
 const restorePayload = {backupId:backup.id,store:'bay-hai',reason:'Diễn tập khôi phục dữ liệu mẫu'};
 assert.equal((await req('admin/restore',restorePayload)).status,409);
 const damaged = (await backend.snapshots(['bay-hai']))['bay-hai'];
 const syntheticLoss = db.batch();
 for (const [collection,rows] of Object.entries(damaged.data)) {
   if (!Array.isArray(rows)) continue;
   for (const row of rows) syntheticLoss.delete(db.doc(`stores/bay-hai/${collection}/${row.id}`));
 }
 await syntheticLoss.commit();
 const backupRestore = await result(await req('admin/restore',restorePayload));
 await result(await req(`admin/plans/${backupRestore.id}/apply`,{digest:backupRestore.digest,accepted:true}));
 const afterBackup = (await backend.snapshots(['bay-hai']))['bay-hai'];
 assert.equal(afterBackup.meta.adminEpoch,8);
 assert.deepEqual(afterBackup.data.orders,beforeDelete.data.orders);
 assert.deepEqual(afterBackup.data.products,restored.products);
 assert.deepEqual(afterBackup.data.requests,beforeDelete.data.requests);
 for (const row of restored.audit) assert.deepEqual(afterBackup.data.audit.find(entry=>entry.id===row.id),row);

 const previewRefund = (type,args)=>req('admin/preview',{store:'bay-hai',commands:[{type,id:original.id,reason:'Đối chiếu phiếu chi hoàn tiền thử nghiệm',args}]});
 const applyRefund = async plan=>result(await req(`admin/plans/${plan.id}/apply`,{digest:plan.digest,accepted:true}));
 const readRefunds = async()=>result(await req(`admin/refund-vouchers/${original.id}?store=bay-hai`));
 const legacy=await result(await previewRefund('order.refundCorrect',{refund:10000,refundMethod:'Tiền mặt'}));
 await applyRefund(legacy);
 const first=await result(await previewRefund('order.refundIssue',{amount:20000,refundDate:'2026-01-14',refundMethod:'Tiền mặt'}));
 const firstReceipt=await applyRefund(first);
 assert.deepEqual(await applyRefund(first),firstReceipt);
 const invalid=await previewRefund('order.refundIssue',{amount:80000,refundDate:'2026-01-15',refundMethod:'Tiền mặt'});
 assert.equal(invalid.status,422);
 assert.equal((await previewRefund('order.refundIssue',{amount:1000,refundDate:'2026-02-31',refundMethod:'Tiền mặt'})).status,422);
 const second=await result(await previewRefund('order.refundIssue',{amount:30000,refundDate:'2026-01-15',refundMethod:'Chuyển khoản'}));
 assert.equal(second.afterBooks['DEMO-KH-1'].received,40000);
 await applyRefund(second);
 assert.equal((await req(`admin/undo/${second.id}`,{reason:'Không tự đảo tiền thực chi'})).status,409);
 assert.equal((await previewRefund('order.refundCorrect',{refund:50000,refundMethod:'Tiền mặt'})).status,422);
 const listed=await readRefunds();
 assert.equal(listed.legacyAmount,10000);
 assert.deepEqual(listed.rows.map(row=>[row.date,row.amount,row.method]),[['2026-01-15',30000,'Chuyển khoản'],['2026-01-14',20000,'Tiền mặt']]);
 const voided=await result(await previewRefund('order.refundVoid',{voucherId:second.result[0].voucherId}));
 await applyRefund(voided);
 assert.equal((await readRefunds()).rows[0].voided,true);
 assert.equal((await backend.snapshots(['bay-hai']))['bay-hai'].data.orders[0].refund,30000);
 assert.equal((await previewRefund('order.refundVoid',{voucherId:second.result[0].voucherId})).status,422);
 const voucherBackup=await result(await req('admin/backups',{stores:['bay-hai']}));
 const saved=(await backend.get('backups',voucherBackup.id)).stores['bay-hai'].data;
 assert.equal(saved.audit.filter(row=>row.refundVoucher?.amount>0).length,2);
 assert(saved.audit.some(row=>row.voidRefundVoucher===second.result[0].voucherId));
 assert.equal(saved.orders[0].refund,30000);
 assert.deepEqual((await backend.snapshots(['hai-soc']))['hai-soc'],initial['hai-soc']);

 // Exercise the same REST transaction engine with an IAM-equivalent no-delete guard.
 const noDeleteBackend=new PrivilegedRestSandbox({host:process.env.FIRESTORE_EMULATOR_HOST,fetcher:(url,options)=>{
   if(url.endsWith(':commit'))assert(!JSON.parse(options.body).writes.some(write=>write.delete));
   return fetch(url,options);
 }});
 const noDeleteGateway=createGateway({backend:noDeleteBackend,authenticate:adapter.authenticate,calculate,origin,authBase:adapter.authBase,apiKey:'fake'});
 const post=async(path,body,status)=>result(await noDeleteGateway(new Request(origin+'/api/'+path,{method:'POST',headers:{Authorization:'Bearer '+a,Origin:origin,'Content-Type':'application/json'},body:JSON.stringify(body)})),status);
 for(const store of ['bay-hai','hai-soc']){
   const other=store==='bay-hai'?'hai-soc':'bay-hai';
   const untouched=(await backend.snapshots([other]))[other];
   const apply=plan=>post(`admin/plans/${plan.id}/apply`,{digest:plan.digest,accepted:true});
   const preview=(type,id,args)=>post('admin/preview',{store,commands:[{type,id,args,reason:'Hoàn tác nghiệp vụ mẫu'}]});
   const undo=async plan=>{
     await apply(plan);
     const reversal=await post(`admin/undo/${plan.id}`,{reason:'Hoàn tác nghiệp vụ mẫu'});
     assert(reversal.changes.every(change=>change.after!==null));
     const receipt=await apply(reversal);
     assert.deepEqual(await apply(reversal),receipt);
   };
   await undo(await preview('product.save','UNDO-SP',{name:'Mặt hàng mẫu mới',unit:'m²',price:100000}));
   await undo(await preview('customer.save','UNDO-KH',{name:'Khách mẫu mới',phone:'0000000000'}));
   await undo(await preview('payroll.save','UNDO-LUONG',{name:'Nhân viên mẫu',period:'11/2026',salary:1000000,advance:0}));
   await undo(await preview('stock.receive','DEMO-GACH-1',{area:10000,cost:90000,date:'2026-01-01T00:00:00Z',lotId:'UNDO-LOT'}));
   await apply(await preview('customer.save','ORDER-KH',{name:'Khách thử đơn giữ',phone:'0000000001'}));
   const beforeOrder=(await backend.snapshots([store]))[store].data;
   const sale=await preview('order.create','UNDO-ORDER',{
     customerId:'ORDER-KH',paid:0,ship:0,hold:true,
     lines:[{productId:'DEMO-GACH-1',area:10000,basePrice:100000,saleUnit:'m²',saleQuantity:'1'}],
   });
   await apply(sale);
   const orderId=sale.result[0].orderId;
   await undo(await preview('delivery.save','UNDO-GIAO',{orderId,driver:'Tài xế mẫu',fee:50000,cost:20000}));
   // Keep the order reversal separate so intervening operations still invalidate stale undo.
   const secondSale=await preview('order.create','UNDO-ORDER-2',{
     customerId:'ORDER-KH',paid:0,ship:0,hold:true,
     lines:[{productId:'DEMO-GACH-1',area:10000,basePrice:100000,saleUnit:'m²',saleQuantity:'1'}],
   });
   const beforeSecond=(await backend.snapshots([store]))[store].data.products;
   await undo(secondSale);
   const after=(await backend.snapshots([store]))[store].data;
   assert.equal(after.products.find(row=>row.id==='UNDO-SP').deleted,true);
   assert.equal(after.customers.find(row=>row.id==='UNDO-KH').active,false);
   assert.equal(after.payroll.find(row=>row.id==='UNDO-LUONG').salary,0);
   assert.equal(after.payroll.find(row=>row.id==='UNDO-LUONG').adminVoided,true);
   assert.equal(after.deliveries.find(row=>row.id==='UNDO-GIAO').status,'Đã hủy');
   assert.equal(after.products.find(row=>row.id==='DEMO-GACH-1').lots.find(lot=>lot.id==='UNDO-LOT').area,0);
   assert(after.stockMoves.some(row=>row.lot==='UNDO-LOT'&&row.area===-10000&&row.receiptId));
   const cancelled=after.orders.find(row=>row.id===secondSale.result[0].orderId);
   assert.equal(cancelled.status,'Đã hủy');
   assert(after.requests.some(row=>row.id===cancelled.requestId&&row.orderId===cancelled.id));
   assert.deepEqual(after.products,beforeSecond);
   assert.deepEqual(after.orders.filter(row=>![orderId,cancelled.id].includes(row.id)),beforeOrder.orders);
   assert.deepEqual((await backend.snapshots([other]))[other],untouched);
   const advance=await preview('payroll.save','UNDO-UNG',{name:'Nhân viên mẫu',period:'11/2026',salary:1000000,advance:100000});
   await apply(advance);
   const refused=await post(`admin/undo/${advance.id}`,{reason:'Đối chiếu ứng lương mẫu'},422);
   assert.equal(refused.code,'DOMAIN_REJECTED');
   assert.equal((await backend.snapshots([store]))[store].data.payroll.find(row=>row.id==='UNDO-UNG').advance,100000);

   const date = '2026-01-01';
   await apply(await preview('business.supplierProfile','BOOK-VENDOR',{name:'Nhà cung cấp mẫu'}));
   await apply(await preview('stock.receive','DEMO-GACH-1',{
     area:20000,cost:50000,date,lotId:'BOOK-LOT',supplierId:'BOOK-VENDOR',
   }));
   const stockReceipt = (await backend.snapshots([store]))[store].data.stockMoves
     .find(row => row.lot === 'BOOK-LOT' && row.type === 'Nhập kho');
   assert(stockReceipt?.id);
   assert.equal(stockReceipt.supplierId,'BOOK-VENDOR');
   await apply(await preview('business.supplierBill','BOOK-BILL',{
     ref:stockReceipt.id,label:'Nhà cung cấp mẫu',amount:100000,method:'none',note:'',date,
   }));
   const forbidden = await post('admin/preview',{store,commands:[{
     type:'lot.void',id:'DEMO-GACH-1',reason:'Thử hủy phiếu có nợ',args:{lotId:'BOOK-LOT'},
   }]},422);
   assert.equal(forbidden.code,'DOMAIN_REJECTED');
   const pay = await preview('business.supplierPay','BOOK-PAY',{
     ref:'BOOK-BILL',label:'Nhà cung cấp mẫu',amount:30000,method:'cash',note:'',date,
   });
   const payment = await apply(pay);
   assert.deepEqual(await apply(pay),payment);
   const books = (await backend.snapshots([store]))[store].data;
   assert.equal(books.businessEntries.find(row => row.id === 'BOOK-BILL').supplierId,'BOOK-VENDOR');
   assert.equal(books.businessEntries.filter(row => row.id === 'BOOK-PAY').length,1);
   assert.equal(supplierBillBalances(books.businessEntries).get('BOOK-BILL'),70000);
   assert.deepEqual((await backend.snapshots([other]))[other],untouched);
 }
 for(const source of ['bay-hai','hai-soc']){
   const target=source==='bay-hai'?'hai-soc':'bay-hai';
   const id='COPY-'+source;
   const details=await post('admin/preview',{store:source,commands:[{type:'product.save',id,args:{name:'Hàng sao chép mẫu '+source,unit:'m²',price:100000},reason:'Sao chép hàng thử nghiệm'}]});
   await post(`admin/plans/${details.id}/apply`,{digest:details.digest,accepted:true});
   const unchangedSource=(await backend.snapshots([source]))[source];
   const payload={source,target,ids:[id],fields:['code','name','unit','price'],strategy:'skip',reason:'Sao chép hàng thử nghiệm'};
   const review=await post('admin/copy/preview',payload);
   const job=await post('admin/jobs',{...payload,previewDigest:review.digest,accepted:true});
   await post(`admin/jobs/${job.id}/step`,{cursor:0});
   const rollback=()=>post(`admin/jobs/${job.id}/rollback`,{index:0,reason:'Hoàn tác sao chép mẫu',accepted:true});
   const rolled=await rollback();
   assert.equal(rolled.job.status,'rolledback');
   assert.equal((await rollback()).operation.id,rolled.operation.id);
   const targetRows=(await backend.snapshots([target]))[target].data.products;
   assert.equal(targetRows.find(row=>row.code===id).deleted,true);
   assert.deepEqual((await backend.snapshots([source]))[source],unchangedSource);
 }
 await t.test('two-way transfer across different SKUs conserves inventory cost and replays once',async()=>{
   const bay='bay-hai',hai='hai-soc',bayId='TRANSFER-BH',haiId='TRANSFER-HS';
   const date='2026-01-01',reason='Chuyển kho thử nghiệm hai chiều';
   const apply=plan=>post(`admin/plans/${plan.id}/apply`,{digest:plan.digest,accepted:true});
   const preview=input=>post('admin/transfer/preview',{reason,...input});
   const read=()=>backend.snapshots([bay,hai]);
   const product=(snapshots,store)=>snapshots[store].data.products.find(p=>p.id===(store===bay?bayId:haiId));
   const lot=(snapshots,store,id)=>product(snapshots,store).lots.find(l=>l.id===id);
   const cost=snapshots=>[bay,hai].flatMap(store=>product(snapshots,store).lots)
     .reduce((sum,row)=>sum+row.area*row.cost,0)/10000;
   for(const [store,id,args,area,unitCost] of [
     [bay,bayId,{code:'BH-M2',unit:'m²',secondaryUnit:'thùng',ratio:14400,supplier:'NCC mẫu Bảy Hải',price:150000},100000,90000],
     [hai,haiId,{code:'HS-HOP',unit:'thùng',ratio:0,supplier:'NCC mẫu Hai Sóc',price:195000},30000,110000],
   ]){
     for(const command of [
       {type:'product.save',id,reason,args:{name:'Gạch mẫu điều chuyển',...args}},
       {type:'stock.receive',id,reason,args:{lotId:id+'-LOT',date,area,cost:unitCost}},
     ])await apply(await post('admin/preview',{store,commands:[command]}));
   }
   const before=await read();
   assert.equal(cost(before),1230000);
   const forward={source:bay,target:hai,productId:bayId,destinationProductId:haiId,lotId:bayId+'-LOT',quantity:28800};
   await post('admin/transfer/preview',{...forward,reason},422);
   await post('admin/transfer/preview',{...forward,reason,confirmConversion:true,quantity:10001},422);
   assert.deepEqual(await read(),before);
   const going=await preview({...forward,confirmConversion:true});
   assert.deepEqual([going.transfer.code,going.transfer.destinationCode,going.transfer.receivedQuantity,going.transfer.receivedCost],['BH-M2','HS-HOP',20000,129600]);
   assert.deepEqual(await read(),before,'Preview must leave both stores unchanged');
   const outgoing=await apply(going);
   const moved=await read();
   assert.deepEqual(await apply(going),outgoing);
   assert.deepEqual(await read(),moved,'Retry must leave stock, movements and revisions unchanged');
   assert.equal(lot(moved,bay,bayId+'-LOT').area,71200);
   assert.equal(lot(moved,hai,haiId+'-LOT').area,30000);
   const receivingLot=lot(moved,hai,going.transfer.destinationLotId);
   assert.equal(receivingLot.area,20000);assert.equal(receivingLot.cost,129600);
   assert.deepEqual(receivingLot.transferOrigin,{store:bay,productId:bayId,lotId:bayId+'-LOT',date:lot(before,bay,bayId+'-LOT').date,
     receiptId:before[bay].data.stockMoves.find(row=>row.lot===bayId+'-LOT').id,supplierId:null,supplierName:null,cost:90000,unit:'m²'});
   assert.equal(cost(moved),cost(before));

   const back=await preview({source:hai,target:bay,productId:haiId,destinationProductId:bayId,
     lotId:going.transfer.destinationLotId,quantity:10000,confirmConversion:true});
   assert.deepEqual([back.transfer.code,back.transfer.destinationCode,back.transfer.receivedQuantity,back.transfer.receivedCost],['HS-HOP','BH-M2',14400,90000]);
   const incoming=await apply(back),after=await read();
   assert.deepEqual(await apply(back),incoming);
   assert.deepEqual(await read(),after);
   assert.equal(lot(after,hai,going.transfer.destinationLotId).area,10000);
   const returned=lot(after,bay,back.transfer.destinationLotId);
   assert.equal(returned.area,14400);assert.equal(returned.cost,90000);
   assert.deepEqual(returned.transferOrigin,receivingLot.transferOrigin);
   assert.equal(cost(after),cost(before));
   for(const [store,counterpart] of [[bay,haiId],[hai,bayId]]){
     assert.deepEqual({...product(after,store),lots:[]},{...product(before,store),lots:[]});
     for(const key of ['orders','customers','requests','businessEntries'])assert.deepEqual(after[store].data[key],before[store].data[key]);
     const newMoves=after[store].data.stockMoves.filter(row=>[going,back].some(plan=>row.transferId===plan.transfer.destinationLotId));
     assert.equal(newMoves.length,2);
     assert(newMoves.every(row=>row.otherProductId===counterpart));
     assert.equal(after[store].meta.adminEpoch,before[store].meta.adminEpoch+2);
   }
 });
 await t.test('paginate admin lists and archive business history without deleting records',async()=>{
   for(const route of ['operations','backups','jobs']){
     const first=await result(await req(`admin/${route}?limit=1`));
     assert.equal(first.rows.length,1);assert.equal(first.next,first.rows[0].id);
     const next=await result(await req(`admin/${route}?limit=1&after=${first.next}`));
     assert.equal(next.rows.length,1);assert.notEqual(next.rows[0].id,first.next);
     assert.equal((await result(await req(`admin/${route}/${first.next}`))).id,first.next);
   }
   const bay='bay-hai',hai='hai-soc',stores=[bay,hai],reason='Thử lưu trữ lịch sử nghiệp vụ';
   const makeProduct=store=>post('admin/preview',{store,commands:[{type:'product.save',id:'HISTORY-SAMPLE',reason,args:{name:'Hàng mẫu lưu trữ',unit:'m²',price:10000}}]});
   const apply=plan=>post(`admin/plans/${plan.id}/apply`,{digest:plan.digest,accepted:true});
   const old=await makeProduct(bay);await apply(old);
   const history=async(store,archived=0)=>result(await req(`admin/business-history?store=${store}&archived=${archived}&limit=1`));
   const before=await backend.snapshots(stores);
   assert.equal((await req('admin/business-history/archive',{accepted:false})).status,400);
   assert.equal((await req('admin/business-history/archive',{accepted:true},ordinary)).status,403);
   const marker=await post('admin/business-history/archive',{accepted:true});
   assert.deepEqual(marker.revisions,Object.fromEntries(stores.map(s=>[s,before[s].meta.revision])));
   await post('admin/business-history/archive',{accepted:true},409);
   assert.deepEqual(await backend.snapshots(stores),before);
   for(const store of stores){
     assert.deepEqual(await history(store),{rows:[],next:null,archivedAt:marker.at});
     const archive=await history(store,1);assert.equal(archive.rows.length,1);assert(archive.next);
     const next=await result(await req(`admin/business-history?store=${store}&archived=1&limit=1&after=${archive.next}`));
     assert.equal(next.rows.length,1);assert.notEqual(next.rows[0].id,archive.next);
   }
   assert.equal((await result(await req(`admin/backups/${backup.id}`))).sha256,backup.sha256);
   const undoOld=await post(`admin/undo/${old.id}`,{reason});await apply(undoOld);
   const newInHai=await makeProduct(hai);await apply(newInHai);
   assert.equal((await history(bay)).rows[0].target,undoOld.id);
   assert.equal((await history(hai)).rows[0].target,newInHai.id);
 });
});
