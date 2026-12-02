import test from 'node:test';import assert from 'node:assert/strict';
import {createGateway} from './gateway.mjs';import {PrivilegedRestSandbox} from '../super_admin/privileged-rest.mjs';import {seedStores} from '../super_admin/demo.mjs';import {ApiError} from '../super_admin/core.mjs';import {clone,hash,assertFreshPlan} from '../super_admin/state.mjs';
const origin='http://127.0.0.1:8798', authBase='http://127.0.0.1:9099/identitytoolkit.googleapis.com';
// The fetch double exercises actual REST request shapes and version preconditions;
// it is not a substitute for the real Firestore emulator integration below.
function fixture(profileAdapter,inject){const docs=new Map(),base='http://127.0.0.1:8080/v1/projects/demo-vlxd-superadmin/databases/(default)/documents',root=base.split('/v1/')[1];let tick=0;const stamp=()=>new Date(Date.UTC(2026,0,1)+ ++tick*1000).toISOString();const enc=x=>x===null?{nullValue:null}:typeof x==='string'?{stringValue:x}:typeof x==='boolean'?{booleanValue:x}:typeof x==='number'?{integerValue:String(x)}:Array.isArray(x)?{arrayValue:{values:x.map(enc)}}:{mapValue:{fields:fields(x)}};const fields=x=>Object.fromEntries(Object.entries(x).map(([k,v])=>[k,enc(v)]));const insert=(path,x)=>{const name=root+'/'+path;docs.set(name,{name,fields:fields(x),updateTime:stamp()});};for(const [store,snap] of Object.entries(seedStores())){insert(`stores/${store}/meta/state`,snap.meta);for(const [coll,rows] of Object.entries(snap.data))if(Array.isArray(rows))for(const value of rows)insert(`stores/${store}/${coll}/${value.id}`,{value,revision:1});}
 const fetcher=async(url,opts)=>{const injected=inject?.(url,opts);if(injected)return injected;assert(url.startsWith(base));assert.equal(opts.headers.Authorization,'Bearer owner');const suffix=url.slice(base.length),b=opts.body?JSON.parse(opts.body):null;const name=root+suffix;const ok=x=>Response.json(x);const conflict=()=>Response.json({error:{status:'FAILED_PRECONDITION'}},{status:400});if(suffix.endsWith(':runQuery')){const prefix=name.slice(0,-9)+'/'+b.structuredQuery.from[0].collectionId+'/';return ok([...docs.values()].filter(d=>d.name.startsWith(prefix)&&!d.name.slice(prefix.length).includes('/')).sort((a,b)=>a.name.localeCompare(b.name)).slice(0,b.structuredQuery.limit).map(document=>({document})));}if(suffix===':beginTransaction')return ok({transaction:'fake-transaction'});if(suffix===':batchGet')return ok(b.documents.map(n=>docs.has(n)?{found:docs.get(n)}:{missing:n}));if(suffix===':rollback')return ok({});if(suffix===':commit'){for(const w of b.writes){const d=docs.get(w.update?.name??w.delete),p=w.currentDocument;if(p?.exists!==undefined&&p.exists!==!!d||p?.updateTime&&p.updateTime!==d?.updateTime)return conflict();}for(const w of b.writes){if(w.delete)docs.delete(w.delete);else docs.set(w.update.name,{...clone(w.update),updateTime:stamp()});}return ok({writeResults:b.writes.map(()=>({updateTime:stamp()}))});}const d=docs.get(name);return d?ok(d):new Response('{}',{status:404});};
 const backend=new PrivilegedRestSandbox({host:'127.0.0.1:8080',fetcher});const authenticate=async token=>{if(!['a','b','old'].includes(token))throw new ApiError(403,'ACCESS_DENIED','Denied');return{uid:token,authTime:Math.floor(Date.now()/1000)-(token==='old'?600:0)};};const calculate=async(data,commands)=>{const next=clone(data);for(const c of commands){assert.equal(c.type,'product.save');Object.assign(next.products.find(p=>p.id===c.id),c.args);}return{data:next,normalizedBefore:data,result:[],beforeBooks:{},afterBooks:{},summary:{}};};const gateway=createGateway({backend,authenticate,calculate,origin,authBase,apiKey:'fake',profileAdapter});const req=async(path,b,token='a',from=origin)=>gateway(new Request(origin+'/api/'+path,{method:b===undefined?'GET':'POST',headers:{...(token?{Authorization:'Bearer '+token}:{}),...(b===undefined?{}:{'Content-Type':'application/json',Origin:from})},...(b===undefined?{}:{body:JSON.stringify(b)})}));return{backend,req,docs};}
