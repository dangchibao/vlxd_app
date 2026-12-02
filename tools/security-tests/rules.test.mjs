import { readFile } from 'node:fs/promises';
import { before, after, beforeEach, test } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, setDoc, getDoc, updateDoc, deleteDoc, writeBatch, serverTimestamp } from 'firebase/firestore';

let env;
const path = 'stores/bay-hai';
before(async () => {
  env = await initializeTestEnvironment({ projectId: 'demo-vlxd-tests', firestore: {
    host: '127.0.0.1', port: 8080,
    rules: await readFile(new URL('../../firestore.rules', import.meta.url), 'utf8'),
  }});
});
after(async () => { await env?.cleanup(); });
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async c => {
    for (const [uid, role, active] of [['owner','owner',true],['sales','sales',true],['driver','driver',true],['locked','sales',false]]) {
      await setDoc(doc(c.firestore(), `users/${uid}`), {role,active,displayName:uid,mustChangePassword:false});
    }
  });
});
const db = (uid) => uid ? env.authenticatedContext(uid).firestore() : env.unauthenticatedContext().firestore();
function commit(firestore, uid, mutationId, records, revision = 1, storeId = 'bay-hai') {
  const storePath = `stores/${storeId}`;
  const batch = writeBatch(firestore);
  const envelope = { revision, mutationId, updatedBy: uid, updatedAt: serverTimestamp() };
  const auditId = `commit-${mutationId}`;
  batch.set(doc(firestore, `${storePath}/meta/state`), {...envelope,auditId});
  batch.set(doc(firestore, `${storePath}/audit/${auditId}`), {...envelope,value:{id:auditId,actor:uid,action:'test',target:mutationId,detail:'test',at:'2026-11-03'}});
  for (const [collection, value] of records) batch.set(doc(firestore, `${storePath}/${collection}/${value.id}`), {...envelope,value});
  return batch.commit();
}
const product = {id:'P1',code:'P1',name:'Prime',size:'60×60',supplier:'Prime',price:240000,ratio:14400,minimum:0,active:true,images:[],lots:[]};

test('linked receipts only reference supplier profiles in their own store', async () => {
  await env.withSecurityRulesDisabled(async context => {
    for (const [store, id] of [['bay-hai','vendor-bay'], ['hai-soc','vendor-hai']]) {
      await setDoc(doc(context.firestore(), `stores/${store}/businessEntries/${id}`),
        {value:{id,kind:'supplierProfile'}});
    }
  });
  const move = {id:'receipt',actor:'sales',area:10000,product:'P1',type:'Nhập kho'};
  for (const supplierId of ['vendor-hai', 'vendor-missing']) {
    await assertFails(commit(db('sales'), 'sales', 'bad-supplier', [
      ['stockMoves', {...move,supplierId,supplierName:'NCC mẫu'}],
    ]));
  }
  await assertSucceeds(commit(db('sales'), 'sales', 'legacy-stock', [['stockMoves', move]]));
  await assertSucceeds(commit(db('sales'), 'sales', 'linked-stock', [
    ['stockMoves', {...move,id:'receipt-linked',supplierId:'vendor-bay',supplierName:'NCC mẫu'}],
  ], 2));
  const entry = {actor:'owner',label:'NCC mẫu',date:'2026-11-27',note:'',at:'2026-11-27T00:00:00Z'};
  await assertSucceeds(commit(db('owner'), 'owner', 'linked-purchase', [
    ['products', product],
    ['stockMoves', {...move,actor:'owner',id:'purchase',supplierId:'vendor-bay',supplierName:'NCC mẫu'}],
    ['businessEntries', {...entry,id:'bill',ref:'purchase',kind:'supplierBill',amount:100000,method:'none',supplierId:'vendor-bay'}],
    ['businessEntries', {...entry,id:'pay',ref:'bill',kind:'supplierPay',amount:30000,method:'cash'}],
  ], 3));
});

