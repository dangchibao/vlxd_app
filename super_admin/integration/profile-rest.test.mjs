import test from 'node:test';
import assert from 'node:assert/strict';
import {PrivilegedRestSandbox} from '../super_admin/privileged-rest.mjs';
import {ProfileOperations} from '../super_admin/profile-admin.mjs';
const root='projects/demo-vlxd-superadmin/databases/(default)/documents';
const stamp='2026-01-01T00:00:00Z';
const str=stringValue=>({stringValue}),bool=booleanValue=>({booleanValue});
const actor={uid:'operator-a'},other={uid:'operator-b'};
const input={store:'bay-hai',id:'staff',displayName:'Nhân viên mới',role:'sales',active:false,reason:'Khóa quyền nhân viên thử nghiệm'};
function fixture(directory=null){
 const docs=new Map(),calls=[];let writes=0;
 function seed(path,role,active=true){docs.set(root+'/'+path,{name:root+'/'+path,updateTime:stamp,fields:{displayName:str(path.split('/').at(-1)),role:str(role),active:bool(active),mustChangePassword:bool(false),legacyField:str('keep me')}});}
 seed('users/owner','owner');seed('users/staff','sales');seed('stores/hai-soc/members/staff','owner');seed('users/vTqMT6544MUVsymit010zVhkIo03','sales');
 const fetcher=async(url,opts)=>{assert(url.startsWith('http://127.0.0.1:8080/v1/'+root));const suffix=url.split('/v1/')[1],body=opts.body?JSON.parse(opts.body):null;calls.push({suffix,body});
  if(suffix.endsWith(':runQuery')){const prefix=suffix.slice(0,-9)+'/'+body.structuredQuery.from[0].collectionId+'/';return Response.json([...docs.values()].filter(d=>d.name.startsWith(prefix)&&!d.name.slice(prefix.length).includes('/')).map(document=>({document})));}
  if(suffix.endsWith(':batchGet'))return Response.json(body.documents.map(name=>docs.has(name)?{found:docs.get(name)}:{missing:name}));
  if(suffix.endsWith(':beginTransaction'))return Response.json({transaction:'isolated-tx'});
  if(suffix.endsWith(':rollback'))return Response.json({});
  if(suffix.endsWith(':commit')){for(const w of body.writes){const old=docs.get(w.update.name);if(w.currentDocument.exists===false)assert(!old);if(w.currentDocument.updateTime)assert.equal(w.currentDocument.updateTime,old.updateTime);if(w.updateMask){assert.deepEqual(w.updateMask.fieldPaths,['displayName','role','active']);assert(body.transaction);writes++;}const fields=w.updateMask?{...old.fields,...w.update.fields}:w.update.fields;docs.set(w.update.name,{...w.update,fields,updateTime:stamp});}return Response.json({});}
  return docs.has(suffix)?Response.json(docs.get(suffix)):Response.json({}, {status:404});
 };
 const adapter=new PrivilegedRestSandbox({host:'127.0.0.1:8080',fetcher}).profileAdapter(directory);return{adapter,docs,calls,count:()=>writes,seed};
}
test('existing profile plans persist across requests, exact actor/consent, masked atomic commit, history and retry',async()=>{const f=fixture(),plan=await new ProfileOperations(f.adapter).preview(input,actor);const apply={id:plan.id,digest:plan.digest,confirm:true};assert.equal(f.count(),0);await assert.rejects(new ProfileOperations(f.adapter).apply(apply,other));await assert.rejects(new ProfileOperations(f.adapter).apply({...apply,confirm:false},actor));const result=await new ProfileOperations(f.adapter).apply(apply,actor);assert.equal(f.count(),1);const changed=f.docs.get(root+'/users/staff').fields;assert.equal(changed.active.booleanValue,false);assert.equal(changed.legacyField.stringValue,'keep me');assert.equal(changed.mustChangePassword.booleanValue,false);assert.equal(f.docs.get(root+'/stores/hai-soc/members/staff').fields.active.booleanValue,true);assert.deepEqual(await new ProfileOperations(f.adapter).apply(apply,actor),result);assert.equal(f.count(),1);assert.equal((await f.adapter.history('bay-hai')).length,1);assert(f.calls.some(c=>c.suffix.endsWith(':runQuery')&&c.body.transaction==='isolated-tx'));});
test('rejects protected account, last active owner, new identity, and stale profile',async()=>{const f=fixture(),ops=new ProfileOperations(f.adapter);await assert.rejects(ops.preview({...input,id:'vTqMT6544MUVsymit010zVhkIo03'},actor));await assert.rejects(ops.preview({...input,id:'owner'},actor));await assert.rejects(ops.preview({...input,id:undefined,email:'new@example.test'},actor));const plan=await ops.preview(input,actor);f.docs.get(root+'/users/staff').fields.displayName=str('changed outside');await assert.rejects(new ProfileOperations(f.adapter).apply({id:plan.id,digest:plan.digest,confirm:true},actor));assert.equal(f.count(),0);});
test('durable plan cannot apply when expired and cannot remove final owner after concurrent role change',async()=>{const f=fixture();const ops=new ProfileOperations(f.adapter);const p=await ops.preview(input,actor);const oldNow=Date.now;try{Date.now=()=>oldNow()+301000;await assert.rejects(new ProfileOperations(f.adapter).apply({id:p.id,digest:p.digest,confirm:true},actor),e=>e.code==='PLAN_EXPIRED');}finally{Date.now=oldNow;}f.seed('users/owner2','owner');const q=await ops.preview({...input,id:'owner'},actor);f.docs.get(root+'/users/owner2').fields.active=bool(false);await assert.rejects(new ProfileOperations(f.adapter).apply({id:q.id,digest:q.digest,confirm:true},actor));assert.equal(f.count(),0);});

test('grant existing Auth identity to one store only, fail closed if Auth changes, idempotent retry',async()=>{
 let enabled=true,verified=0;const directory={resolve:async()=> 'new-staff',verify:async uid=>{assert.equal(uid,'new-staff');verified++;if(!enabled)throw Error('disabled');}};
 const f=fixture(directory),ops=new ProfileOperations(f.adapter);const input2={...input,id:undefined,email:'new@example.test',active:true};
 const p=await ops.preview(input2,actor);assert.equal(p.before,null);assert.equal(p.after.mustChangePassword,true);assert(!f.docs.has(root+'/users/new-staff'));
 enabled=false;await assert.rejects(ops.apply({id:p.id,digest:p.digest,confirm:true},actor));assert(!f.docs.has(root+'/users/new-staff'));
 enabled=true;const result=await ops.apply({id:p.id,digest:p.digest,confirm:true},actor);const d=f.docs.get(root+'/users/new-staff');assert.equal(d.fields.mustChangePassword.booleanValue,true);assert.equal(d.fields.role.stringValue,'sales');assert(!f.docs.has(root+'/stores/hai-soc/members/new-staff'));
 enabled=false;assert.deepEqual(await ops.apply({id:p.id,digest:p.digest,confirm:true},actor),result);assert.equal(verified,2);await assert.rejects(ops.preview(input2,actor));
});
