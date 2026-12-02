import test from 'node:test';import assert from 'node:assert/strict';import {baseAreaFromSale,invoiceEstimate,lotTotals,debtBalance,photoSource,conversionText,conversionRatio} from './public/unit-edit.js';
test('sale unit conversion rounds exactly and rejects invalid quantity',()=>{assert.equal(baseAreaFromSale('3',14400),43200);assert.equal(baseAreaFromSale('0,5',14400),7200);assert.equal(baseAreaFromSale('0.0001',14400),1);for(const v of ['0','-1','1e3','1.00001'])assert.throws(()=>baseAreaFromSale(v,14400));});
test('invoice estimate matches sample and domain grouped rounding',()=>{const line={productId:'p',area:43200,basePrice:100000};assert.deepEqual(invoiceEstimate([line],50000,0),{gross:432000,total:482000});const tiny={productId:'p',area:1,basePrice:3000};assert.equal(invoiceEstimate([tiny,tiny],0,0).total,1);assert.throws(()=>invoiceEstimate([line,{...line,basePrice:2}],0,0));assert.throws(()=>invoiceEstimate([line],0,432001));});
test('stock and remaining debt are based on authoritative plan snapshots',()=>{assert.deepEqual(lotTotals({lots:[{area:705600,reserved:0}]}),{stock:705600,held:0,available:705600});assert.equal(lotTotals({lots:[{area:null,reserved:0}]}),null);assert.equal(debtBalance({receivable:482000,received:100000}),382000);assert.equal(debtBalance({receivable:338000,received:100000}),238000);assert.equal(debtBalance({}),null);});
test('photos only display recognized raw base64; no external requests',()=>{assert.equal(photoSource('https://example.test/image.jpg'),null);assert.equal(photoSource('data:image/svg+xml;base64,abcd'),null);assert.equal(photoSource('/9j/'), 'data:image/jpeg;base64,/9j/');assert.equal(photoSource('iVBORw0KGgo='),'data:image/png;base64,iVBORw0KGgo=');assert.equal(conversionRatio(conversionText(14400,true),true),14400);});

import {bulkCommands,selectionCommands,invoicePaymentDisplay,stockMoveDisplay,matchesRow,ordersForCustomer,payrollBalance} from './public/friendly-ui.js';
import {managementReport,supplierReceiptGroups} from './public/business-ui.js';
import {loadCalculator} from './domain-js.mjs';
import {seedStores} from '../super_admin/demo.mjs';
import {Operations} from '../super_admin/operations.mjs';
import {LocalState} from '../super_admin/state.mjs';
test('bulk purge and restore are distinct reviewed commands with bounded unique selection',()=>{const rows=[{id:'a',value:{active:false}},{id:'b',value:{deleted:true}}],reason='Khôi phục hàng nhập nhầm';assert.deepEqual(selectionCommands(rows,'restore',reason).map(x=>x.type),['product.restore','product.restore']);assert.deepEqual(selectionCommands(rows,'purge',reason).map(x=>x.type),['product.purge','product.purge']);assert.throws(()=>selectionCommands(rows,'purge','thiếu lý do'));assert.throws(()=>selectionCommands([rows[0],rows[0]],'restore',reason));assert.throws(()=>selectionCommands([{id:'x',value:{active:true}}],'restore',reason));});

test('invoice uses net payment, excludes voided amounts and closes cancelled balances',()=>{
 const value={status:'Đã bán',total:100000,refund:20000,payments:[{amount:70000},{amount:40000,voided:true}]};
 assert.deepEqual(invoicePaymentDisplay(value),{net:50000,due:50000});
 assert.deepEqual(invoicePaymentDisplay({...value,status:'Đã trả hàng'}),{net:50000,due:0});
 assert.deepEqual(invoicePaymentDisplay({...value,payments:[null]}),{net:null,due:null});
 assert.deepEqual(invoicePaymentDisplay({...value,payments:[{amount:150000}]}),{net:130000,due:0});
});

test('payroll balance shows the difference and preserves unknowns',()=>{
 assert.equal(payrollBalance({salary:1500000,advance:400000}),1100000);
 assert.equal(payrollBalance({salary:1500000,advance:1500000}),0);
 assert.equal(payrollBalance({salary:1500000}),null);
 assert.equal(payrollBalance({salary:1500000,advance:1600000}),null);
});