test('VLXD 16: ledger roles, compensation and product group are additive', async () => {
  const entry = (id, kind, changes = {}) => ({
    id, kind, ref: '', label: 'Chứng từ mẫu', amount: 0, method: 'none',
    note: '', date: '2026-11-27', actor: 'owner', at: '2026-11-27T00:00:00Z', ...changes,
  });
  const transfer = entry('transfer', 'fundTransfer', {amount: 100000, method: 'cash'});
  await assertSucceeds(commit(db('owner'), 'owner', 'setup', [
    ['products', product], ['businessEntries', transfer],
    ['businessEntries', entry('profile', 'supplierProfile', {
      ref: 'profile', details: {code: 'NCC-1', phone: '', contact: '', address: '', active: true},
    })],
  ]));
  await assertFails(commit(db('sales'), 'sales', 'staff-fund', [
    ['businessEntries', {...transfer, id: 'denied', actor: 'sales'}],
  ], 2));
  await assertFails(commit(db('owner'), 'owner', 'bad-undo', [
    ['businessEntries', entry('bad', 'financeReverse', {ref: transfer.id, amount: 80000, method: 'cash', note: 'Điều chỉnh sai số'})],
  ], 2));
  await assertSucceeds(commit(db('owner'), 'owner', 'new-group', [
    ['businessEntries', entry('group', 'productGroup', {ref: product.id, note: 'Gạch ốp'})],
    ['businessEntries', entry('reverse', 'financeReverse', {ref: transfer.id, amount: transfer.amount, method: transfer.method, note: 'Đính chính giao dịch nhầm'})],
  ], 2));
  await assertSucceeds(commit(db('sales'), 'sales', 'legacy-product', [
    ['products', {...product, price: 245000}],
  ], 3));
  const group = await assertSucceeds(getDoc(doc(db('sales'), `${path}/businessEntries/group`)));
  if (group.data()?.value.note !== 'Gạch ốp') throw Error('Legacy update lost group metadata');
});

test('VLXD 16: supplier return requires same-store linked movement and stock update', async () => {
  await env.withSecurityRulesDisabled(async c => {
    await setDoc(doc(c.firestore(), 'stores/hai-soc/members/owner'), {role:'owner',active:true,displayName:'owner',mustChangePassword:false});
  });
  const stamp = {actor: 'owner', at: '2026-11-27T00:00:00Z'};
  const base = {...stamp, label: 'Phiếu nhập mẫu', date: '2026-11-27', note: 'Phiếu kiểm thử'};
  for(const store of ['bay-hai','hai-soc']){
    const stocked = {...product, unit: 'm²', lots: [{id:'lot1',area:10000,reserved:0,cost:100000,date:stamp.at,initialArea:10000}]};
    const bill = {...base,id:'bill1',kind:'supplierBill',ref:'receipt1',amount:100000,method:'none'};
    const receipt = {...stamp,id:'receipt1',type:'Nhập kho',product:'P1',productId:'P1',lot:'lot1',area:10000,cost:100000};
    await assertSucceeds(commit(db('owner'),'owner','receive',[
      ['products',stocked],['stockMoves',receipt],['businessEntries',bill],
    ],1,store));
    const returned = {...base,id:'return1',kind:'supplierReturn',ref:bill.id,amount:30000,method:'none',
      details:{receiptId:receipt.id,productId:'P1',lotId:'lot1',quantity:3000,credit:30000,refund:0,unitCost:100000,unit:'m²'}};
    const move = {...receipt,id:returned.id,type:'Trả nhà cung cấp',area:-3000,receiptId:receipt.id};
    const remain = {...stocked,lots:[{...stocked.lots[0],area:7000}]};
    await assertFails(commit(db('owner'),'owner','missing-move',[
      ['products',remain],['businessEntries',returned],
    ],2,store));
    await assertFails(commit(db('owner'),'owner','wrong-move',[
      ['products',remain],['stockMoves',{...move,area:-5000}],['businessEntries',returned],
    ],2,store));
    await assertSucceeds(commit(db('owner'),'owner','correct-move',[
      ['products',remain],['stockMoves',move],['businessEntries',returned],
    ],2,store));
  }
});