const command=price=>({store:'bay-hai',commands:[{type:'product.save',id:'DEMO-GACH-1',args:{price},reason:'Sửa giá hàng nhập nhầm'}]});
test('unified gateway rejects anonymous, wrong account, stale auth, wrong origin and generic mutation',async()=>{const {req}=fixture();assert.equal((await req('stores/bay-hai/products',undefined,null)).status,401);assert.equal((await req('stores/bay-hai/products',undefined,'wrong')).status,403);assert.equal((await req('admin/preview',command(100),'old')).status,403);assert.equal((await req('admin/preview',command(100),'a','https://wrong.test')).status,403);assert.equal((await req('stores/bay-hai/products',{})).status,404);});
test('unified gateway commits a reviewed operation through REST adapter; receipt, snapshot, no duplicate; other store unchanged',async()=>{const {req,backend}=fixture();const p=await req('admin/preview',command(123000));assert.equal(p.status,200);const plan=await p.json();assert.equal((await req(`admin/plans/${plan.id}/apply`,{digest:plan.digest})).status,400);assert.equal((await req(`admin/plans/${plan.id}/apply`,{digest:plan.digest,accepted:true},'b')).status,403);const apply={digest:plan.digest,accepted:true};const r=await req(`admin/plans/${plan.id}/apply`,apply);assert.equal(r.status,200);const receipt=await r.json();assert.equal(receipt.afterMeta['bay-hai'].revision,2);assert.equal(receipt.afterMeta['bay-hai'].adminEpoch,1);assert.deepEqual(await (await req(`admin/plans/${plan.id}/apply`,apply)).json(),receipt);const snaps=await backend.snapshots(['bay-hai','hai-soc']);assert.equal(snaps['bay-hai'].data.products[0].price,123000);assert.equal(snaps['hai-soc'].data.products[0].price,110000);assert.equal(snaps['bay-hai'].data.audit.length,1);assert.equal(snaps['bay-hai'].meta.adminEpoch,1);assert.equal(snaps['hai-soc'].meta.adminEpoch,0);assert.deepEqual(await backend.get('plans',plan.id),plan);});
test('stale preview and altered digest fail without partial writes',async()=>{const {req,backend}=fixture();const p1=await(await req('admin/preview',command(130000))).json(),p2=await(await req('admin/preview',command(140000))).json();assert.equal((await req(`admin/plans/${p1.id}/apply`,{digest:'tampered',accepted:true})).status,403);assert.equal((await req(`admin/plans/${p2.id}/apply`,{digest:p2.digest,accepted:true})).status,200);assert.equal((await req(`admin/plans/${p1.id}/apply`,{digest:p1.digest,accepted:true})).status,409);assert.equal((await backend.snapshots(['bay-hai']))['bay-hai'].data.products[0].price,140000);});

