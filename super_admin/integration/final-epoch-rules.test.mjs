import test from 'node:test';
import assert from 'node:assert/strict';
const project='demo-vlxd-superadmin';
for(const k of ['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST'])assert.match(process.env[k]??'',/^127\.0\.0\.1:\d+$/);
assert.equal(process.env.GCLOUD_PROJECT,project);
const root=`projects/${project}/databases/(default)/documents`;
const base=`http://${process.env.FIRESTORE_EMULATOR_HOST}/v1/${root}`;
const auth=`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-key`;
function encode(v){if(typeof v==='string')return {stringValue:v};if(typeof v==='boolean')return {booleanValue:v};if(typeof v==='number'&&Number.isSafeInteger(v))return {integerValue:String(v)};if(Array.isArray(v))return {arrayValue:{values:v.map(encode)}};return {mapValue:{fields:fields(v)}};}
function fields(v){return Object.fromEntries(Object.entries(v).map(([k,x])=>[k,encode(x)]));}
async function call(url,token,method='GET',body){return fetch(url,{method,headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},...(body===undefined?{}:{body:JSON.stringify(body)})});}
async function expect(r,status,label){const text=await r.text();assert.equal(r.status,status,`${label}: ${text.slice(0,900)}`);return text?JSON.parse(text):null;}
const p=(store,tail)=>`stores/${store}/${tail}`;
const update=(path,value,stamp=false)=>({update:{name:root+'/'+path,fields:fields(value)},...(stamp?{updateTransforms:[{fieldPath:'updatedAt',setToServerValue:'REQUEST_TIME'}]}:{})});
async function commit(token,writes,status,label){return expect(await call(base+':commit',token,'POST',{writes}),status,label);}
async function get(path,status=200){return expect(await call(base+'/'+path,'owner'),status,path);}
const product={id:'EPOCH-1',code:'EPOCH-1',name:'Synthetic test',size:'',supplier:'',price:100000,ratio:0,minimum:0,active:true,images:[],lots:[]};
function normal(u,store,revision,epoch,id,rows=[]){const envelope={revision,mutationId:id,updatedBy:u.uid},auditId='commit-'+id;return [update(p(store,'meta/state'),{...envelope,auditId,...(epoch===undefined?{}:{adminEpoch:epoch})},true),update(p(store,'audit/'+auditId),{...envelope,value:{id:auditId,actor:u.uid,action:'test',detail:'synthetic only'}},true),...rows.map(v=>update(p(store,'products/'+v.id),{...envelope,value:v},true))];}
async function user(name){const res=await expect(await fetch(auth,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email:name+'@example.test',password:'Emulator-only-2026!',returnSecureToken:true})}),200,'sign up');return {uid:res.localId,token:res.idToken};}
test('adminEpoch rules: backward compatibility, atomic administrative delete, stale and forged writes, correct new writes and store isolation',async()=>{
 assert.equal(process.env.GCLOUD_PROJECT,project);
 for(const store of ['bay-hai','hai-soc'])await get(p(store,'meta/state'),404);
 const a=await user('epoch-bay'),b=await user('epoch-hai');const profile={role:'owner',active:true,displayName:'Synthetic',mustChangePassword:false};
 await commit('owner',[update('users/'+a.uid,profile),update('stores/hai-soc/members/'+b.uid,profile)],200,'seed profiles');
 await commit(a.token,normal(a,'bay-hai',1,undefined,'old-at-zero',[product]),200,'legacy client epoch zero');
 await commit(b.token,normal(b,'hai-soc',1,0,'new-at-zero',[product]),200,'new client epoch zero');
 await commit(a.token,normal(a,'bay-hai',2,1,'forge-increase'),403,'ordinary user cannot increase epoch');
 await commit(a.token,[{delete:root+'/'+p('bay-hai','products/EPOCH-1')}],403,'ordinary owner cannot hard delete');
 // Emulator admin only: simulates an atomic privileged delete and metadata change, not production backend.
 await commit('owner',[update(p('bay-hai','meta/state'),{revision:2,adminEpoch:1,mutationId:'synthetic-admin',updatedBy:'synthetic-admin',auditId:'commit-synthetic-admin'},true),{delete:root+'/'+p('bay-hai','products/EPOCH-1')},update(p('bay-hai','audit/commit-synthetic-admin'),{revision:2,mutationId:'synthetic-admin',updatedBy:'synthetic-admin',value:{id:'commit-synthetic-admin',actor:'synthetic-admin',action:'test',detail:'synthetic admin delete'}},true)],200,'atomic admin change');
 await get(p('bay-hai','products/EPOCH-1'),404);
 for(const [label,epoch] of [['omitted',undefined],['stale',0],['forged',2],['invalid','1']])await commit(a.token,normal(a,'bay-hai',3,epoch,'rejected-'+label,[product]),403,label);
 await get(p('bay-hai','products/EPOCH-1'),404);
 assert.equal((await get(p('bay-hai','meta/state'))).fields.revision.integerValue,'2');
 const newProduct={...product,id:'EPOCH-2',code:'EPOCH-2'};
 await commit(a.token,normal(a,'bay-hai',3,1,'current-epoch',[newProduct]),200,'new reviewed write');
 await commit(a.token,normal(a,'hai-soc',2,0,'cross-store'),403,'cross store');
 assert.equal((await get(p('hai-soc','meta/state'))).fields.revision.integerValue,'1');
 await get(p('hai-soc','products/EPOCH-1'));await get(p('bay-hai','products/EPOCH-2'));
});