test('store memberships isolate reads, writes and granting roles', async () => {
  await env.withSecurityRulesDisabled(async c => {
    await setDoc(doc(c.firestore(),'stores/hai-soc/members/hai-owner'), {role:'owner',active:true,displayName:'Hai Sóc owner',mustChangePassword:false});
    await setDoc(doc(c.firestore(),'stores/hai-soc/members/hai-sales'), {role:'sales',active:true,displayName:'Hai Sóc sales',mustChangePassword:false});
  });
  await assertSucceeds(commit(db('owner'),'owner','bay-create',[['products',product]]));
  await assertSucceeds(commit(db('hai-owner'),'hai-owner','hai-create',[['products',{...product,name:'Hai Sóc product'}]],1,'hai-soc'));
  await assertFails(getDoc(doc(db('sales'),'stores/hai-soc/products/P1')));
  await assertFails(getDoc(doc(db('owner'),'stores/hai-soc/products/P1')));
  await assertFails(getDoc(doc(db('hai-owner'),'stores/bay-hai/products/P1')));
  await assertFails(commit(db('sales'),'sales','cross-bay',[['products',product]],2,'hai-soc'));
  await assertFails(commit(db('hai-owner'),'hai-owner','cross-hai',[['products',product]],2));
  await assertFails(setDoc(doc(db('hai-sales'),'stores/hai-soc/members/intruder'),{role:'owner',active:true,displayName:'x',mustChangePassword:false}));
  await assertSucceeds(setDoc(doc(db('hai-owner'),'stores/hai-soc/members/owner'),{role:'owner',active:true,displayName:'Shared owner',mustChangePassword:false}));
  await assertSucceeds(getDoc(doc(db('owner'),'stores/hai-soc/products/P1')));
  await assertSucceeds(getDoc(doc(db('owner'),'stores/bay-hai/products/P1')));
  await assertSucceeds(updateDoc(doc(db('hai-owner'),'stores/hai-soc/members/owner'),{active:false}));
  await assertFails(getDoc(doc(db('owner'),'stores/hai-soc/products/P1')));
  await assertSucceeds(getDoc(doc(db('owner'),'stores/bay-hai/products/P1')));
});

test('reset blocks old writes and accepts the current generation', async () => {
  await env.withSecurityRulesDisabled(c => setDoc(doc(c.firestore(), `${path}/meta/state`), {revision:10,generation:'reset-20261113'}));
  await assertFails(commit(db('owner'),'owner','old-app',[],11));
  const firestore=db('owner'), batch=writeBatch(firestore);
  const mutationId='new-app', auditId='commit-new-app';
  const envelope={revision:11,mutationId,updatedBy:'owner',updatedAt:serverTimestamp()};
  batch.set(doc(firestore,`${path}/meta/state`),{...envelope,auditId,generation:'reset-20261113'});
  batch.set(doc(firestore,`${path}/audit/${auditId}`),{...envelope,value:{id:auditId,actor:'owner',action:'test',target:mutationId,detail:'test',at:'2026-11-13'}});
  await assertSucceeds(batch.commit());
});