test('supplier receipts use recorded IDs, including stock-only receipts and later relinking',()=>{
 const stock={id:'receive',type:'Nhập kho',product:'G1',supplierId:'vendor-b',supplierName:'Đá Minh Tâm',area:30000};
 assert.deepEqual(stockMoveDisplay(stock),['Nhập kho','G1','Đá Minh Tâm','—','3']);
 assert(matchesRow({value:stock},'minh nhap','bay-hai','stockMoves'));
 const bill={kind:'supplierBill',id:'bill',ref:'billed'};
 const ledger=[bill,{kind:'supplierLink',id:'1',ref:'bill',at:'2026-11-27T00:00:00.001Z',supplierId:'vendor-x'},
   {kind:'supplierLink',id:'2',ref:'bill',at:'2026-11-27T00:00:00.001001Z',supplierId:'vendor-z'}];
 const moves=[stock,{...stock,id:'billed'},{...stock,id:'legacy',supplierId:null}];
 assert.deepEqual(supplierReceiptGroups(ledger,moves).stockOnly,[stock]);
 assert.equal(supplierReceiptGroups(ledger,moves).assignedSupplier(bill),'vendor-z');
 assert.equal(supplierReceiptGroups([bill],moves).assignedSupplier(bill),'vendor-b');
});

test('customer history uses exact customer ID and omits removed invoices',()=>{
 const row=(id,customerId,at,adminDeleted=false)=>({id,value:{customerId,customerName:'Tên giống nhau',at,adminDeleted}});
 const rows=[row('old','a','2026-11-01'),row('recent','a','2026-11-02'),row('other','b','2026-11-03'),row('hidden','a','2026-11-04',true)];
 assert.deepEqual(ordersForCustomer(rows,'a').map(order=>order.id),['recent','old']);
});

test('management report uses historical lots and reversals, excluding fund transfers and capital',()=>{
 const date='2026-11-01',monthEnd='2026-11-30';
 const order={id:'sold',status:'Đã bán',soldAt:date,total:300000,lines:[{area:15000,allocations:[{lot:'L1',area:15000,cost:100000}]}]};
 const entries=[
  {id:'expense',kind:'otherExpense',amount:30000,date},
  {id:'priorIncome',kind:'otherIncome',amount:2000,date:'2026-10-31'},
  {id:'income',kind:'otherIncome',amount:10000,date},
  {kind:'financeReverse',ref:'priorIncome',amount:2000,date},
  {kind:'financeReverse',ref:'expense',amount:30000,date},
  {kind:'fundTransfer',amount:800000,date},{kind:'capitalIn',amount:500000,date},
  {kind:'stockLoss',amount:25000,date}
 ];
 const report=values=>Object.fromEntries(managementReport([order],[],[],values,date,monthEnd).rows);
 assert.equal(report(entries)['Giá vốn đã xác định'],150000);
 assert.equal(report(entries)['Chi phí vận hành đã ghi'],0);
 assert.equal(report(entries)['Thu khác đã ghi'],8000);
 assert.equal(report(entries)['Kết quả tạm tính trước thuế'],133000);
 assert.equal(report([...entries,{kind:'financeReverse',ref:'missing',amount:1,date}])['Kết quả tạm tính trước thuế'],null);
 delete order.lines[0].allocations[0].lot;
 assert.equal(report(entries)['Giá vốn đã xác định'],null);
});

test('returns from outside the period do not hide the current management result',()=>{
 const past={id:'past',status:'Đã trả hàng',at:'2026-09-01',returnedAt:'2026-09-03'};
 const entries=[{kind:'partialReturn',ref:past.id,date:'2026-09-02'}];
 const report=orders=>Object.fromEntries(managementReport(orders,[],[],entries,'2026-11-01','2026-11-30').rows)['Kết quả tạm tính trước thuế'];
 assert.equal(report([past]),0);
 assert.equal(report([{...past,returnedAt:undefined}]),null);
});

