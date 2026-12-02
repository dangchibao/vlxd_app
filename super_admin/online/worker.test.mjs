import {test} from 'node:test';import assert from 'node:assert/strict';import {createWorker} from './public/_worker.js';
const base='https://vlxd-admin.pages.dev',uid='test-admin',now=Math.floor(Date.now()/1000),uid2='test-admin-two',email2='second@example.com',env={ADMIN_ACCOUNTS:JSON.stringify([{uid,email:'admin@accounts.bayhai.invalid'},{uid:uid2,email:email2}]),FIREBASE_API_KEY:'AIza'+'0'.repeat(35),ASSETS:{fetch:async()=>new Response('HTML')}};
const claims={sub:uid,aud:'vlxd-bay-hai',iss:'https://securetoken.google.com/vlxd-bay-hai',auth_time:now-5,exp:now+300};
const token=(c=claims)=>'header.'+Buffer.from(JSON.stringify(c)).toString('base64url')+'.signature';
const auth={localId:uid,email:'admin@accounts.bayhai.invalid',validSince:String(now-10)};
const val=n=>({integerValue:String(n)});const str=n=>({stringValue:n});const doc=(id)=>({name:`projects/vlxd-bay-hai/databases/(default)/documents/stores/bay-hai/products/${id}`,fields:{revision:val(2),value:{mapValue:{fields:{id:str(id),code:str(id),name:str('Test'),lots:{arrayValue:{values:[]}}}}}}});
function fixture({account=auth,authStatus=200,denyStore=false,stale=false}={}){let reads=0;const calls=[];const f=async(url,options)=>{calls.push({url,options});if(url.includes('identitytoolkit'))return Response.json({users:[account]},{status:authStatus});if(denyStore)return Response.json({}, {status:403});if(url.endsWith('/meta/state'))return Response.json({fields:{revision:val(stale?++reads:2),generation:str('g')}});if(url.endsWith(':runQuery'))return Response.json([{document:doc('A')},{document:doc('B')}]);if(url.endsWith(':runAggregationQuery'))return Response.json([{result:{aggregateFields:{n:val(2)}}}]);if(url.endsWith('/A'))return Response.json(doc('A'));throw Error('unexpected route '+url);};return {worker:createWorker(f),calls};}
const req=(p,{t=token(),method='GET',o,host=base}={})=>new Request(host+p,{method,headers:{...(t?{Authorization:'Bearer '+t}:{}),...(o?{Origin:o}:{})}});
test('public config has no UID or secret; asset has no-store and CSP',async()=>{const {worker,calls}=fixture();const r=await worker.fetch(req('/api/config',{t:''}),env);const b=await r.json();assert.equal(b.readOnly,true);assert.equal(b.uid,undefined);assert.equal(b.ADMIN_UID,undefined);assert.equal(calls.length,0);const a=await worker.fetch(req('/'),env);assert.equal(a.headers.get('Cache-Control'),'no-store');assert.match(a.headers.get('Content-Security-Policy'),/frame-ancestors 'none'/);});
test('missing/other/expired token, spoofed origin, write rejected before network',async()=>{const {worker,calls}=fixture();for(const [r,status] of [[req('/api/session',{t:''}),401],[req('/api/session',{t:token({...claims,sub:'other'})}),403],[req('/api/session',{t:token({...claims,exp:now-1})}),403],[req('/api/session',{o:'https://evil.test'}),403],[req('/api/session',{host:'https://evil.test'}),403],[req('/api/admin/preview',{method:'POST'}),405]])assert.equal((await worker.fetch(r,env)).status,status);assert.equal(calls.length,0);});
test('Google must validate exact account and revocation timestamp',async()=>{for(const o of [{authStatus:400},{account:{...auth,disabled:true}},{account:{...auth,localId:'other'}},{account:{...auth,validSince:String(now)}},{account:{...auth,validSince:undefined}}]){const {worker,calls}=fixture(o);assert.equal((await worker.fetch(req('/api/session'),env)).status,403);assert.equal(calls.length,1);}const {worker}=fixture();assert.equal((await worker.fetch(req('/api/session'),env)).status,200);});
test('pagination, cursor, Firestore user token and projected fields',async()=>{const {worker,calls}=fixture();const r=await worker.fetch(req('/api/stores/bay-hai/products?limit=1&after=PREV'),env);assert.equal(r.status,200);const b=await r.json();assert.equal(b.next,'A');assert.equal(b.rows[0].value.name,'Test');const q=calls.find(x=>x.url.endsWith(':runQuery'));const body=JSON.parse(q.options.body).structuredQuery;assert.equal(body.startAt.before,false);assert.equal(body.limit,2);assert.match(body.startAt.values[0].referenceValue,/products\/PREV$/);assert.equal(q.options.headers.Authorization,'Bearer '+token());assert(!body.select.fields.some(f=>f.fieldPath==='value.images'));});
test('overview uses actual aggregation not invented money, detail uses allowlisted path',async()=>{const {worker,calls}=fixture();let r=await worker.fetch(req('/api/stores/bay-hai/overview'),env);assert.equal(r.status,200);const b=await r.json();assert.equal(b.counts.products,2);assert.equal(b.financials,null);r=await worker.fetch(req('/api/stores/bay-hai/products/A'),env);assert.equal(r.status,200);assert.equal((await r.json()).id,'A');assert.equal((await worker.fetch(req('/api/stores/other/products/A'),env)).status,400);assert.equal((await worker.fetch(req('/api/stores/bay-hai/unknown/A'),env)).status,400);assert.equal((await worker.fetch(req('/api/stores/bay-hai/products/A%2FB'),env)).status,400);assert(!calls.some(x=>x.url.includes(':commit')||x.options.method==='PATCH'));});
test('stale snapshot or no store permission rejected',async()=>{for(const [opts,status] of [[{stale:true},409],[{denyStore:true},403]]){const {worker}=fixture(opts);assert.equal((await worker.fetch(req('/api/stores/bay-hai/products'),env)).status,status);}});

