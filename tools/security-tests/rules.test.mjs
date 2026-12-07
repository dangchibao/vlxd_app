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

// N4: a stock receipt with supplier settlement, and the lock of its ID. Both
// create the same marker `audit/offline-<id>`, which can never be rewritten.
const receiptStamp = {actor: 'owner', at: '2026-12-04T00:00:00Z'};
const receiptEntry = {...receiptStamp, label: 'NCC mẫu', date: '2026-12-04', note: ''};
const marker = (id, operationType, actor = 'owner') => ['audit', {
  id: `offline-${id}`, actor, action: operationType, target: 'P1', detail: 'mẫu',
  at: receiptStamp.at, operationType, operationPayload: '{}',
}];
function receiptRecords(id, paid, actor = 'owner') {
  const lot = {id: `LO-${id}`, area: 14400, reserved: 0, cost: 100000, date: receiptStamp.at, initialArea: 14400};
  const records = [
    ['products', {...product, lots: [lot]}],
    ['stockMoves', {...receiptStamp, actor, id: `receipt-${id}`, area: 14400, product: 'P1', type: 'Nhập kho', supplierId: 'vendor', supplierName: 'NCC mẫu'}],
    ['businessEntries', {...receiptEntry, actor, id: `bill-${id}`, ref: `receipt-${id}`, kind: 'supplierBill', amount: 144000, method: 'none', supplierId: 'vendor'}],
    marker(id, 'receive-stock-paid.v1', actor),
  ];
  if (paid > 0) records.push(['businessEntries', {...receiptEntry, actor, id: `pay-${id}`, ref: `bill-${id}`, kind: 'supplierPay', amount: paid, method: 'cash'}]);
  return records;
}
async function receiptSetup(storePath = path) {
  await env.withSecurityRulesDisabled(async c => {
    await setDoc(doc(c.firestore(), `${storePath}/products/P1`), {value: product});
    await setDoc(doc(c.firestore(), `${storePath}/businessEntries/vendor`), {value: {id: 'vendor', kind: 'supplierProfile'}});
  });
}
async function receiptState(id, storePath = path) {
  let state;
  await env.withSecurityRulesDisabled(async c => {
    const read = async p => (await getDoc(doc(c.firestore(), `${storePath}/${p}`))).data();
    state = {
      revision: (await read('meta/state'))?.revision ?? 0,
      lots: (await read('products/P1')).value.lots.length,
      move: !!(await read(`stockMoves/receipt-${id}`)),
      bill: !!(await read(`businessEntries/bill-${id}`)),
      pay: !!(await read(`businessEntries/pay-${id}`)),
      marker: (await read(`audit/offline-${id}`))?.value.operationType ?? null,
    };
  });
  return state;
}
function expectState(actual, expected) {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw Error(`Expected ${JSON.stringify(expected)} but got ${JSON.stringify(actual)}`);
  }
}
const nothing = revision => ({revision, lots: 0, move: false, bill: false, pay: false, marker: null});
const applied = (revision, paid) => ({revision, lots: 1, move: true, bill: true, pay: paid, marker: 'receive-stock-paid.v1'});
const lockedState = revision => ({...nothing(revision), marker: 'void-receipt.v1'});

test('stock receipt marker is immutable and scoped to each store', async () => {
  await env.withSecurityRulesDisabled(async c => {
    await setDoc(doc(c.firestore(), 'stores/hai-soc/members/owner'), {
      role: 'owner', active: true, mustChangePassword: false,
    });
  });
  for (const storeId of ['bay-hai', 'hai-soc']) {
    await receiptSetup(`stores/${storeId}`);
  }
  for (const [storeId, paid] of [['bay-hai', 30000], ['hai-soc', 0]]) {
    const storePath = `stores/${storeId}`;
    const records = receiptRecords('r1', paid);
    await assertSucceeds(commit(db('owner'), 'owner', 'buy', records, 1, storeId));
    await assertFails(commit(db('owner'), 'owner', 'resend', records, 2, storeId));
    expectState(await receiptState('r1', storePath), applied(1, paid > 0));
    if (storeId === 'bay-hai') {
      expectState(await receiptState('r1', 'stores/hai-soc'), nothing(0));
    }
  }
});

for (const [kind, paid] of [['debt', 0], ['partial', 30000], ['full', 144000]]) {
  test(`N4: owner writes a ${kind} receipt and its marker in one commit`, async () => {
    await receiptSetup();
    await assertSucceeds(commit(db('owner'), 'owner', 'buy', receiptRecords('r1', paid)));
    expectState(await receiptState('r1'), applied(1, paid > 0));
  });
}