test('inventory count and damage keep a stock move and certificate in the selected store',async()=>{
 const baseline=seedStores();
 const backend=new LocalState(baseline);
 const ops=new Operations(backend,{calculate:await loadCalculator()});
 const actor={uid:'tester'};
 for(const [store,kind] of [['bay-hai','stockCount'],['hai-soc','stockLoss']]){
  const other=store==='bay-hai'?'hai-soc':'bay-hai';
  const before=await backend.snapshots([store,other]);
  const product=before[store].data.products[0],lot=product.lots[0];
  const actual=lot.area-10000,id='counts-'+store;
  const command={type:'business.stockCount',id,reason:'Đối chiếu hàng mẫu trong lô',
   args:{productId:product.id,lotId:lot.id,expected:lot.area,actual,damage:kind==='stockLoss'}};
  const plan=await ops.preview({store,commands:[command]},actor);
  await ops.apply(plan.id,plan.digest,actor);
  await ops.apply(plan.id,plan.digest,actor);
  const after=await backend.snapshots([store,other]);
  assert.deepEqual(after[other],before[other]);
  const data=after[store].data;
  assert.equal(data.products[0].lots[0].area,actual);
  assert.equal(data.products[0].lots[0].reserved,lot.reserved);
  assert.deepEqual(data.businessEntries.filter(row=>row.id===id).map(row=>[row.kind,row.amount]),[[kind,lot.cost]]);
  assert.deepEqual(data.stockMoves.filter(row=>row.id===id).map(row=>row.area),[-10000]);
  await assert.rejects(ops.preview({store,commands:[{...command,id:id+'-stale'}]},actor),/lô thay đổi/);
 }
});

test('group updates use one document per product; duplicating a product starts with no lots',async()=>{
 const baseline=seedStores();
 const backend=new LocalState(baseline);
 const store='bay-hai',actor={uid:'tester'},ops=new Operations(backend,{calculate:await loadCalculator()});
 const products=baseline[store].data.products;
 const rows=products.map(value=>({id:value.id,value}));
 const reason='Cập nhật nhóm hàng mẫu';
 const commands=bulkCommands(rows,'category',' Gạch mẫu ',reason);
 assert.equal(new Set(commands.map(command=>command.id)).size,rows.length);
 assert.throws(()=>bulkCommands(rows,'category','X'.repeat(81),reason));
 const duplicate={type:'product.save',id:'DEMO-CLONE',args:{code:'MAU-MOI',name:'Hàng nhân bản',unit:'m²',price:100000},reason};
 await assert.rejects(ops.preview({store,commands:[commands[0],{...commands[0],id:'different-event'}]},actor),error=>error.code==='COMMAND_BATCH');
 for(const list of [commands,[duplicate]]){
  const plan=await ops.preview({store,commands:list},actor);
  await ops.apply(plan.id,plan.digest,actor);
 }
 const after=await backend.snapshots([store,'hai-soc']);
 assert.deepEqual(after['hai-soc'],baseline['hai-soc']);
 assert.deepEqual(after[store].data.products.filter(p=>p.id!=='DEMO-CLONE'),products);
 assert.deepEqual(after[store].data.products.find(p=>p.id==='DEMO-CLONE').lots,[]);
 assert.deepEqual(after[store].data.businessEntries.filter(row=>row.kind==='productGroup').map(row=>[row.ref,row.note]).sort(),
  products.map(row=>[row.id,'Gạch mẫu']).sort());
 await assert.rejects(ops.preview({store,commands:[{...duplicate,id:'DEMO-CLONE-2'}]},actor),/mã/i);
});

test('review summarizes changed invoice amounts, stock and authoritative customer balances', async()=>{
 const {reviewChanges}=await import('./public/admin-ui.js');
 const currency=value=>Number.isSafeInteger(value)?String(value):'unknown';
 const stores={'bay-hai':'Bảy Hải','hai-soc':'Hai Sóc'};
 const plan={
  changes:[
   {store:'hai-soc',collection:'orders',before:{id:'DH-1',total:200000,ship:50000,discount:0},after:{id:'DH-1',total:150000,ship:0,discount:0}},
   {store:'hai-soc',collection:'products',before:{name:'Gạch',unit:'m²',price:100000,lots:[{area:20000,reserved:0}]},after:{name:'Gạch',unit:'m²',price:100000,lots:[{area:20000,reserved:10000}]}},
   {store:'hai-soc',collection:'audit',before:null,after:{id:'audit-1'}},
  ],
  beforeBooks:{a:{name:'Khách A',receivable:200000,received:100000},b:{receivable:50000,received:0}},
  afterBooks:{a:{name:'Khách A',receivable:150000,received:100000},b:{receivable:50000,received:0}},
 };
 assert.deepEqual(reviewChanges(plan,stores,currency).map(r=>[r.label,r.before,r.after]),[
  ['Tổng hóa đơn','200000','150000'],
  ['Phí giao hàng','50000','0'],
  ['Có thể bán','2 m²','1 m²'],
  ['Còn nợ của khách','100000','50000'],
 ]);
 assert.match(reviewChanges(plan,stores,currency)[0].scope,/Hai Sóc/);
 assert.deepEqual(reviewChanges({changes:[]},stores,currency),[]);
});