test('optional product note and unknown conversion are accepted without widening staff permissions', async () => {
  await assertSucceeds(commit(db('sales'),'sales','note1',[['products',{...product,note:'5 tấm; người bán tự tính m²',ratio:0,size:'',supplier:''}]]));
  await assertFails(commit(db('driver'),'driver','note2',[['products',{...product,note:'Denied'}]],2));
});
test('invalid note type, oversized notes and negative conversion are denied', async () => {
  await assertFails(commit(db('sales'),'sales','bad-note-type',[['products',{...product,note:123}]]));
  await assertFails(commit(db('sales'),'sales','bad-note-size',[['products',{...product,note:'x'.repeat(1001)}]]));
  await assertFails(commit(db('sales'),'sales','bad-ratio',[['products',{...product,ratio:-1}]]));
});
test('unauthenticated, unprovisioned, driver and locked users cannot read store', async () => {
  for (const uid of [null,'unknown','driver','locked']) await assertFails(getDoc(doc(db(uid), `${path}/meta/state`)));
});
test('sales and owner read store, profiles cannot be enumerated by sales', async () => {
  await assertSucceeds(getDoc(doc(db('sales'), `${path}/meta/state`)));
  await assertSucceeds(getDoc(doc(db('sales'), 'users/sales')));
  await assertFails(getDoc(doc(db('sales'), 'users/owner')));
});
test('valid sales product transaction includes immutable audit', async () => {
  await assertSucceeds(commit(db('sales'),'sales','m1',[['products',product]]));
  await assertFails(updateDoc(doc(db('sales'), `${path}/audit/commit-m1`), {'value.detail':'erase'}));
  await assertFails(deleteDoc(doc(db('owner'), `${path}/audit/commit-m1`)));
});
test('uncoordinated updates and stale revisions are denied', async () => {
  await assertSucceeds(commit(db('sales'),'sales','m1',[['products',product]]));
  await assertFails(updateDoc(doc(db('sales'), `${path}/products/P1`), {'value.price':1}));
  await assertFails(commit(db('sales'),'sales','m2',[['products',{...product,price:200000}]],1));
  await assertSucceeds(commit(db('sales'),'sales','m2',[['products',{...product,price:200000}]],2));
});
test('owner and sales can edit payroll, other roles remain blocked', async () => {
  await env.withSecurityRulesDisabled(async c => {
    for (const [uid,role,active] of [['owner','owner',true],['sales','sales',true],['driver','driver',true],['locked','sales',false]]) {
      await setDoc(doc(c.firestore(),`stores/hai-soc/members/${uid}`),{role,active,displayName:uid,mustChangePassword:false});
    }
  });
  const value = {id:'N1',name:'Hùng',salary:8000000,advance:0};
  for (const store of ['bay-hai','hai-soc']) {
    await assertSucceeds(commit(db('sales'),'sales','m1',[['payroll',value]],1,store));
    await assertSucceeds(commit(db('owner'),'owner','m2',[['payroll',value]],2,store));
    for (const uid of ['driver','locked','unknown']) await assertFails(commit(db(uid),uid,'denied',[['payroll',value]],3,store));
    await assertSucceeds(getDoc(doc(db('sales'), `stores/${store}/payroll/N1`)));
  }
});
test('sales cannot grant roles, disable another user or self-promote', async () => {
  await assertFails(updateDoc(doc(db('sales'),'users/sales'),{role:'owner'}));
  await assertFails(updateDoc(doc(db('sales'),'users/owner'),{active:false}));
  await assertFails(setDoc(doc(db('unknown'),'users/unknown'),{role:'owner',active:true,displayName:'x',mustChangePassword:false}));
  await assertSucceeds(updateDoc(doc(db('owner'),'users/sales'),{active:false}));
  await assertFails(updateDoc(doc(db('owner'),'users/owner'),{active:false}));
});
test('password-change flag cannot change role or reactivate disabled user', async () => {
  await assertSucceeds(updateDoc(doc(db('sales'),'users/sales'),{mustChangePassword:false}));
  await assertFails(updateDoc(doc(db('locked'),'users/locked'),{mustChangePassword:false}));
});
test('orders require unique request record and totals cannot be rewritten', async () => {
  const order = {id:'DH1',requestId:'request1',actor:'sales',customerId:'',status:'Đã bán',total:100,subtotal:100,ship:0,lines:[{name:'Prime'}],payments:[]};
  await assertFails(commit(db('sales'),'sales','m1',[['orders',order]]));
  await assertSucceeds(commit(db('sales'),'sales','m1',[['orders',order],['requests',{id:'request1',orderId:'DH1'}]]));
  await assertFails(commit(db('sales'),'sales','m2',[['orders',{...order,total:200,subtotal:200}]],2));
  await assertFails(commit(db('sales'),'sales','m2',[['orders',{...order,id:'DH2'}],['requests',{id:'request1',orderId:'DH2'}]],2));
});
test('discounted order keeps net subtotal compatible with rules and discount immutable', async () => {
  const order = {id:'DH1',requestId:'discount-order',actor:'sales',customerId:'',status:'Đã bán',subtotal:75000,discount:25000,ship:50000,total:125000,lines:[{name:'Prime',amount:100000}],payments:[]};
  await assertSucceeds(commit(db('sales'),'sales','discount1',[['orders',order],['requests',{id:order.requestId,orderId:order.id}]]));
  await assertFails(commit(db('sales'),'sales','discount2',[['orders',{...order,discount:50000}]],2));
});