test('N4: sales cannot write a receipt with settlement, and nothing of it lands', async () => {
  await receiptSetup();
  await assertFails(commit(db('sales'), 'sales', 'buy', receiptRecords('r1', 30000, 'sales')));
  expectState(await receiptState('r1'), nothing(0));
});

test('N4: after the lock, the late receipt is refused as sent and as rebuilt', async () => {
  await receiptSetup();
  // The receipt was built on revision 0; the lock commits first.
  await assertSucceeds(commit(db('owner'), 'owner', 'lock', [marker('r1', 'void-receipt.v1')]));
  await assertFails(commit(db('owner'), 'owner', 'buy', receiptRecords('r1', 30000), 1));
  // Even a client that rebuilt it without reading the marker is refused.
  await assertFails(commit(db('owner'), 'owner', 'buy-again', receiptRecords('r1', 30000), 2));
  expectState(await receiptState('r1'), lockedState(1));
  // The lock itself cannot be rewritten or removed.
  await assertFails(updateDoc(doc(db('owner'), `${path}/audit/offline-r1`), {'value.operationType': 'x'}));
  await assertFails(deleteDoc(doc(db('owner'), `${path}/audit/offline-r1`)));
});

test('N4: once the receipt landed, the lock is refused', async () => {
  await receiptSetup();
  await assertSucceeds(commit(db('owner'), 'owner', 'buy', receiptRecords('r1', 30000)));
  await assertFails(commit(db('owner'), 'owner', 'lock', [marker('r1', 'void-receipt.v1')], 1));
  await assertFails(commit(db('owner'), 'owner', 'lock-again', [marker('r1', 'void-receipt.v1')], 2));
  expectState(await receiptState('r1'), applied(1, true));
});

test('N4: receipt and lock racing on two connections: exactly one lands', async () => {
  const wins = {receipt: 0, lock: 0};
  for (let round = 0; round < 12; round++) {
    await env.clearFirestore();
    await env.withSecurityRulesDisabled(async c => {
      await setDoc(doc(c.firestore(), 'users/owner'), {role: 'owner', active: true, displayName: 'owner', mustChangePassword: false});
    });
    await receiptSetup();
    const send = () => commit(db('owner'), 'owner', 'buy', receiptRecords('r1', 30000));
    const lock = () => commit(db('owner'), 'owner', 'lock', [marker('r1', 'void-receipt.v1')]);
    const order = round % 2 === 0 ? [send, lock] : [lock, send];
    const results = await Promise.allSettled(order.map(run => run()));
    if (results.filter(r => r.status === 'fulfilled').length !== 1) {
      throw Error(`Round ${round}: ${results.map(r => r.status)}`);
    }
    const state = await receiptState('r1');
    if (state.marker === 'void-receipt.v1') {
      wins.lock++;
      expectState(state, lockedState(1));
    } else {
      wins.receipt++;
      expectState(state, applied(1, true));
    }
  }
  console.log(`N4 race: ${JSON.stringify(wins)}`);
});

// PH1/PH2: who may write each marker, what must come with it, and what a held
// ID refuses. The same rules apply to both stores, whose members are separate.
async function bothStores() {
  await env.withSecurityRulesDisabled(async c => {
    for (const role of ['owner', 'sales']) {
      await setDoc(doc(c.firestore(), `stores/hai-soc/members/hai-${role}`), {role, active: true, displayName: role, mustChangePassword: false});
    }
  });
  return [['bay-hai', 'owner', 'sales'], ['hai-soc', 'hai-owner', 'hai-sales']];
}
const note = (id, actor, extra = {}) => ['audit', {id, actor, action: 'mẫu', target: 'P1', detail: 'mẫu', at: receiptStamp.at, ...extra}];
const money = (id, actor, kind = 'otherExpense') => ['businessEntries', {
  ...receiptEntry, id, actor, kind, ref: '', amount: 1000, method: 'cash', note: 'phép thử',
}];

test('PH1: sales cannot lock, close or confirm owner records, in either store', async () => {
  for (const [store, owner, sales] of await bothStores()) {
    for (const row of [
      marker('r1', 'void-receipt.v1', sales), marker('m1', 'void-money.v1', sales), marker('t1', 'void-return.v1', sales),
      note('abandon-req1', sales), note('reconcile-req1', sales),
    ]) {
      await assertFails(commit(db(sales), sales, 'forge', [row], 1, store));
    }
    await assertFails(commit(db(sales), sales, 'forge', [money('m1', sales), marker('m1', 'money-entry.v1', sales)], 1, store));
    // The same rows are the owner's to write.
    await assertSucceeds(commit(db(owner), owner, 'lock', [marker('r1', 'void-receipt.v1', owner)], 1, store));
    await assertSucceeds(commit(db(owner), owner, 'money', [money('m1', owner), marker('m1', 'money-entry.v1', owner)], 2, store));
    await assertSucceeds(commit(db(owner), owner, 'reconcile', [note('reconcile-req1', owner)], 3, store));
  }
});