test('epoch-only conflict rejects reviewed plan even if revision is unchanged',async()=>{const {req,backend,docs}=fixture();const plan=await(await req('admin/preview',command(130000))).json();const meta=docs.get(backend.name(['stores','bay-hai','meta','state']));meta.fields.adminEpoch={integerValue:'9'};const r=await req(`admin/plans/${plan.id}/apply`,{digest:plan.digest,accepted:true});assert.equal(r.status,409);const snap=(await backend.snapshots(['bay-hai']))['bay-hai'];assert.equal(snap.meta.adminEpoch,9);assert.equal(snap.meta.revision,1);assert.equal(snap.data.audit.length,0);});

 test('profile routes require reviewed changes and protect system identities',async()=>{
 const rows=[],history=[];const adapter={mode:'emulator',list:async()=>clone(rows),history:async()=>clone(history),resolve:async(email)=>email==='system@example.test'?'b':'employee',protected:id=>['a','b'].includes(id),commit:async plan=>{rows.push(plan.after);history.push(plan);return plan;}};
 const {req}=fixture(adapter);const input={store:'bay-hai',email:'employee@example.test',displayName:'Nhân viên mẫu',role:'sales',active:true,reason:'Cấp quyền cho nhân viên mẫu'};
 assert.equal((await req('admin/profiles?store=bay-hai',undefined,null)).status,401);
 assert.equal((await req('admin/profiles/preview',input,'old')).status,403);
 assert.equal((await req('admin/profiles/preview',{...input,email:'system@example.test'})).status,422);
 const response=await req('admin/profiles/preview',input);assert.equal(response.status,200);const plan=await response.json();assert.equal(rows.length,0);
 assert.equal((await req('admin/profiles/apply',{id:plan.id,digest:plan.digest,confirm:true},'b')).status,403);
 assert.equal((await req('admin/profiles/apply',{id:plan.id,digest:plan.digest,confirm:false})).status,403);
 assert.equal((await req('admin/profiles/apply',{id:plan.id,digest:plan.digest,confirm:true})).status,200);
 assert.equal((await(await req('admin/profiles?store=bay-hai')).json()).rows[0].role,'sales');
 });

 test('freshness bounds and malformed timestamps',()=>{const now=Date.now();for(const at of [undefined,'invalid',new Date(now-300001).toISOString(),new Date(now+30001).toISOString()])assert.throws(()=>assertFreshPlan({at},now),e=>e.code==='PLAN_EXPIRED');for(const offset of [-300000,0,30000])assert.doesNotThrow(()=>assertFreshPlan({at:new Date(now+offset).toISOString()},now));});
 test('expired preview rejected before mutation; successful receipt survives preview expiry',async()=>{
  const {req,backend,docs}=fixture();
  const expire=plan=>{const updated={...plan,at:new Date(Date.now()-600000).toISOString()};delete updated.digest;updated.digest=hash(updated);const root=backend.name(['superAdminControlPlans',plan.id]);docs.get(root).fields.sha256={stringValue:hash(updated)};docs.get(root+'/chunks/0').fields.text={stringValue:JSON.stringify(updated)};return updated;};
  const first=await(await req('admin/preview',command(123000))).json();const expired=expire(first);
  const r=await req(`admin/plans/${first.id}/apply`,{digest:expired.digest,accepted:true});assert.equal(r.status,409);assert.equal((await r.json()).code,'PLAN_EXPIRED');assert.equal((await backend.snapshots(['bay-hai']))['bay-hai'].data.audit.length,0);
  const fresh=await(await req('admin/preview',command(124000))).json();const applied=await req(`admin/plans/${fresh.id}/apply`,{digest:fresh.digest,accepted:true});assert.equal(applied.status,200);const receipt=await applied.json();
  // Advance wall time after committing, leaving the plan/digest untouched.
  const clock=Date.now;try{Date.now=()=>clock()+600000;const retry=await req(`admin/plans/${fresh.id}/apply`,{digest:fresh.digest,accepted:true});assert.equal(retry.status,200);assert.deepEqual(await retry.json(),receipt);}finally{Date.now=clock;}
 });

test('supplier groups and reviewed rename retain lots, prices and other store; stale selection rejected',async()=>{
 const {req,backend}=fixture();const before=await backend.snapshots(['bay-hai','hai-soc']);
 const groupResponse=await req('admin/suppliers?store=bay-hai');assert.equal(groupResponse.status,200);const {meta,groups}=await groupResponse.json();assert.equal(groups[0].rows.length,2);
 const input={store:'bay-hai',from:groups[0].name,to:'Nhà cung cấp mới',ids:[groups[0].rows[0].id],reason:'Sửa tên nhà cung cấp',selectionMeta:meta};
 for(const change of [{ids:[]},{ids:['nonexistent']},{from:'wrong'},{to:groups[0].name},{reason:'sai'},{selectionMeta:{...meta,revision:0}}])assert((await req('admin/suppliers/preview',{...input,...change})).status>=400);
 const reviewed=await req('admin/suppliers/preview',input);assert.equal(reviewed.status,200);const plan=await reviewed.json();assert.equal(plan.changes.length,1);
 assert.deepEqual(plan.changes[0].after,{...plan.changes[0].before,supplier:input.to});assert.deepEqual(await backend.snapshots(['bay-hai','hai-soc']),before);
 const result=await req('admin/plans/'+plan.id+'/apply',{digest:plan.digest,accepted:true});assert.equal(result.status,200);
 const after=await backend.snapshots(['bay-hai','hai-soc']);assert.deepEqual(after['hai-soc'],before['hai-soc']);assert.deepEqual(after['bay-hai'].data.orders,before['bay-hai'].data.orders);assert.deepEqual(after['bay-hai'].data.stockMoves,before['bay-hai'].data.stockMoves);
 assert.equal((await req('admin/suppliers/preview',input)).status,409);
});