test('both approved UID/email pairs authenticate with their own identity; swapped email or UID rejected',async()=>{
  for(const [id,email] of [[uid,auth.email],[uid2,email2]]){
    const {worker,calls}=fixture({account:{...auth,localId:id,email}});
    const r=await worker.fetch(req('/api/session',{t:token({...claims,sub:id})}),env);
    assert.equal(r.status,200);assert.equal((await r.json()).uid,id);assert.equal(calls.length,1);
  }
  for(const account of [{...auth,localId:uid2,email:auth.email},{...auth,localId:uid,email:email2}]){
    const {worker}=fixture({account});assert.equal((await worker.fetch(req('/api/session',{t:token({...claims,sub:uid2})}),env)).status,403);
  }
});
test('malformed or ambiguous administrator config fails closed; config does not publish allowlist',async()=>{
  const {worker,calls}=fixture();
  for(const config of [undefined,'{}','[]','[{"uid":"a","email":"a@b.com"},{"uid":"a","email":"c@d.com"}]','[{"uid":"a","email":"a@b.com"},{"uid":"b","email":"A@b.com"}]']){
    assert.equal((await worker.fetch(req('/api/session'),{...env,ADMIN_ACCOUNTS:config})).status,503);
  }
  const b=await (await worker.fetch(req('/api/config',{t:''}),env)).json();assert.equal(b.ADMIN_ACCOUNTS,undefined);assert.equal(JSON.stringify(b).includes(email2),false);assert.equal(calls.length,0);
});

test('Pages canonical origin only; server module never served as an asset',async()=>{
 const {worker,calls}=fixture();
 assert.equal((await worker.fetch(req('/api/config',{host:'https://preview.vlxd-admin.pages.dev',t:''}),env)).status,403);
 assert.equal((await worker.fetch(req('/_worker.js',{t:''}),env)).status,404);
 assert.equal((await worker.fetch(req('/_routes.json',{t:''}),env)).status,404);
 assert.equal(calls.length,0);
});
