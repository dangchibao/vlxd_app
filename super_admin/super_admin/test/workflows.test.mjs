import {test} from 'node:test';import assert from 'node:assert/strict';import {mkdtemp,rm,writeFile,readFile} from 'node:fs/promises';import {join} from 'node:path';import {tmpdir} from 'node:os';
import {seedStores,demoAdapter} from '../demo.mjs';import {LocalState,hash,verifyBackup} from '../state.mjs';import {Operations} from '../operations.mjs';import {transferInputs,catalogImportCommands,relatedProduct} from '../workflows.mjs';import {importRows,salesReport,parseCsv} from '../public/business-ui.js';import {dailyBackup,listDaily,readDaily} from '../automatic-backup.mjs';
const actor={uid:'admin'},input={source:'bay-hai',target:'hai-soc',productId:'DEMO-GACH-1',destinationProductId:'DEMO-GACH-1',lotId:'LOT-DEMO-GACH-1',quantity:10000,reason:'Chuyển thử một mét vuông'};
test('source lot diagnostics block missing, malformed, held or insufficient inventory',()=>{
 const check=(change,message,overrides={})=>{
   const stores=seedStores();
   change(stores['bay-hai'].data.products[0]);
   assert.throws(()=>transferInputs(stores,{...input,...overrides},'x'),message);
 };
 check(p=>p.lots=[],/chưa có lô nhập kho/);
 check(p=>{p.stock=10000;p.lots=[];},/Thiếu dữ liệu lô/);
 check(p=>delete p.lots[0].reserved,/Dữ liệu số lượng lô không hợp lệ/);
 check(p=>{p.lots[0].reserved=p.lots[0].area;},/Tổng tồn khả dụng/);
 check(p=>p.lots.push({...p.lots[0],id:'another-lot'}),/vượt tồn khả dụng của lô/,{quantity:720001});
 check(()=>{},/Số lượng gửi|số lượng gửi/,{quantity:-1});
 const stores=seedStores();
 assert.equal(transferInputs(stores,{...input,quantity:720000},'x').quantity,720000);
});
test('explicit target ID and exact declared conversion preserve inventory value',()=>{
 const stores=seedStores(),dst=stores['hai-soc'].data.products[0];
 dst.id='OTHER-SKU';dst.code='HS-GACH';dst.unit='thùng';dst.secondaryUnit='';
 const transfer={...input,destinationProductId:dst.id,quantity:14400};
 assert.throws(()=>transferInputs(stores,{...transfer,destinationProductId:undefined},'x'),/Chọn hàng nhận/);
 assert.throws(()=>transferInputs(stores,transfer,'x'),/Xác nhận/);
 assert.throws(()=>transferInputs(stores,{...transfer,quantity:10001,confirmConversion:true},'x'),/làm tròn/);
 const plan=transferInputs(stores,{...transfer,confirmConversion:true},'x');
 assert.equal(plan.destinationCode,'HS-GACH');assert.equal(plan.receivedQuantity,10000);
 assert.equal(plan.quantity*plan.cost,plan.receivedQuantity*plan.receivedCost);
 dst.secondaryUnit='m²';dst.ratio=5000;
 assert.throws(()=>transferInputs(stores,{...transfer,confirmConversion:true},'x'),/nhất quán/);
});
test('real Dart domain copies a new SKU atomically and retains original receipt metadata',async()=>{
 const stores=seedStores(),data=stores['bay-hai'].data;
 data.stockMoves.push({id:'original',type:'Nhập kho',productId:input.productId,lot:input.lotId,supplierId:'BH-NCC',supplierName:'NCC thử'});
 const backend=new LocalState(stores),op=new Operations(backend);
 const {destinationProductId,...base}=input;
 await assert.rejects(op.previewTransfer({...base,newCode:'demo-gach-1'},actor),/đã có/);
 const p=await op.previewTransfer({...base,newCode:'HS-COPY'},actor);
 assert(!backend.state.stores['hai-soc'].data.products.some(row=>row.code==='HS-COPY'));
 await op.apply(p.id,p.digest,actor);
 const dest=backend.state.stores['hai-soc'].data;
 const row=dest.products.find(r=>r.code==='HS-COPY');
 assert.equal(row.supplier,'');assert.equal(row.lots.length,1);
 assert.equal(row.lots[0].transferOrigin.supplierId,'BH-NCC');
 assert.equal(row.lots[0].transferOrigin.receiptId,'original');
 assert.equal(dest.stockMoves.at(-1).otherProductId,input.productId);
 assert.deepEqual(dest.businessEntries,stores['hai-soc'].data.businessEntries);
});
// Isolated deterministic fake only for Node CAS/race tests. Real Dart test below.
async function fakeDomain(before,commands,actor,id){const data=structuredClone(before);for(const c of commands){const p=data.products.find(p=>p.id===c.id);if(c.type==='lot.correct'){const l=p.lots.find(l=>l.id===c.args.lotId);data.stockMoves.push({id:`move-${id}`,productId:p.id,lot:l.id,area:c.args.area-l.area,cost:l.cost});l.area=c.args.area;}else if(c.type==='stock.receive'){const a=c.args;p.lots.push({id:a.lotId,area:a.area,initialArea:a.area,cost:a.cost,reserved:0,date:a.date});data.stockMoves.push({id:`move-${id}`,productId:p.id,lot:a.lotId,area:a.area,cost:a.cost});}else if(c.type==='product.save'){if(p)Object.assign(p,c.args);else data.products.push({id:c.id,...c.args,active:true,lots:[]});}}return {data,normalizedBefore:before};}
test('transfer rejects same store, no available stock, unit mismatch, hidden target',()=>{for(const bad of [{target:'bay-hai'},{quantity:0},{quantity:720001},{lotId:'unknown'}])assert.throws(()=>transferInputs(seedStores(),{...input,...bad},'x'));for(const change of [p=>p.unit='m³',p=>p.deleted=true]){const s=seedStores();change(s['hai-soc'].data.products[0]);assert.throws(()=>transferInputs(s,input,'x'));}const s=seedStores();s['bay-hai'].data.products[0].lots[0].reserved=720000;assert.throws(()=>transferInputs(s,input,'x'));});
test('atomic two-store transfer, lost ACK, stale target and simulated disk failure (fake domain)',async()=>{const backend=new LocalState(seedStores()),op=new Operations(backend,{calculate:fakeDomain});const before=hash(backend.state.stores);const p=await op.previewTransfer(input,actor);assert.equal(hash(backend.state.stores),before);const stale=await op.previewTransfer(input,actor);backend.beforePersist=()=>{throw Error('disk full');};await assert.rejects(op.apply(p.id,p.digest,actor),/disk full/);assert.equal(hash(backend.state.stores),before);backend.beforePersist=undefined;const receipt=await op.apply(p.id,p.digest,actor);assert.deepEqual(await op.apply(p.id,p.digest,actor),receipt);assert.equal(backend.state.stores['bay-hai'].data.products[0].lots[0].area,710000);assert.equal(backend.state.stores['hai-soc'].data.products[0].lots.at(-1).area,10000);assert.equal(backend.state.stores['hai-soc'].data.stockMoves.at(-1).type,'Nhận chuyển kho');assert.equal(backend.state.stores['bay-hai'].data.orders[0].total,338000);await assert.rejects(op.apply(stale.id,stale.digest,actor),e=>e.status===409);await assert.rejects(op.undo(p.id,actor,'Không hoàn tác mù'),/nhiều cửa hàng/);});
test('transfer refuses unexpected domain changes',async()=>{const backend=new LocalState(seedStores()),op=new Operations(backend,{calculate:async(...a)=>{const result=await fakeDomain(...a);result.data.products[0].price++;return result;}});await assert.rejects(op.previewTransfer(input,actor),/danh mục/);});
test('CSV quoted text, BOM and separator, rejects extra columns or unsafe numbers',()=>{const csv='\uFEFFMã hàng;Tên hàng;Đơn vị chính;Quy đổi;Giá bán;Ngưỡng tồn\r\nA;"Gạch; ""x""";m²;1,44;120000;0';const [row]=importRows(csv);assert.equal(row.name,'Gạch; "x"');assert.equal(row.ratio,14400);assert.equal(row.price,120000);assert.throws(()=>importRows(csv.replace('120000','1.200')));assert.throws(()=>parseCsv('a,b\n"x'));assert.throws(()=>importRows(csv.replace('Ngưỡng tồn','Tồn kho')));});
test('catalog import only adds or updates matching active codes and refuses unit changes',async()=>{const data=seedStores()['bay-hai'].data;const base={code:'NEW',name:'Gạch mới',unit:'m²',secondaryUnit:'thùng',ratio:14400,price:123000,minimum:0};assert.equal(catalogImportCommands(data,[base],'create','Nhập thử danh mục',()=> 'new')[0].id,'new');assert.throws(()=>catalogImportCommands(data,[base,{...base,code:'new'}],'both','Nhập thử danh mục',()=> 'new'));assert.throws(()=>catalogImportCommands(data,[{...base,code:'DEMO-GACH-1',ratio:0}],'update','Nhập thử danh mục',()=> 'new'));const b=new LocalState(seedStores()),o=new Operations(b,{calculate:fakeDomain});const p=await o.previewImport({store:'bay-hai',rows:[base],mode:'create',reason:'Nhập thử danh mục'},actor);await o.apply(p.id,p.digest,actor);assert.equal(b.state.stores['bay-hai'].data.products.at(-1).lots.length,0);});
test('related documents remain visible; sales period is Vietnam timezone and excludes held/cancelled',()=>{const data=seedStores()['bay-hai'].data;assert.equal(relatedProduct(data,'DEMO-GACH-1').orders.length,1);assert(!relatedProduct(data,'DEMO-GACH-2').hasHistory);const a=salesReport([{id:'1',value:{at:'2026-11-23T18:00:00Z',status:'Đã bán',total:100}},{id:'2',value:{at:'2026-11-24T00:00:00Z',status:'Giữ hàng',total:900}},{id:'3',value:{at:'2026-11-24T00:00:00Z',status:'Đã hủy',total:700}}],'2026-11-24','2026-11-24');assert.equal(a.total,100);assert.equal(a.held,1);assert.equal(a.other,1);assert.equal(salesReport([{value:{status:'Đã bán',total:20}}],'2026-11-24','2026-11-24').total,null);});
test('automatic backup checks hash, never overwrites state or same-day file, refuses unsafe path',async t=>{const dir=await mkdtemp(join(tmpdir(),'vlxd-daily-'));t.after(()=>rm(dir,{recursive:true,force:true}));const file=join(dir,'state.json'),out=join(dir,'out'),b=new LocalState(seedStores(),{file});await b.atomic(()=>true);const before=await readFile(file);const now=new Date('2026-11-24T10:00:00Z');assert.equal((await dailyBackup(file,out,now)).status,'saved');assert.equal((await dailyBackup(file,out,now)).status,'exists');assert.deepEqual(await readFile(file),before);const [name]=await listDaily(out);assert.equal(name,'vlxd-demo-2026-11-24.json');verifyBackup(await readDaily(out,name));await assert.rejects(readDaily(out,'../state.json'));await writeFile(file,'{}');await assert.rejects(dailyBackup(file,out,new Date('2026-11-25T10:00:00Z')));});
test('real Dart domain: move inventory both directions, preserve historic invoice, exclude transfer from purchases',async()=>{const backend=new LocalState(seedStores()),op=new Operations(backend),before=structuredClone(backend.state.stores['bay-hai'].data.orders);const p=await op.previewTransfer(input,actor);await op.apply(p.id,p.digest,actor);const dest=backend.state.stores['hai-soc'].data.products[0];assert.equal(dest.lots.at(-1).area,10000);assert.equal(dest.lots.at(-1).cost,90000);assert.deepEqual(backend.state.stores['bay-hai'].data.orders,before);const totals=await op.overview('hai-soc',actor);assert.equal(totals.financials.purchases,0);const reverse=await op.previewTransfer({...input,source:'hai-soc',target:'bay-hai',lotId:p.transfer.destinationLotId,productId:dest.id,destinationProductId:input.productId},actor);await op.apply(reverse.id,reverse.digest,actor);assert.equal(backend.state.stores['bay-hai'].data.products[0].lots.reduce((a,b)=>a+b.area,0),720000);assert.equal(backend.state.stores['hai-soc'].data.products[0].lots.reduce((a,b)=>a+b.area,0),144000);});
import {localProfiles,ProfileOperations} from '../profile-admin.mjs';
test('demo profile management stores only permissions, refuses last owner and stale edits, retry idempotent',async()=>{const backend=new LocalState(seedStores()),adapter=localProfiles(backend),p=new ProfileOperations(adapter),store='bay-hai',rows=await adapter.list(store),owner=rows[0],sales=rows[1];const args={store,displayName:'Nhân viên mới',role:'sales',active:false,reason:'Kiểm tra khóa cửa hàng'};await assert.rejects(p.preview({...args,id:owner.id},actor),/chủ cửa hàng cuối/);const a=await p.preview({...args,id:sales.id},actor),b=await p.preview({...args,id:sales.id},actor);await assert.rejects(p.apply({id:a.id,digest:a.digest,confirm:true},{uid:'other'}),e=>e.status===403);const receipt=await p.apply({id:a.id,digest:a.digest,confirm:true},actor);assert.deepEqual(await p.apply({id:a.id,digest:a.digest,confirm:true},actor),receipt);assert.equal((await adapter.list(store))[1].active,false);await assert.rejects(p.apply({id:b.id,digest:b.digest,confirm:true},actor),e=>e.status===409);const add=await p.preview({...args,active:true},actor);await p.apply({id:add.id,digest:add.digest,confirm:true},actor);assert.equal((await adapter.list(store)).length,3);assert.equal((await adapter.list('hai-soc')).length,2);assert.equal((await adapter.history(store)).length,2);});
