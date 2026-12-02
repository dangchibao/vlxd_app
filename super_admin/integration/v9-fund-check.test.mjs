import test from 'node:test';
import assert from 'node:assert/strict';
import {managementReport,supplierBillBalances} from './public/business-ui.js';
import {loadCalculator} from './domain-js.mjs';
import {seedStores} from '../super_admin/demo.mjs';
import {Operations} from '../super_admin/operations.mjs';
import {LocalState} from '../super_admin/state.mjs';

test('new fund check uses shared domain without resetting opening balance', async()=>{
 const baseline=seedStores();
 const store='bay-hai',backend=new LocalState(baseline),actor={uid:'tester'};
 const ops=new Operations(backend,{calculate:await loadCalculator()});
 const date=new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Ho_Chi_Minh'}).format(new Date());
 async function record(kind,id,amount){
  const plan=await ops.preview({store,commands:[{type:'business.'+kind,id,reason:'Kiểm tra quỹ mẫu',args:{ref:'',label:'Tiền mặt',amount,method:'cash',note:'Đối chiếu mẫu',date}}]},actor);
  await ops.apply(plan.id,plan.digest,actor);
 }
 await record('fundOpen','v9-fund-open',10000);
 await record('fundClose','v9-fund-check-1',8500);
 await record('fundClose','v9-fund-check-2',9000);
 const rows=(await backend.snapshots([store]))[store].data.businessEntries;
 const a=rows.find(r=>r.id==='v9-fund-check-1'),b=rows.find(r=>r.id==='v9-fund-check-2');
 assert.equal(a.ref,'fund-check-only.v1');assert.equal(b.ref,a.ref);
 assert.deepEqual(a.details,{expected:10000,variance:-1500});
 assert.deepEqual(b.details,{expected:10000,variance:-1000});
});

test('financial report leaves missing reversal unresolved',()=>{
 const report=managementReport([],[],[],[{id:'r',kind:'financeReverse',ref:'missing',amount:100,date:'2026-11-01'}],'2026-11-01','2026-11-30');
 assert.equal(Object.fromEntries(report.rows)['Kết quả tạm tính trước thuế'],null);
});

test('supplier bill deducts payments and return credits, preserving unknown balances',()=>{
 const entries=[
  {id:'bill',kind:'supplierBill',amount:100000},
  {id:'legacy',kind:'supplierBill',amount:10000},
  {kind:'supplierPay',ref:'bill',amount:30000},
  {kind:'supplierReturn',ref:'bill',amount:50000,details:{credit:20000,refund:30000}},
  {kind:'supplierReturn',ref:'legacy',amount:10000},
 ];
 assert.deepEqual([...supplierBillBalances(entries)],[['bill',50000],['legacy',null]]);
});

test('Super Admin adds a supplier code and links stock without creating a payable', async () => {
 const backend = new LocalState(seedStores());
 const ops = new Operations(backend,{calculate:await loadCalculator()});
 const actor = {uid:'tester'}, store = 'bay-hai';
 const other = (await backend.snapshots(['hai-soc']))['hai-soc'];
 const apply = async (type,id,args) => {
  const plan = await ops.preview({store,commands:[{type,id,args,reason:'Kiểm tra phiếu nhập mẫu'}]},actor);
  return ops.apply(plan.id,plan.digest,actor);
 };
 await apply('business.supplierProfile','vendor',{name:'Đá Minh Tâm'});
 await apply('stock.receive','DEMO-GACH-1',{lotId:'QA-LOT',date:'2026-11-27',area:10000,cost:70000,supplierId:'vendor'});
 const {data} = (await backend.snapshots([store]))[store];
 assert.equal(data.businessEntries.find(row=>row.id==='vendor').details.code,'NCC-001');
 const receipt = data.stockMoves.find(row=>row.lot==='QA-LOT');
 assert.equal(receipt.supplierId,'vendor');
 assert.equal(receipt.supplierName,'Đá Minh Tâm');
 assert(!data.businessEntries.some(row=>row.kind==='supplierBill'||row.kind==='supplierPay'));
 assert.deepEqual((await backend.snapshots(['hai-soc']))['hai-soc'],other);
});
