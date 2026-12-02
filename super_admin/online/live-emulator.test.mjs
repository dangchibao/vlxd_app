import {test} from 'node:test';import assert from 'node:assert/strict';import {createWorker} from './public/_worker.js';
// Run only in a fresh, isolated emulator process. No Google/Cloudflare requests in this test.
const demo='demo-vlxd-catalog-release',base='https://vlxd-admin.pages.dev',project='vlxd-bay-hai';
const fire=process.env.FIRESTORE_EMULATOR_HOST,auth=process.env.FIREBASE_AUTH_EMULATOR_HOST;
const root=`projects/${demo}/databases/(default)/documents`;
const valid=fire==='127.0.0.1:18080'&&auth==='127.0.0.1:19099'&&process.env.GCLOUD_PROJECT===demo;
const str=stringValue=>({stringValue}),int=n=>({integerValue:String(n)}),bool=booleanValue=>({booleanValue});
function encode(v){if(typeof v==='string')return str(v);if(typeof v==='boolean')return bool(v);if(typeof v==='number')return int(v);if(Array.isArray(v))return {arrayValue:{values:v.map(encode)}};return {mapValue:{fields:encodeFields(v)}};}
function encodeFields(v){return Object.fromEntries(Object.entries(v).map(([k,x])=>[k,encode(x)]));}
test('isolated REST commit against current VLXD Firestore Rules, two actors, two stores, revision, idempotence and permission',async()=>{
 assert(valid,'Refusing anything other than dedicated emulator project and exact local ports.');
 const endpoint=`http://${fire}/v1/${root}`;
 async function admin(path,values){const r=await fetch(endpoint+'/'+path,{method:'PATCH',headers:{Authorization:'Bearer owner','Content-Type':'application/json'},body:JSON.stringify({fields:encodeFields(values)})});assert.equal(r.status,200,`seed ${path}: ${await r.text()}`);}
 async function get(path){const r=await fetch(endpoint+'/'+path,{headers:{Authorization:'Bearer owner'}});assert.equal(r.status,200);return (await r.json()).fields;}
 const users=[];for(const email of ['release-owner@example.test','release-sales@example.test','release-no-store@example.test']){const r=await fetch(`http://${auth}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-key`,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email,password:'Local-emulator-only-12345',returnSecureToken:true})});assert.equal(r.status,200);const x=await r.json();users.push({uid:x.localId,email,token:x.idToken});}
 for(const [i,u] of users.entries())if(i!==2){const profile={role:i===0?'owner':'sales',active:true,mustChangePassword:false,displayName:'Release test'};await admin('users/'+u.uid,profile);await admin('stores/hai-soc/members/'+u.uid,profile);}
 const product=(id,price,reserved=0)=>({id,code:id,name:'Gạch '+id,size:'60x60',unit:'m²',secondaryUnit:'',ratio:0,price,minimum:0,supplier:'NCC',active:true,images:[],lots:[{id:'LOT-'+id,area:50000,reserved,cost:75000,date:'2026-11-24T00:00:00Z'}]});
 for(const store of ['bay-hai','hai-soc']){await admin(`stores/${store}/meta/state`,{revision:1,generation:'reset-20261113'});for(const [id,rs] of [['A',0],['B',0],['C',1]])await admin(`stores/${store}/products/${id}`,{value:product(id,100000,rs),revision:1});}
 const issued=new Map(),now=Math.floor(Date.now()/1000);for(const u of users){const t='head.'+Buffer.from(JSON.stringify({sub:u.uid,aud:project,iss:`https://securetoken.google.com/${project}`,auth_time:now-1,exp:now+600})).toString('base64url')+'.sig';issued.set(t,u);u.testToken=t;}
 const env={CATALOG_WRITE:'1',ADMIN_ACCOUNTS:JSON.stringify(users.map(({uid,email})=>({uid,email}))),FIREBASE_API_KEY:'AIza'+'0'.repeat(35)};
 const worker=createWorker(async(url,opts)=>{const u=new URL(url);if(u.hostname==='identitytoolkit.googleapis.com'){const actor=issued.get(JSON.parse(opts.body).idToken);assert(actor);return Response.json({users:[{localId:actor.uid,email:actor.email,validSince:String(now-10),passwordUpdatedAt:Date.now()}]});}
 assert.equal(u.hostname,'firestore.googleapis.com');const actor=issued.get(opts.headers.Authorization.slice(7));assert(actor);let body=opts.body;if(body&&u.pathname.endsWith(':commit')){const data=JSON.parse(body);for(const w of data.writes)w.update.name=w.update.name.replace(`projects/${project}/`,`projects/${demo}/`);body=JSON.stringify(data);}
 const res=await fetch(`http://${fire}${u.pathname.replace(`projects/${project}/`,`projects/${demo}/`)}${u.search}`,{...opts,headers:{...opts.headers,Authorization:'Bearer '+actor.token},...(body?{body}:{})});if(!res.ok)return res;
 const data=await res.json();if(data.name)data.name=data.name.replace(`projects/${demo}/`,`projects/${project}/`);return Response.json(data,{status:res.status});});
 async function api(actor,path,body){const r=await worker.fetch(new Request(base+'/api/catalog/'+path,{method:'POST',headers:{Origin:base,Authorization:'Bearer '+actor.testToken,'Content-Type':'application/json'},body:JSON.stringify(body)}),env);return {status:r.status,data:await r.json()};}
 const command=(store,value,ids=['A','B'])=>({store,ids,field:'price',value,reason:'Kiểm tra cập nhật thực tế',operationId:crypto.randomUUID()});
 const before=await get('stores/bay-hai/products/A'),otherBefore=await get('stores/hai-soc/products/A');
 const x=command('bay-hai',150000),y=command('bay-hai',160000);const p=await api(users[0],'preview',x),q=await api(users[0],'preview',y);assert.equal(p.status,200,JSON.stringify(p));assert.equal(q.status,200,JSON.stringify(q));
 const a=await api(users[0],'apply',{...x,digest:p.data.digest});assert.equal(a.status,200,JSON.stringify(a));assert.equal((await api(users[0],'apply',{...y,digest:q.data.digest})).status,409);
 const repeat=await api(users[0],'apply',{...x,digest:p.data.digest});assert.equal(repeat.data.replayed,true);const after=await get('stores/bay-hai/products/A');assert.equal(after.value.mapValue.fields.price.integerValue,'150000');assert.deepEqual(after.value.mapValue.fields.lots,before.value.mapValue.fields.lots);assert.deepEqual(await get('stores/hai-soc/products/A'),otherBefore);assert.equal(after.revision.integerValue,'2');assert.equal((await get('stores/bay-hai/meta/state')).revision.integerValue,'2');assert.equal((await get('stores/bay-hai/audit/commit-'+x.operationId)).mutationId.stringValue,x.operationId);
 const s=command('hai-soc',170000,['A']),r=await api(users[1],'preview',s);assert.equal(r.status,200,JSON.stringify(r));assert.equal((await api(users[1],'apply',{...s,digest:r.data.digest})).status,200);assert.equal((await get('stores/hai-soc/products/A')).value.mapValue.fields.price.integerValue,'170000');
 assert.equal((await api(users[2],'preview',command('bay-hai',180000,['A']))).status,403);
 const archive={...command('bay-hai',0,['C']),field:'active',value:false};assert.equal((await api(users[0],'preview',archive)).status,422);
 const clean=product('UNUSED-01',100000);clean.lots=[];await admin('stores/bay-hai/products/UNUSED-01',{value:clean,revision:2});
 const lifecycle=(value)=>({...command('bay-hai',0,['UNUSED-01']),field:'lifecycle',value});
 const del=lifecycle('delete');assert.equal((await api(users[1],'preview',del)).status,403);
 const dp=await api(users[0],'preview',del);assert.equal(dp.status,200,JSON.stringify(dp));const da=await api(users[0],'apply',{...del,digest:dp.data.digest});assert.equal(da.status,200,JSON.stringify(da));
 assert.equal((await get('stores/bay-hai/products/UNUSED-01')).value.mapValue.fields.deleted.booleanValue,true);
 const restore=lifecycle('restore'),rp=await api(users[0],'preview',restore);assert.equal(rp.status,200,JSON.stringify(rp));assert.equal((await api(users[0],'apply',{...restore,digest:rp.data.digest})).status,200);assert.equal((await get('stores/bay-hai/products/UNUSED-01')).value.mapValue.fields.deleted.booleanValue,false);

 const newProduct={code:'NEW-01',name:'Hàng mới 01',size:'20x20',unit:'m²',secondaryUnit:'thùng',ratio:12000,price:120000,minimum:0,supplier:'NCC',note:'Mới'};
 const create={store:'bay-hai',product:newProduct,reason:'Kiểm tra thêm hàng thật',operationId:crypto.randomUUID()};
 assert.equal((await api(users[1],'create-preview',create)).status,403);
 const cp=await api(users[0],'create-preview',create);assert.equal(cp.status,200,JSON.stringify(cp));const ca=await api(users[0],'create-apply',{...create,digest:cp.data.digest});assert.equal(ca.status,200,JSON.stringify(ca));
 const newId=`sa-${create.operationId}-0`,newRow=await get('stores/bay-hai/products/'+newId);assert.equal(newRow.value.mapValue.fields.code.stringValue,'NEW-01');assert.deepEqual(newRow.value.mapValue.fields.lots.arrayValue.values??[],[]);assert.equal((await api(users[0],'create-apply',{...create,digest:cp.data.digest})).data.replayed,true);
 assert.equal((await api(users[0],'create-preview',{...create,operationId:crypto.randomUUID()})).status,409);
 const copy={store:'hai-soc',source:'bay-hai',ids:[newId],reason:'Kiểm tra sao chép hai cửa hàng',operationId:crypto.randomUUID()};
 const cop=await api(users[0],'create-preview',copy);assert.equal(cop.status,200,JSON.stringify(cop));const coa=await api(users[0],'create-apply',{...copy,digest:cop.data.digest});assert.equal(coa.status,200,JSON.stringify(coa));
 const destId=`sa-${copy.operationId}-0`,dest=await get('stores/hai-soc/products/'+destId);assert.equal(dest.value.mapValue.fields.code.stringValue,'NEW-01');assert.deepEqual(dest.value.mapValue.fields.lots.arrayValue.values??[],[]);assert.deepEqual(await get('stores/bay-hai/products/'+newId),newRow);
 const reverse={store:'bay-hai',source:'hai-soc',ids:[destId],reason:'Kiểm tra chiều ngược lại',operationId:crypto.randomUUID()};const rp2=await api(users[0],'create-preview',reverse);assert.equal(rp2.status,200,JSON.stringify(rp2));assert.equal(rp2.data.rows[0].status,'skip');
 const create2={...create,store:'hai-soc',operationId:crypto.randomUUID(),product:{...newProduct,code:'NEW-02',name:'Hàng mới 02'}};const p2=await api(users[0],'create-preview',create2);assert.equal(p2.status,200,JSON.stringify(p2));assert.equal((await api(users[0],'create-apply',{...create2,digest:p2.data.digest})).status,200);const reverse2={...reverse,ids:[`sa-${create2.operationId}-0`],operationId:crypto.randomUUID()};const p3=await api(users[0],'create-preview',reverse2);assert.equal(p3.status,200,JSON.stringify(p3));assert.equal((await api(users[0],'create-apply',{...reverse2,digest:p3.data.digest})).status,200);

});
