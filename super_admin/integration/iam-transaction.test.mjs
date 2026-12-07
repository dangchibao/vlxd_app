import test from 'node:test';
import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {createIamTransactionCandidate,PrivilegedRestSandbox} from '../super_admin/privileged-rest.mjs';
import {Operations} from '../super_admin/operations.mjs';
const {privateKey}=generateKeyPairSync('rsa',{modulusLength:2048,privateKeyEncoding:{type:'pkcs8',format:'pem'},publicKeyEncoding:{type:'spki',format:'pem'}});
const config={type:'service_account',project_id:'vlxd-bay-hai',client_email:'vlxd-super-admin@vlxd-bay-hai.iam.gserviceaccount.com',private_key:privateKey};
const secret=JSON.stringify(config),root='projects/vlxd-bay-hai/databases/(default)/documents',base='https://firestore.googleapis.com/v1/'+root;
function setup(){const calls=[];const fetcher=async function(url,opts){assert.equal(this,undefined);calls.push({url,method:opts.method,collection:url.endsWith(':runQuery') ? JSON.parse(opts.body).structuredQuery.from[0].collectionId : null});if(url==='https://oauth2.googleapis.com/token'){assert.equal(opts.redirect,'manual');return Response.json({access_token:'mock-iam-token-123456789',token_type:'Bearer',expires_in:3600});}assert(url.startsWith(base));assert.equal(opts.headers.Authorization,'Bearer mock-iam-token-123456789');assert.equal(opts.redirect,'manual');if(url.endsWith(':runQuery'))return Response.json([{readTime:'2026-01-01T00:00:00Z'}]);if(url.endsWith('/meta/state'))return Response.json({name:url.slice('https://firestore.googleapis.com/v1/'.length),updateTime:'2026-01-01T00:00:00Z',fields:{revision:{integerValue:'8'},adminEpoch:{integerValue:'2'}}});throw Error('unexpected network call '+url);};return {calls,db:createIamTransactionCandidate(secret,{fetcher})};}
test('live transaction candidate restricts credentials to dedicated account and project',()=>{for(const change of [{project_id:'other'},{client_email:'different@vlxd-bay-hai.iam.gserviceaccount.com'}])assert.throws(()=>createIamTransactionCandidate(JSON.stringify({...config,...change})),e=>e.code==='CREDENTIAL');});
test('live engine reads both stores through exact Google HTTPS host, preserving adminEpoch',async()=>{const {db,calls}=setup();const snapshots=await db.snapshots(['bay-hai','hai-soc']);assert.equal(snapshots['bay-hai'].meta.adminEpoch,2);assert.equal(snapshots['hai-soc'].meta.revision,8);assert.equal(calls.filter(c=>c.url==='https://oauth2.googleapis.com/token').length,1);for (const store of ['bay-hai','hai-soc']) { const queried = calls.filter(c => c.url === base+'/stores/'+store+':runQuery').map(c => c.collection).sort(); assert.deepEqual(queried, ['audit','businessEntries','customers','deliveries','notifications','orders','payroll','products','requests','stockMoves']); }assert.equal(db._call,undefined);assert.equal(db._write,undefined);});
test('production mutations are blocked before OAuth or REST; environment flags do not bypass lock',async()=>{const {db,calls}=setup();assert.equal(db.writable,false);assert.equal(db.isolated,false);assert.throws(()=>{db.writable=true;});await assert.rejects(db.put('plans','test',{}),e=>e.code==='PRODUCTION_WRITE_DISABLED');await assert.rejects(db.commit({}),e=>e.code==='PRODUCTION_WRITE_DISABLED');await assert.rejects(new Operations(db).preview({store:'bay-hai',commands:[]},{uid:'test'}),e=>e.code==='PRODUCTION_WRITE_DISABLED');assert.deepEqual(calls,[]);});
test('REST distinguishes missing data, permission denial, network timeout and a safe read retry',async()=>{
 let attempts=0;
 const sandbox=fetcher=>new PrivilegedRestSandbox({host:'127.0.0.1:8080',fetcher});
 const missing=await sandbox(async()=>new Response(null,{status:404})).get('backups','missing');
 assert.equal(missing,null);
 const denied=sandbox(async()=>{attempts++;return new Response(null,{status:403});});
 await assert.rejects(denied.listPage('jobs',{limit:1}),{code:'REST_IAM_DENIED',status:503});
 assert.equal(attempts,1);
 attempts=0;
 const intermittent=sandbox(async()=>{if(++attempts===1)throw TypeError('connection reset');return Response.json([{readTime:'2026-01-01T00:00:00Z'}]);});
 assert.deepEqual(await intermittent.listPage('jobs',{limit:1}),{rows:[],next:null});
 assert.equal(attempts,2);
 attempts=0;
 const timeout=sandbox(async()=>{attempts++;throw new DOMException('test deadline','TimeoutError');});
 await assert.rejects(timeout.listPage('backups',{limit:1}),{code:'REST_TIMEOUT',status:504});
 assert.equal(attempts,2);
 attempts=0;
 const unavailable=sandbox(async()=>{attempts++;return new Response(null,{status:503});});
 await assert.rejects(unavailable.listPage('operations',{limit:1}),{code:'REST_FAILED',status:502});
 assert.equal(attempts,2);
});
test('an ambiguous commit never automatically retries',async()=>{
 let attempts=0;
 const db=new PrivilegedRestSandbox({host:'127.0.0.1:8080',fetcher:async url=>{
  assert(url.endsWith(':commit'));attempts++;throw TypeError('connection reset');
 }});
 await assert.rejects(db.put('plans','sample',{id:'sample'}),{code:'REST_NETWORK_FAILED',message:'Chưa xác nhận kết quả lưu. Kiểm tra lịch sử trước khi thử lại.'});
 assert.equal(attempts,1);
});
test('full scans advance past a full Firestore page and preserve the last row',async()=>{
 const projectRoot='projects/demo-vlxd-superadmin/databases/(default)/documents';
 const docs=Array.from({length:251},(_,i)=>{
  const id='op-'+String(i).padStart(3,'0');
  return {document:{name:projectRoot+'/superAdminControlOperations/'+id,updateTime:'2026-01-01T00:00:00Z',fields:{id:{stringValue:id}}}};
 });
 const queries=[];
 const db=new PrivilegedRestSandbox({host:'127.0.0.1:8080',fetcher:async(url,{body})=>{
  assert(url.endsWith(':runQuery'));
  const query=JSON.parse(body).structuredQuery;queries.push(query);
  return Response.json(query.startAt?docs.slice(250):docs.slice(0,250));
 }});
 const rows=await db.list('operations');
 assert.equal(rows.length,251);
 assert.equal(rows.at(-1).id,'op-250');
 assert.equal(queries.length,2);
 assert.deepEqual(queries[1].startAt,{values:[{referenceValue:docs[249].document.name}],before:false});
});