test('PH2: a confirmation needs its record in the same commit', async () => {
  const stores = await bothStores();
  const forged = ['money-entry.v1', 'supplier-return.v1', 'partial-return.v1', 'receive-stock-paid.v1', 'receive-stock-ncc.v1', 'receive-stock.v1', 'collect-payment.v1', 'unknown.v1'];
  for (const [store, owner, sales] of stores) {
    for (const uid of [owner, sales]) {
      for (const type of forged) await assertFails(commit(db(uid), uid, 'forge', [marker('x1', type, uid)], 1, store));
      await assertFails(commit(db(uid), uid, 'forge', [note('offline-x1', uid)], 1, store));
    }
    // A record already there does not confirm anything new.
    await assertSucceeds(commit(db(owner), owner, 'bare', [money('m1', owner)], 1, store));
    await assertFails(commit(db(owner), owner, 'late-confirm', [marker('m1', 'money-entry.v1', owner)], 2, store));
    // Nor does a record of another kind, or one written under another ID.
    await assertFails(commit(db(owner), owner, 'wrong-kind', [money('m2', owner), marker('m2', 'supplier-return.v1', owner)], 2, store));
    await assertFails(commit(db(owner), owner, 'wrong-id', [money('m3', owner), marker('m4', 'money-entry.v1', owner)], 2, store));
    // An ID is never locked while its record is being written.
    await assertFails(commit(db(owner), owner, 'both', [money('m5', owner), marker('m5', 'void-money.v1', owner)], 2, store));
  }
});

test('PH2: a locked ID takes no document, marker or not, and only in its store', async () => {
  const [[bay, owner], [hai, haiOwner]] = await bothStores();
  await assertSucceeds(commit(db(owner), owner, 'lock', [
    marker('m1', 'void-money.v1', owner), marker('t1', 'void-return.v1', owner), marker('r1', 'void-receipt.v1', owner),
  ], 1, bay));
  const [, , bill] = receiptRecords('r1', 30000);
  const pay = receiptRecords('r1', 30000)[4];
  for (const [i, row] of [
    money('m1', owner), money('m1', owner, 'expense'), money('m1', owner, 'salaryPay'), money('t1', owner),
    ['businessEntries', {...bill[1], supplierId: ''}], pay,
  ].entries()) {
    await assertFails(commit(db(owner), owner, `late-${i}`, [row], 2, bay));
  }
  // Same IDs in the other store are untouched.
  await assertSucceeds(commit(db(haiOwner), haiOwner, 'other', [money('m1', haiOwner)], 1, hai));
});

test('PH2: a request closed as never received cannot become a sale', async () => {
  const [[bay, owner, sales], [hai, , haiSales]] = await bothStores();
  const sale = (actor, id, requestId) => [
    ['orders', {id, requestId, actor, customerId: '', status: 'Đã bán', total: 100, subtotal: 100, ship: 0, lines: [{name: 'Prime'}], payments: []}],
    ['requests', {id: requestId, orderId: id}],
  ];
  await assertSucceeds(commit(db(owner), owner, 'abandon', [note('abandon-req1', owner)], 1, bay));
  for (const uid of [owner, sales]) await assertFails(commit(db(uid), uid, 'late', sale(uid, 'DH1', 'req1'), 2, bay));
  await assertSucceeds(commit(db(sales), sales, 'fresh', sale(sales, 'DH2', 'req2'), 2, bay));
  await assertSucceeds(commit(db(haiSales), haiSales, 'other', sale(haiSales, 'DH1', 'req1'), 1, hai));
  // A request the server holds cannot be closed as never received.
  await assertFails(commit(db(owner), owner, 'abandon-held', [note('abandon-req2', owner)], 3, bay));
});

test('PH1/PH2: other stores, other roles and ordinary audit rows are unchanged', async () => {
  const [[bay, owner, sales], [hai, haiOwner]] = await bothStores();
  for (const uid of [haiOwner, 'driver', 'locked', 'unknown']) {
    await assertFails(commit(db(uid), uid, 'cross', [marker('m1', 'void-money.v1', uid)], 1, bay));
  }
  await assertFails(commit(db(owner), owner, 'cross', [marker('m1', 'void-money.v1', owner)], 1, hai));
  await assertSucceeds(commit(db(sales), sales, 'log', [note('log-1', sales), note('x-offline-1', sales)], 1, bay));
});

