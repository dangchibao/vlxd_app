import { test } from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { request as httpRequest } from 'node:http';
import { Operations } from '../operations.mjs';
import { LocalState, hash } from '../state.mjs';
import { seedStores, demoAdapter } from '../demo.mjs';
import { COPY_FIELDS, ApiError } from '../core.mjs';
import { createAdminServer } from '../server.mjs';
import { scaledQuantity } from '../public/form-ui.js';
const actor={uid:'test-admin'};
const input={source:'bay-hai',target:'hai-soc',scope:'all',fields:[...COPY_FIELDS],strategy:'skip'};
const jobArgs={...input,reason:'Sao chép thử nghiệm',chunkSize:1};
test('copy whole catalogue preview uses a bounded selection, excludes hidden and deleted products',async()=>{
  const stores=seedStores(),p=stores['bay-hai'].data.products[1];
  for(let n=0;n<120;n++)stores['bay-hai'].data.products.push({...structuredClone(p),id:`SKU-${n}`,code:`SKU-${n}`});
  stores['bay-hai'].data.products.push({...structuredClone(p),id:'HIDDEN',code:'HIDDEN',archivedFromLists:true});
  stores['bay-hai'].data.products.push({...structuredClone(p),id:'DELETED',code:'DELETED',deleted:true});
  const b=new LocalState(stores),o=new Operations(b),before=hash(b.state.stores);
  const preview=await o.previewCopy(input);
  assert.equal(preview.count,122);assert.equal(preview.rows.filter(x=>x.status==='create').length,121);
  assert(!preview.rows.some(x=>['HIDDEN','DELETED'].includes(x.sourceId)));
  assert.equal(preview.digest,(await o.previewCopy(input)).digest);
  assert.equal(hash(b.state.stores),before);
  const j=await o.createCopyJob({...jobArgs,previewDigest:preview.digest},actor);assert.equal(j.ids.length,122);
  assert.equal(hash(b.state.stores),before);
});
test('stale or changed copy preview cannot create a job',async()=>{
  const b=new LocalState(seedStores()),o=new Operations(b),preview=await o.previewCopy(input);
  await assert.rejects(o.createCopyJob({...jobArgs,strategy:'update',previewDigest:preview.digest},actor),e=>e.code==='COPY_PREVIEW_CHANGED');
  await b.atomic(state=>{state.stores['hai-soc'].data.products[0].price++;state.stores['hai-soc'].meta.revision++;});
  await assert.rejects(o.createCopyJob({...jobArgs,previewDigest:preview.digest},actor),e=>e.code==='COPY_PREVIEW_CHANGED');
  assert.equal((await b.list('jobs')).length,0);
});
test('copy job creation is idempotent across lost ACK and concurrent requests',async()=>{
  const b=new LocalState(seedStores()),o=new Operations(b),preview=await o.previewCopy(input),args={...jobArgs,previewDigest:preview.digest};
  const [one,two]=await Promise.all([o.createCopyJob(args,actor),o.createCopyJob(args,actor)]);assert.equal(one.id,two.id);
  await b.atomic(state=>{state.stores['hai-soc'].meta.revision++;});
  assert.equal((await o.createCopyJob(args,actor)).id,one.id);assert.equal((await b.list('jobs')).length,1);
});
test('sandbox HTTP requires reviewed digest; external document navigation is allowed, API origin stays blocked',async t=>{
  const b=new LocalState(seedStores()),server=createAdminServer({adapter:demoAdapter({backend:b}),demo:true});server.listen(0,'127.0.0.1');await once(server,'listening');t.after(()=>new Promise(resolve=>server.close(resolve)));
  const base=`http://127.0.0.1:${server.address().port}`,headers={Authorization:'Bearer demo',Origin:base,'Content-Type':'application/json'};
  const post=(path,body)=>fetch(base+path,{method:'POST',headers,body:JSON.stringify(body)});
  assert.equal((await post('/api/admin/jobs',jobArgs)).status,400);
  assert.equal((await post('/api/admin/jobs',{...jobArgs,accepted:true})).status,400);
  const response=await post('/api/admin/copy/preview',input);assert.equal(response.status,200);const preview=await response.json();
  assert.equal((await post('/api/admin/jobs',{...jobArgs,accepted:true,previewDigest:'0'.repeat(64)})).status,409);
  assert.equal((await post('/api/admin/jobs',{...jobArgs,accepted:true,previewDigest:preview.digest})).status,200);
  const navigation={'sec-fetch-site':'cross-site','sec-fetch-mode':'navigate','sec-fetch-dest':'document'};
  const navigationStatus=await new Promise((resolve,reject)=>{const req=httpRequest(base+'/?utm_source=chatgpt.com',{headers:navigation},res=>{res.resume();resolve(res.statusCode);});req.on('error',reject);req.end();});
  assert.equal(navigationStatus,200);
  assert.equal((await fetch(base+'/api/session',{headers:{...navigation,Authorization:'Bearer demo'}})).status,403);
  assert.equal((await fetch(base+'/',{headers:{Origin:'https://evil.example'}})).status,403);
  assert.equal((await fetch(base+'/form-ui.js')).status,200);
});
test('overview shows counts only when Dart unavailable, without fabricated money',async()=>{
  const b=new LocalState(seedStores()),o=new Operations(b,{calculate:async()=>{throw new ApiError(503,'DART_UNAVAILABLE','SDK missing');}});
  const result=await o.overview('bay-hai',actor);assert.equal(result.counts.products,2);assert.equal(result.financials,null);assert.match(result.financialsUnavailable,/Dart/);
});
test('scaled quantity conversion is exact and rejects unsafe numbers and ambiguous grouping',()=>{
  assert.equal(scaledQuantity('1,5001'),15001);assert.equal(scaledQuantity('0.0001'),1);assert.equal(scaledQuantity('10'),100000);assert.equal(scaledQuantity('0'),0);
  for(const value of ['1,000.50','1.12345','-1','1e3','','9007199254740992'])assert.throws(()=>scaledQuantity(value));
});
test('checkpoint uses actual resulting revision for a no-change chunk (isolated fake domain)',async()=>{
  const b=new LocalState(seedStores());
  const o=new Operations(b,{calculate:async data=>({data:structuredClone(data),normalizedBefore:structuredClone(data),result:[],beforeBooks:{},afterBooks:{}})});
  const j=await o.createCopyJob({...jobArgs,scope:'selected',ids:['DEMO-GACH-1']},actor);
  const done=await o.stepCopy(j.id,0,actor);assert.equal(done.job.status,'done');assert.equal(done.job.targetMeta.revision,(await b.snapshots(['hai-soc']))['hai-soc'].meta.revision);
});
test('copy chunk rejects a changed reviewed row even without a revision increment',async()=>{
  const b=new LocalState(seedStores()),o=new Operations(b,{calculate:async()=>{throw new Error('must not call domain');}});
  const select={...input,scope:'selected',ids:['DEMO-GACH-2']};
  const p=await o.previewCopy(select),j=await o.createCopyJob({...select,reason:'Kiểm tra bản ghi',previewDigest:p.digest},actor);
  await b.atomic(state=>{state.stores['bay-hai'].data.products[1].name='Chỉnh ngoài revision';});
  await assert.rejects(o.stepCopy(j.id,0,actor),error=>error.code==='COPY_ROW_CHANGED');
  assert.equal((await b.list('operations')).length,0);
});
test('inactive source creation keeps planned state; hidden destination updates are blocked',async()=>{
  const stores=seedStores();stores['bay-hai'].data.products[1].active=false;
  const b=new LocalState(stores);let commands;
  const o=new Operations(b,{calculate:async(data,c)=>{commands=c;return {data:structuredClone(data),normalizedBefore:structuredClone(data),result:[],beforeBooks:{},afterBooks:{}};}});
  const select={...input,scope:'selected',ids:['DEMO-GACH-2']};
  const p=await o.previewCopy(select),j=await o.createCopyJob({...select,reason:'Sao chép hàng đã ngừng',previewDigest:p.digest},actor);
  await o.stepCopy(j.id,0,actor);assert.deepEqual(commands.map(row=>row.type),['product.save','product.archive']);
  await b.atomic(state=>{state.stores['hai-soc'].data.products[0].deleted=true;});
  const conflict=await o.previewCopy({...input,scope:'selected',ids:['DEMO-GACH-1'],strategy:'update'});
  assert.equal(conflict.rows[0].status,'conflict');
});