test('delete product, forged audit actor, unknown collections and other stores denied', async () => {
  await assertSucceeds(commit(db('sales'),'sales','m1',[['products',product]]));
  await assertFails(deleteDoc(doc(db('owner'),`${path}/products/P1`)));
  await assertFails(commit(db('sales'),'owner','m2',[['products',product]],2));
  await assertFails(commit(db('owner'),'owner','m2',[['secrets',{id:'X'}]],2));
  await assertFails(getDoc(doc(db('owner'),'stores/another/meta/state')));
});
test('commit without corresponding audit is denied', async () => {
  await assertFails(setDoc(doc(db('sales'),`${path}/meta/state`),{revision:1,mutationId:'bad',auditId:'commit-bad',updatedBy:'sales',updatedAt:serverTimestamp()}));
});

test('sales can adjust and archive customer books with immutable audit, physical deletion stays blocked', async () => {
  const customer={id:'C1',name:'Khách',phone:'0900000000'};
  await assertSucceeds(commit(db('sales'),'sales','c1',[['customers',customer]]));
  const adjusted={...customer,receivableAdjustment:1000000,receivedAdjustment:200000,ledgerVersion:1};
  await assertSucceeds(commit(db('sales'),'sales','c2',[['customers',adjusted]],2));
  for(const uid of ['driver','locked','unknown']) {
    await assertFails(commit(db(uid),uid,'blocked',[['customers',adjusted]],3));
  }
  await assertSucceeds(commit(db('sales'),'sales','c3',[['customers',{...adjusted,active:false}]],3));
  await assertFails(deleteDoc(doc(db('sales'),`${path}/customers/C1`)));
  await assertFails(commit(db('sales'),'sales','c4',[['customers',{...adjusted,role:'owner'}]],4));
});

test('customer and payroll validation still reject malformed data', async () => {
  await assertFails(commit(db('sales'),'sales','inject',[['customers',{id:'C1',name:'Khách',phone:'',receivableAdjustment:1}]]));
  await assertFails(commit(db('sales'),'sales','salary-negative',[['payroll',{id:'N1',salary:-1,advance:0}]]));
  await assertFails(commit(db('sales'),'sales','advance-excess',[['payroll',{id:'N1',salary:100,advance:101}]]));
});

test('sales can correct receipts while invoice totals remain immutable', async () => {
  const order={id:'DH1',requestId:'receipt-order',actor:'sales',customerId:'C1',status:'Đã bán',total:1000,subtotal:1000,ship:0,
    lines:[{name:'Gạch'}],payments:[{id:'initial',amount:100}]};
  await assertSucceeds(commit(db('sales'),'sales','receipt1',[['orders',order],['requests',{id:'receipt-order',orderId:'DH1'}]]));
  const corrected={...order,payments:[{...order.payments[0],voided:true},{id:'fix',amount:50}]};
  await assertSucceeds(commit(db('sales'),'sales','receipt2',[['orders',corrected]],2));
  await assertFails(commit(db('sales'),'sales','receipt3',[['orders',{...corrected,total:2000,subtotal:2000}]],3));
});