test('undo rejects a concurrent change between checked snapshot and undo preview',async()=>{
 const {req,backend}=fixture();const p=await(await req('admin/preview',command(123000))).json();assert.equal((await req('admin/plans/'+p.id+'/apply',{digest:p.digest,accepted:true})).status,200);
 const snapshots=backend.snapshots.bind(backend);let reads=0;
 backend.snapshots=async stores=>{const result=await snapshots(stores);if(++reads===2)result['bay-hai'].data.products[0].note='Concurrent edit outside revision';return result;};
 const response=await req('admin/undo/'+p.id,{reason:'Hoàn tác giá nhập nhầm'});assert.equal(response.status,409);assert.equal((await response.json()).code,'UNDO_ROW_CONFLICT');
});


test('profile history failure does not hide authorized account list or fabricate empty history',async()=>{
 const rows=[{id:'staff',displayName:'Staff',role:'sales',active:true}];
 for(const history of [async()=>{throw Error('secret detail must not leak');},async()=>[null],async()=>{throw new ApiError(503,'REST_IAM_DENIED','IAM unavailable');}]){
  const {req}=fixture({mode:'emulator',list:async()=>rows,history});
  const response=await req('admin/profiles?store=hai-soc');assert.equal(response.status,200);
  const data=await response.json();assert.deepEqual(data.rows,rows);assert.equal(data.history,null);assert(data.historyError.code);assert(!JSON.stringify(data).includes('secret detail'));
  assert.equal((await req('admin/profiles?store=invalid')).status,400);
 }
});
test('profile list failure remains a real read error, not a successful empty account list',async()=>{
 const {req}=fixture({mode:'emulator',list:async()=>{throw Error('private stack');},history:async()=>[]});
 const response=await req('admin/profiles?store=bay-hai');assert.equal(response.status,500);const data=await response.json();assert.equal(data.code,'READ_FAILED');assert(!JSON.stringify(data).includes('private stack'));assert(!Object.hasOwn(data,'rows'));
});
test('doctor tolerates malformed legacy children and reports them without changing either store',async()=>{
 const {req,backend,docs}=fixture();
 const product=docs.get(backend.name(['stores','bay-hai','products','DEMO-GACH-1']));
 product.fields.value.mapValue.fields.lots.arrayValue.values.push({nullValue:null});
 const order=[...docs.values()].find(x=>x.name.startsWith(backend.name(['stores','bay-hai','orders'])+'/'));
 assert(order);const fields=order.fields.value.mapValue.fields;fields.lines={arrayValue:{values:[{nullValue:null}]}};fields.payments={arrayValue:{values:[{nullValue:null}]}};
 const before=clone([...docs.entries()]);const r=await req('admin/doctor?store=bay-hai');assert.equal(r.status,200,await r.clone().text());const data=await r.json();assert(data.issues.some(x=>x.collection==='products'));assert(data.issues.some(x=>x.collection==='orders'));assert.deepEqual([...docs.entries()],before);
});
test('Firestore network, timeout and IAM errors are typed; doctor does not report a false success',async()=>{
 for(const [inject,status,code] of [[()=>{throw new TypeError('private transport detail');},502,'REST_NETWORK_FAILED'],[()=>{throw new DOMException('private detail','TimeoutError');},504,'REST_TIMEOUT'],[()=>Response.json({error:{status:'PERMISSION_DENIED'}},{status:403}),503,'REST_IAM_DENIED']]){
  const {req}=fixture(undefined,inject);const r=await req('admin/doctor?store=hai-soc');assert.equal(r.status,status);const body=await r.json();assert.equal(body.code,code);assert(!JSON.stringify(body).includes('private'));assert(!Object.hasOwn(body,'issues'));
 }
});
