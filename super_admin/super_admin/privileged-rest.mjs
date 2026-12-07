// Common REST transaction engine. Sandbox is writable; real IAM adapter is
// deliberately read-only until release gates are met. No caller-controlled host.
import { ApiError, assertStore, assertId } from './core.mjs';
import { googleAuthServiceToken, googleServiceToken } from './service-account.mjs';
import {requireProductionRelease,requireRollout,rolloutRef} from './release-policy.mjs';
import {checkProfileChange,profileValue} from './profile-admin.mjs';
import {AuthLifecycle,restIdentity,checkMembership,stagedProfile,stagedOtherProfile,finalProfile} from './auth-lifecycle.mjs';
import {createAuthDirectory} from './auth-directory.mjs';
import {reasonText} from './workflows.mjs';
const productionWriters=new WeakSet();
export const isProductionWriter=value=>productionWriters.has(value);
import { DATA_COLLECTIONS, emptyData, validateData, validateMeta, sameMeta, parseAdminEpoch, hash, clone, committedRecord, assertFreshPlan } from './state.mjs';
const fail=(status,code,message)=>{throw new ApiError(status,code,message);};
const adminCollections=Object.freeze({plans:'superAdminControlPlans',operations:'superAdminControlOperations',backups:'superAdminControlBackups',jobs:'superAdminControlJobs',profilePlans:'superAdminProfilePlans',authPlans:'superAdminAuthPlans'});
const immutable=new Set(['audit','stockMoves','notifications','requests','businessEntries']);
const historyRef=['superAdminControlSystem','businessHistory'];
const historyStores=['bay-hai','hai-soc'];
const byteLength=s=>new TextEncoder().encode(s).byteLength;
const plain=x=>x!==null&&typeof x==='object'&&!Array.isArray(x)&&Object.getPrototypeOf(x)===Object.prototype;
function encode(x,depth=0){
 if(depth>64)fail(422,'INVALID_DATA','Dữ liệu quá sâu.');
 if(x===null)return{nullValue:null};if(typeof x==='boolean')return{booleanValue:x};if(typeof x==='string')return{stringValue:x};
 if(typeof x==='number'&&Number.isSafeInteger(x))return{integerValue:String(x)};
 if(Array.isArray(x))return{arrayValue:{values:x.map(v=>encode(v,depth+1))}};
 if(plain(x))return{mapValue:{fields:encodeFields(x,depth+1)}};
 fail(422,'INVALID_DATA','Kiểu dữ liệu không được hỗ trợ.');
}
function encodeFields(x,depth=0){return Object.fromEntries(Object.entries(x).map(([k,v])=>{if(['__proto__','constructor','prototype'].includes(k))fail(422,'INVALID_DATA','Tên trường không hợp lệ.');return[k,encode(v,depth)];}));}
function decode(v,depth=0){
 if(depth>64||!plain(v))fail(422,'INVALID_DATA','Dữ liệu Firebase không hợp lệ.');
 if('nullValue'in v)return null;if(typeof v.stringValue==='string')return v.stringValue;if(typeof v.booleanValue==='boolean')return v.booleanValue;
 if('integerValue'in v){const n=Number(v.integerValue);if(!/^-?\d+$/.test(String(v.integerValue))||!Number.isSafeInteger(n))fail(422,'INVALID_DATA','Số vượt phạm vi an toàn.');return n;}
 if(typeof v.timestampValue==='string')return v.timestampValue;
 if('arrayValue'in v)return(v.arrayValue.values??[]).map(x=>decode(x,depth+1));
 if('mapValue'in v)return decodeFields(v.mapValue.fields,depth+1);
 fail(422,'INVALID_DATA','Kiểu trường Firebase chưa hỗ trợ; không tự đổi kiểu.');
}
function decodeFields(x={},depth=0){if(!plain(x))fail(422,'INVALID_DATA','Dữ liệu Firebase không hợp lệ.');return Object.fromEntries(Object.entries(x).map(([k,v])=>{if(['__proto__','constructor','prototype'].includes(k))fail(422,'INVALID_DATA','Tên trường không hợp lệ.');return[k,decode(v,depth)];}));}
const chunksOf=(value)=>{const s=JSON.stringify(value),parts=[];if(byteLength(s)>8*1024*1024)fail(413,'ADMIN_LIMIT','Bản lưu vượt 8 MB.');for(let i=0;i<s.length;){let end=Math.min(i+100000,s.length);if(end<s.length&&/[\uD800-\uDBFF]/.test(s[end-1]))end--;parts.push(s.slice(i,end));i=end;}if(!parts.length||parts.length>100)fail(413,'ADMIN_LIMIT','Bản lưu quá nhiều phần.');return parts;};
const recordMeta=(doc)=>{const d=doc?decodeFields(doc.fields):{};const meta={revision:doc?d.revision:0,generation:d.generation??null,adminEpoch:parseAdminEpoch(d.adminEpoch)};validateMeta(meta);return meta;};
const requireDoc=(doc,name)=>{if(!doc||doc.name!==name||typeof doc.updateTime!=='string'||!Number.isFinite(Date.parse(doc.updateTime)))fail(422,'INVALID_DOCUMENT','Bản ghi hoặc phiên bản Firebase không hợp lệ.');return doc;};
function validId(id){assertId(id);if(!/^[\p{L}\p{N}_.:@+-]{1,128}$/u.test(id))fail(422,'INVALID_ID','Mã nội bộ chưa tương thích REST.');return id;}
function pathString(parts){return parts.map(x=>encodeURIComponent(validId(x))).join('/');}
class RestTransactionEngine {
 #authorization; #mayWrite; #fetcher; #base;
 constructor({root,base,fetcher,authorization,mayWrite,isolated}) {
  this.#authorization=authorization;this.#mayWrite=mayWrite;this.#fetcher=(url,options)=>fetcher(url,options);this.#base=base;
  Object.defineProperties(this,{root:{value:root,enumerable:true},base:{value:base,enumerable:true},writable:{value:mayWrite,enumerable:true},isolated:{value:isolated,enumerable:true}});
 }
 #assertWrite(){if(!this.#mayWrite)fail(403,'PRODUCTION_WRITE_DISABLED','Chưa mở quyền ghi đặc quyền trên dữ liệu thật.');}
 name(parts){return this.root+'/'+parts.map(validId).join('/');}
 async _call(suffix,body,{missing=false,conflict='STALE_PLAN'}={}){
  if(!/^(?:\/[^?#]*|:[A-Za-z]+)$/.test(suffix)||suffix.includes('..')||suffix.includes('\\'))fail(400,'REST_PATH','Đường dẫn không hợp lệ.');
  if(!this.#mayWrite&&(body!==undefined&&!suffix.endsWith(':runQuery')&&suffix!==':batchGet'||body===undefined&&suffix.includes(':')))this.#assertWrite();
  let authorization;try{authorization=await this.#authorization();}catch(e){if(e instanceof ApiError)throw e;fail(503,'REST_AUTH_FAILED','Không xác thực được dịch vụ Firestore. Kiểm tra cấu hình IAM trên máy chủ.');}
  const read=body===undefined||suffix.endsWith(':runQuery')||suffix===':batchGet';
  const canRetry=read&&!body?.transaction;
  const uncertain='Chưa xác nhận kết quả lưu. Kiểm tra lịch sử trước khi thử lại.';
  const options={method:body===undefined?'GET':'POST',headers:{Authorization:authorization,...(body===undefined?{}:{'Content-Type':'application/json'})},...(body===undefined?{}:{body:JSON.stringify(body)}),redirect:'manual'};
  const pause=()=>new Promise(resolve=>setTimeout(resolve,250));
  for(let attempt=0;;attempt++){
   let response,text='';
   const signal=AbortSignal.timeout(canRetry?10000:20000);
   try{
    response=await this.#fetcher(this.#base+suffix,{...options,signal});
    const reader=response.body?.getReader();
    if(response.ok&&!reader)fail(502,'REST_FAILED',read?'Thiếu phản hồi Firestore.':uncertain);
    if(reader){
     let bytes=0;const dec=new TextDecoder();
     for(;;){const {done,value}=await reader.read();if(done)break;bytes+=value.byteLength;if(bytes>18*1024*1024){await reader.cancel();fail(413,'REST_LIMIT','Phản hồi quá lớn.');}text+=dec.decode(value,{stream:true});}
     text+=dec.decode();
    }
   }catch(e){
    if(e instanceof ApiError)throw e;
    if(canRetry&&attempt===0){await pause();continue;}
    const timeout=signal.aborted||e?.name==='TimeoutError'||e?.name==='AbortError';
    fail(timeout?504:502,timeout?'REST_TIMEOUT':'REST_NETWORK_FAILED',read?(timeout?'Đọc Firestore quá thời gian chờ.':'Mất kết nối khi đọc Firestore.'):uncertain);
   }
   if(response.status===404&&missing)return null;
   if(!response.ok){
    let code='';try{code=JSON.parse(text).error?.status??'';}catch{}
    if(['ALREADY_EXISTS','FAILED_PRECONDITION','ABORTED'].includes(code)||[409,412].includes(response.status))fail(409,code==='ALREADY_EXISTS'?'EXISTS':conflict,'Dữ liệu vừa thay đổi hoặc mã đã tồn tại.');
    if(response.status===401||response.status===403)fail(503,'REST_IAM_DENIED','Dịch vụ quản trị thiếu quyền Firestore.');
    const transient=[429,500,502,503,504].includes(response.status);
    if(canRetry&&transient&&attempt===0&&!response.headers.has('Retry-After')){await pause();continue;}
    if(response.status===429)fail(429,'REST_RATE_LIMIT',read?'Firestore đang giới hạn lượt đọc.':uncertain);
    fail(502,'REST_FAILED',read?'Firestore báo lỗi khi đọc dữ liệu.':uncertain);
   }
   try{return JSON.parse(text);}catch{fail(502,'REST_FAILED',read?'Phản hồi đọc Firestore không hợp lệ.':uncertain);}
  }
 }
 async _get(parts){const d=await this._call('/'+pathString(parts),undefined,{missing:true});return d?requireDoc(d,this.name(parts)):null;}
 async _runQuery(parent,collection,query,transaction){
  const body={structuredQuery:{from:[{collectionId:collection}],...query},...(transaction?{transaction}:{})};
  const result=await this._call((parent.length?'/'+pathString(parent):'')+':runQuery',body);
  if(!Array.isArray(result)||result.some(row=>!row?.document&&!row?.readTime&&!row?.done))fail(422,'INVALID_QUERY','Danh sách Firestore chưa đầy đủ.');
  const rows=result.filter(row=>row.document).map(({document})=>document);
  if(rows.length>query.limit)fail(422,'INVALID_QUERY','Kết quả Firestore vượt giới hạn trang.');
  return rows.map(doc=>requireDoc(doc,this.name([...parent,collection,String(doc.name??'').split('/').at(-1)])));
 }
 async _query(parent,collection,limit=2001,transaction){
  const rows=[],orderBy=[{field:{fieldPath:'__name__'},direction:'ASCENDING'}];
  while(rows.length<limit){
   const last=rows.at(-1);
   const pageLimit=Math.min(250,limit-rows.length);
   const docs=await this._runQuery(parent,collection,{orderBy,limit:pageLimit,...(last?{startAt:{values:[{referenceValue:last.name}],before:false}}:{})},transaction);
   if(last&&docs.some(doc=>doc.name===last.name))fail(422,'INVALID_QUERY','Các trang Firestore bị trùng.');
   rows.push(...docs);
   if(docs.length<pageLimit)return rows;
  }
  fail(413,'SNAPSHOT_LIMIT','Danh sách vượt giới hạn an toàn; chưa thực hiện.');
 }
 async snapshots(stores){const out={};for(const store of stores){assertStore(store);const metaDoc=await this._get(['stores',store,'meta','state']),meta=recordMeta(metaDoc),data=emptyData();let size=0;for(const collection of DATA_COLLECTIONS){const docs=await this._query(['stores',store],collection);for(const d of docs){const v=decodeFields(d.fields).value,id=d.name.split('/').at(-1);if(!plain(v)||v.id!==id)fail(422,'ENVELOPE_ID','Bản ghi không đúng mã nội bộ.');size+=byteLength(JSON.stringify(v));if(size>8*1024*1024)fail(413,'SNAPSHOT_LIMIT','Dữ liệu vượt 8 MB.');data[collection].push(v);}}const end=await this._get(['stores',store,'meta','state']);if(!sameMeta(meta,recordMeta(end))||(metaDoc?.updateTime??null)!==(end?.updateTime??null))fail(409,'STALE_READ','Dữ liệu thay đổi trong lúc đọc.');validateData(data);out[store]={meta,data};}return out;}
 _ref(kind,id){if(!Object.hasOwn(adminCollections,kind))throw Error('Unknown admin collection');return [adminCollections[kind],validId(id)];}
 _write(parts,value,precondition,stamp=false){return {update:{name:this.name(parts),fields:encodeFields(value)},currentDocument:precondition,...(stamp?{updateTransforms:[{fieldPath:'updatedAt',setToServerValue:'REQUEST_TIME'}]}:{})};}
 _blobWrites(kind,id,value,precondition){const ref=this._ref(kind,id),parts=chunksOf(value),manifest={at:value.at??new Date().toISOString(),sha256:hash(value),chunks:parts.length,summary:{at:value.at??null,summary:value.summary??null,cursor:value.cursor??null,status:value.status??null,stores:value.stores?Object.keys(value.stores):null}};const writes=[this._write(ref,manifest,precondition)];for(let i=0;i<parts.length;i++)writes.push(this._write([...ref,'chunks',String(i)],{text:parts[i]},precondition.exists===false?{exists:false}:{exists: true}));return writes;}
 async get(kind,id){const ref=this._ref(kind,id),doc=await this._get(ref);if(!doc)return null;const m=decodeFields(doc.fields);if(kind==='operations')return m;if(!Number.isInteger(m.chunks)||m.chunks<1||m.chunks>100)fail(422,'ADMIN_MANIFEST','Bản lưu thiếu thông tin.');const refs=Array.from({length:m.chunks},(_,i)=>[...ref,'chunks',String(i)]);const rows=await this._batchGet(refs);const pieces=refs.map(p=>rows.get(this.name(p)));if(pieces.some(p=>!p))fail(422,'ADMIN_MANIFEST','Bản lưu thiếu phần dữ liệu.');const s=pieces.map(p=>decodeFields(p.fields).text);if(s.some(x=>typeof x!=='string'))fail(422,'ADMIN_MANIFEST','Bản lưu không hợp lệ.');let v;try{v=JSON.parse(s.join(''));}catch{fail(422,'ADMIN_MANIFEST','Bản lưu không đọc được.');}if(hash(v)!==m.sha256)fail(422,'ADMIN_CHECKSUM','Mã kiểm tra bản lưu không khớp.');return v;}
 _summary(kind,doc){
  const value=decodeFields(doc.fields),id=doc.name.split('/').at(-1);
  return kind==='operations'?value:{...value.summary,id,at:value.summary?.at??value.at,sha256:value.sha256};
 }
 async list(kind){
  if(!Object.hasOwn(adminCollections,kind))throw Error('Unknown admin collection');
  const docs=await this._query([],adminCollections[kind],501);
  const rows=docs.map(doc=>this._summary(kind,doc)).sort((a,b)=>String(b.at).localeCompare(String(a.at)));
  if(kind!=='jobs')return rows;
  const jobs=[];for(const row of rows)jobs.push(await this.get(kind,row.id));return jobs;
 }
 async _page(parent,collection,field,{limit,after,where}){
  const orderBy=[field,'__name__'].map(fieldPath=>({field:{fieldPath},direction:'DESCENDING'}));
  const query={orderBy,limit:limit+1,...(where?{where}: {})};
  if(after){
   const doc=await this._get([...parent,collection,after]);
   if(!doc?.fields?.[field])fail(409,'STALE_PAGE','Mốc trang đã thay đổi. Tải lại từ đầu.');
   query.startAt={values:[doc.fields[field],{referenceValue:doc.name}],before:false};
  }
  const docs=await this._runQuery(parent,collection,query);
  const rows=docs.slice(0,limit);
  return {rows,next:docs.length>limit?rows.at(-1).name.split('/').at(-1):null};
 }
 async listPage(kind,options){
  if(!['operations','backups','jobs'].includes(kind))throw Error('Unknown paged collection');
  const page=await this._page([],adminCollections[kind],'at',options);
  return {...page,rows:page.rows.map(doc=>this._summary(kind,doc))};
 }
 async businessHistory(store,{archived,...options}){
  assertStore(store);
  const doc=await this._get(historyRef),boundary=doc?decodeFields(doc.fields):null;
  const cutoff=boundary?.revisions?.[store];
  if(boundary&&(!Number.isSafeInteger(cutoff)||cutoff<0||!Number.isFinite(Date.parse(boundary.at))))fail(422,'HISTORY_INVALID','Mốc lưu trữ lịch sử không hợp lệ.');
  if(archived&&!boundary)return {rows:[],next:null,archivedAt:null};
  const where=boundary?{fieldFilter:{field:{fieldPath:'revision'},op:archived?'LESS_THAN_OR_EQUAL':'GREATER_THAN',value:{integerValue:String(cutoff)}}}:undefined;
  const page=await this._page(['stores',store],'audit','revision',{...options,where});
  return {...page,rows:page.rows.map(doc=>{
   const {value}=decodeFields(doc.fields);
   if(!plain(value)||value.id!==doc.name.split('/').at(-1))fail(422,'ENVELOPE_ID','Bản ghi lịch sử không hợp lệ.');
   return value;
  }),archivedAt:boundary?.at??null};
 }
 async archiveBusinessHistory(actor){
  this.#assertWrite();if(!this.isolated)requireProductionRelease();
  const tx=await this._call(':beginTransaction',{options:{readWrite:{}}});
  if(typeof tx.transaction!=='string'||!tx.transaction)fail(502,'REST_FAILED','Không mở được giao dịch lưu trữ.');
  let committed=false;
  try{
   const refs=historyStores.map(store=>['stores',store,'meta','state']);
   const read=await this._batchGet([historyRef,...refs,...(this.isolated?[]:[rolloutRef])],tx.transaction);
   const doc=ref=>read.get(this.name(ref));
   if(!this.isolated)requireRollout(doc(rolloutRef)?decodeFields(doc(rolloutRef).fields):null);
   const existing=doc(historyRef);
   if(existing)fail(409,'HISTORY_ALREADY_ARCHIVED','Lịch sử đã có mốc lưu trữ.');
   const value={at:new Date().toISOString(),actor:actor.uid,revisions:Object.fromEntries(refs.map(ref=>[ref[1],recordMeta(doc(ref)).revision]))};
   await this._call(':commit',{transaction:tx.transaction,writes:[this._write(historyRef,value,{exists:false},true)]});
   committed=true;return value;
  }finally{if(!committed)await this._call(':rollback',{transaction:tx.transaction}).catch(()=>{});}
 }
 async headHash(){const d=await this._get(['superAdminControlSystem','head']);return d?decodeFields(d.fields).recordHash??null:null;}
 async put(kind,id,value){
  this.#assertWrite();if(kind==='operations')throw Error('Operations can only be written by commit');
  const writes=this._blobWrites(kind,id,value,{exists:false});
  if(this.isolated){await this._call(':commit',{writes});return clone(value);}
  requireProductionRelease();
  // Production plan/backup/job persistence also reads the rollout marker in
  // the same transaction. Revoking it invalidates an in-flight commit.
  const tx=await this._call(':beginTransaction',{options:{readWrite:{}}});
  if(typeof tx.transaction!=='string'||!tx.transaction)fail(502,'REST_FAILED','Không mở được giao dịch.');
  let committed=false;
  try{
   const rows=await this._batchGet([rolloutRef,this._ref(kind,id)],tx.transaction);
   const rollout=rows.get(this.name(rolloutRef));
   requireRollout(rollout?decodeFields(rollout.fields):null);
   if(rows.get(this.name(this._ref(kind,id))))fail(409,'EXISTS','Mã bản lưu đã tồn tại.');
   await this._call(':commit',{transaction:tx.transaction,writes});committed=true;
   return clone(value);
  }finally{if(!committed)await this._call(':rollback',{transaction:tx.transaction}).catch(()=>{});}
 }
 // Existing store membership only: no Firebase Auth identity creation or deletion.
 profileAdapter(directory=null){
  this.#assertWrite();if(!this.isolated)requireProductionRelease();
  const engine=this, protectedIds=new Set(['vTqMT6544MUVsymit010zVhkIo03','DmO4EXiTUTVQMiBIN83FyDYkNK63']);
  const location=store=>assertStore(store)==='bay-hai'?{parent:[],collection:'users'}:{parent:['stores',store],collection:'members'};
  const auditPath=store=>[...location(store).parent,'accountAudit'];
  const receiptPath=(store,id)=>['stores',assertStore(store),'superAdminProfileReceipts',validId(id)];
  const profileRows=async(store,transaction)=>{const {parent,collection}=location(store);const docs=await engine._query(parent,collection,201,transaction);return docs.map(doc=>{const v=decodeFields(doc.fields);return {doc,row:{id:validId(doc.name.split('/').at(-1)),displayName:typeof v.displayName==='string'?v.displayName:'',role:['owner','sales','driver','other'].includes(v.role)?v.role:'other',active:v.active===true,mustChangePassword:v.mustChangePassword!==false}};});};
  return Object.freeze({mode:directory?'iam-lookup':'iam-existing',protected:id=>protectedIds.has(id),
    list:async store=>(await profileRows(store)).map(x=>x.row),
    resolve:directory?email=>directory.resolve(email):async()=>fail(422,'AUTH_MANAGEMENT_PENDING','Chỉ sửa quyền của tài khoản đã có hồ sơ tại cửa hàng; chưa tạo/cấp mới danh tính Firebase.'),
    putPlan:plan=>engine.put('profilePlans',plan.id,plan),getPlan:id=>engine.get('profilePlans',id),
    history:async store=>{const docs=await engine._query(['stores',assertStore(store)],'superAdminProfileReceipts',501);return docs.map(d=>decodeFields(d.fields)).sort((a,b)=>String(b.at).localeCompare(String(a.at))).slice(0,100);},
    async commit(plan){
      engine.#assertWrite();if(!engine.isolated)requireProductionRelease();
      const {store,target,actor,id,digest,...rest}=plan;assertStore(store);validId(target);validId(actor);validId(id);
      if(protectedIds.has(target)||target===actor)fail(403,'PROFILE_PROTECTED','Không sửa quyền Super Admin hoặc quyền của chính mình.');
      reasonText(plan.reason);
      if((!plan.before&&!directory)||hash(profileValue(plan.after,target,plan.before))!==hash(plan.after))fail(422,'PROFILE_REJECTED','Chỉ sửa hồ sơ có sẵn, không đổi trạng thái mật khẩu.');
      const saved=await engine.get('profilePlans',id);if(!saved||hash(saved)!==hash(plan)||hash({store,target,actor,id,...rest})!==digest)fail(409,'PLAN_CHANGED','Kế hoạch không khớp.');
      const {parent,collection}=location(store),ref=[...parent,collection,target],receipt=receiptPath(store,id),planRef=engine._ref('profilePlans',id),audit=[...auditPath(store),'super-admin-'+id];
      const prior=await engine._get(receipt);if(prior){const result=decodeFields(prior.fields);if(result.digest!==digest||result.actor!==actor)fail(409,'IDEMPOTENCY','Mã thao tác đã được dùng.');return result;}
      if(!plan.before){assertFreshPlan(plan);await directory.verify(target);}
      const lockRef=['superAdminAuthLocks',target];
      const refs=[receipt,planRef,audit,ref,lockRef,...(!engine.isolated?[rolloutRef]:[])];
      const tx=await engine._call(':beginTransaction',{options:{readWrite:{}}});if(typeof tx.transaction!=='string'||!tx.transaction)fail(502,'REST_FAILED','Không mở được giao dịch.');let committed=false;
      try{
        const docs=await engine._batchGet(refs,tx.transaction),read=p=>docs.get(engine.name(p)),old=read(receipt);
        if(old){const result=decodeFields(old.fields);if(result.digest!==digest||result.actor!==actor)fail(409,'IDEMPOTENCY','Mã thao tác đã được dùng.');return result;}
        assertFreshPlan(plan);
        if(read(lockRef)&&decodeFields(read(lockRef).fields).state!=='done')fail(409,'AUTH_REVIEW_REQUIRED','Tài khoản đang có thao tác Auth chưa hoàn tất.');
        if(!engine.isolated){const marker=read(rolloutRef);requireRollout(marker?decodeFields(marker.fields):null);}
        const storedDoc=read(planRef),current=read(ref);if(!storedDoc||decodeFields(storedDoc.fields).sha256!==hash(plan)||Boolean(current)!==Boolean(plan.before)||read(audit))fail(409,'STALE_PLAN','Hồ sơ hoặc kế hoạch đã thay đổi.');
        const rows=await profileRows(store,tx.transaction);checkProfileChange(rows.map(x=>x.row),target,plan.before,plan.after);
        if((rows.find(x=>x.row.id===target)?.doc.updateTime??null)!==(current?.updateTime??null))fail(409,'STALE_PLAN','Hồ sơ đã thay đổi.');
        const fields={displayName:plan.after.displayName,role:plan.after.role,active:plan.after.active};
        const result={...plan,at:new Date().toISOString()};
        if(!current)fields.mustChangePassword=true;
        const write=engine._write(ref,fields,current?{updateTime:current.updateTime}:{exists:false});if(current)write.updateMask={fieldPaths:Object.keys(fields)};
        const journal=engine._write(audit,{actor,target,action:'Đổi quyền Super Admin',receipt:result},{exists:false});journal.updateTransforms=[{fieldPath:'at',setToServerValue:'REQUEST_TIME'}];
        await engine._call(':commit',{transaction:tx.transaction,writes:[write,engine._write(receipt,result,{exists:false}),journal]});committed=true;return result;
      }finally{if(!committed)await engine._call(':rollback',{transaction:tx.transaction}).catch(()=>{});}
    }
  });
 }

 authLifecycleStore(){
  this.#assertWrite();if(!this.isolated)requireProductionRelease();
  const engine=this,ref=(store,uid)=>assertStore(store)==='bay-hai'?['users',validId(uid)]:['stores',store,'members',validId(uid)];
  const opposite=s=>s==='bay-hai'?'hai-soc':'bay-hai';
  const journal=p=>['superAdminAuthJournal',validId(p.id)],lock=p=>['superAdminAuthLocks',validId(p.uid)];
  const profile=d=>{if(!d)return null;const v=decodeFields(d.fields);return {displayName:v.displayName??'',role:v.role??null,active:v.active??null,mustChangePassword:v.mustChangePassword??null};};
  const pre=d=>d?{updateTime:d.updateTime}:{exists:false};
  const receipt=d=>d?decodeFields(d.fields):null;
  async function step(p,finish){engine.#assertWrite();if(!engine.isolated)requireProductionRelease();
   const saved=await engine.get('authPlans',p.id);if(!saved||hash(saved)!==hash(p))fail(409,'AUTH_PLAN','Kế hoạch Auth không khớp.');
   const target=ref(p.store,p.uid),other=ref(opposite(p.store),p.uid),jr=journal(p),lk=lock(p),planRef=engine._ref('authPlans',p.id),refs=[target,other,jr,lk,planRef,...(!engine.isolated?[rolloutRef]:[])];
   const tx=await engine._call(':beginTransaction',{options:{readWrite:{}}});if(typeof tx.transaction!=='string'||!tx.transaction)fail(502,'REST_FAILED','Không mở được giao dịch.');let committed=false;
   try{const docs=await engine._batchGet(refs,tx.transaction),read=r=>docs.get(engine.name(r)),j=receipt(read(jr)),l=receipt(read(lk)),cur=read(target),pr=profile(cur);
    if(j?.state==='done'){if(j.digest!==p.digest||j.actor!==p.actor)fail(409,'AUTH_PLAN','Nhật ký không khớp.');return j;}
    if(!engine.isolated)requireRollout(receipt(read(rolloutRef)));
    if(!read(planRef)||receipt(read(planRef)).sha256!==hash(p))fail(409,'AUTH_PLAN','Kế hoạch không khớp.');
    if(!finish){assertFreshPlan(p);if(j||l&&l.state!=='done')fail(409,'AUTH_REVIEW_REQUIRED','Tài khoản đang có thao tác chưa hoàn tất.');checkMembership(p,pr,profile(read(other)));}
    else if(!j||j.state!=='running'||j.digest!==p.digest||l?.id!==p.id||l.state!=='running'||hash(profile(read(other)))!==hash(stagedOtherProfile(p))||hash(pr)!==hash(stagedProfile(p)))fail(409,'AUTH_REVIEW_REQUIRED','Hồ sơ thay đổi trong khi xử lý Auth; không kích hoạt tự động.');
    const next=finish?finalProfile(p):stagedProfile(p),value={id:p.id,uid:p.uid,store:p.store,actor:p.actor,action:p.action,reason:p.reason,digest:p.digest,state:finish?'done':'running',before:p.before,after:next,...(p.action==='delete'?{otherBefore:p.otherBefore,otherAfter:finish?null:stagedOtherProfile(p)}:{}),at:new Date().toISOString()};
    const writes=[];const change=(ref,old,next)=>{if(hash(profile(old))===hash(next))return;if(next===null){if(old)writes.push({delete:engine.name(ref),currentDocument:pre(old)});return;}const w=engine._write(ref,next,pre(old));if(old)w.updateMask={fieldPaths:Object.keys(next)};writes.push(w);};change(target,cur,next);if(p.action==='delete')change(other,read(other),finish?null:stagedOtherProfile(p));
    writes.push(engine._write(jr,value,pre(read(jr))),engine._write(lk,{id:p.id,state:value.state},pre(read(lk))));
    await engine._call(':commit',{transaction:tx.transaction,writes});committed=true;return value;
   }finally{if(!committed)await engine._call(':rollback',{transaction:tx.transaction}).catch(()=>{});}
  }
  return Object.freeze({profile:async(s,u)=>profile(await engine._get(ref(s,u))),save:p=>engine.put('authPlans',p.id,p),plan:id=>engine.get('authPlans',id),status:async p=>receipt(await engine._get(journal(p))),claim:p=>step(p,false),finish:p=>step(p,true),async guard(p){const target=ref(p.store,p.uid),other=ref(opposite(p.store),p.uid),jr=journal(p),lk=lock(p),refs=[target,other,jr,lk,...(!engine.isolated?[rolloutRef]:[])];const rows=await engine._batchGet(refs),read=r=>rows.get(engine.name(r));if(!engine.isolated)requireRollout(receipt(read(rolloutRef)));const j=receipt(read(jr)),l=receipt(read(lk));if(j?.state!=='running'||j.digest!==p.digest||l?.id!==p.id||l.state!=='running'||hash(profile(read(other)))!==hash(stagedOtherProfile(p))||hash(profile(read(target)))!==hash(stagedProfile(p)))fail(409,'AUTH_REVIEW_REQUIRED','Trạng thái Auth hoặc hồ sơ thay đổi.');},async history(store){assertStore(store);const rows=await engine._query([],'superAdminAuthJournal',501);return rows.map(d=>receipt(d)).filter(r=>r.store===store).sort((a,b)=>String(b.at).localeCompare(String(a.at))).slice(0,100);}});
 }
 async _batchGet(parts,transaction){const names=parts.map(p=>this.name(p)),unique=[...new Set(names)];const res=await this._call(':batchGet',{documents:unique,transaction});if(!Array.isArray(res))fail(502,'REST_FAILED','Thiếu kết quả đọc giao dịch.');const result=new Map();for(const r of res){const name=r.found?.name??r.missing;if(!unique.includes(name)||result.has(name))fail(502,'REST_FAILED','Kết quả giao dịch không khớp.');result.set(name,r.found?requireDoc(r.found,name):null);}if(result.size!==unique.length)fail(502,'REST_FAILED','Thiếu bản ghi trong giao dịch.');return result;}
 async commit(plan,{job}={}){
  this.#assertWrite();
  const stored=await this.get('plans',plan.id);if(!stored||hash(stored)!==hash(plan))fail(409,'PLAN_CHANGED','Kế hoạch đã thay đổi.');
  const {digest,...body}=plan;if(hash(body)!==digest)fail(409,'PLAN_CHANGED','Mã kiểm tra không khớp.');
  if(!Array.isArray(plan.changes)||plan.changes.length>180)fail(413,'WRITE_LIMIT','Quá nhiều thay đổi.');
  const priorRef=this._ref('operations',plan.id),headRef=['superAdminControlSystem','head'],planRef=this._ref('plans',plan.id),scopes=Object.keys(plan.expected);if(!scopes.length||scopes.length>2)fail(422,'INVALID_STORE','Phạm vi cửa hàng không hợp lệ.');scopes.forEach(assertStore);
  const refs=[priorRef,headRef,planRef,...scopes.map(s=>['stores',s,'meta','state'])],changeRefs=[],keys=new Set();
  if(!this.isolated){requireProductionRelease();if(plan.changes.some(c=>c.after===null))fail(422,'PHYSICAL_DELETE_LOCKED','Chưa nghiệm thu xóa vật lý trên thiết bị offline.');refs.push(rolloutRef);}
  const restoreBackup = this.isolated && plan.restoreBackupId ? await this.get('backups',plan.restoreBackupId) : null;
  for(const change of plan.changes){
   assertStore(change.store);validId(change.id);
   const reservedAudit = change.collection==='audit' && change.id.startsWith('commit-');
   const fromBackup = reservedAudit && change.before===null && change.after!==null && change.id!==`commit-${plan.id}` &&
    restoreBackup?.stores?.[change.store]?.data?.audit?.some(row=>row.id===change.id && hash(row)===hash(change.after));
   if(!scopes.includes(change.store)||!DATA_COLLECTIONS.includes(change.collection)||change.before!==null&&change.before?.id!==change.id||change.after!==null&&change.after?.id!==change.id||change.before!==null&&immutable.has(change.collection)||reservedAudit&&!fromBackup)fail(422,'INVALID_CHANGE','Thay đổi ngoài phạm vi nghiệp vụ.');
   const ref=['stores',change.store,change.collection,change.id],key=this.name(ref);
   if(keys.has(key))fail(422,'INVALID_CHANGE','Trùng bản ghi trong giao dịch.');
   keys.add(key);changeRefs.push(ref);refs.push(ref);
  }
  if(job){if(job.id!==plan.jobId||job.value?.id!==job.id)fail(422,'INVALID_JOB','Tác vụ không khớp kế hoạch.');refs.push(this._ref('jobs',job.id));}
  const tx=await this._call(':beginTransaction',{options:{readWrite:{}}});if(typeof tx.transaction!=='string'||!tx.transaction)fail(502,'REST_FAILED','Không mở được giao dịch.');let committed=false;
  try{
    const rows=await this._batchGet(refs,tx.transaction),read=p=>rows.get(this.name(p)),prior=read(priorRef);if(prior){const receipt=decodeFields(prior.fields);if(receipt.digest!==digest)fail(409,'IDEMPOTENCY','Mã thao tác đã được dùng.');return receipt;}
    assertFreshPlan(plan);
    if(!this.isolated){const rollout=read(rolloutRef);requireRollout(rollout?decodeFields(rollout.fields):null);}
    const head=read(headRef),storedDoc=read(planRef);if((head?decodeFields(head.fields).recordHash:null)!==(plan.previousHash??null)||!storedDoc||decodeFields(storedDoc.fields).sha256!==hash(plan))fail(409,'STALE_PLAN','Nhật ký hoặc kế hoạch đã thay đổi.');
    const snapshots={};for(const store of scopes){const meta=recordMeta(read(['stores',store,'meta','state']));if(!sameMeta(meta,plan.expected[store]))fail(409,'STALE_PLAN','Phiên bản cửa hàng đã thay đổi.');snapshots[store]={meta,data:{audit:[]}};}
    for(let i=0;i<plan.changes.length;i++){const d=read(changeRefs[i]),change=plan.changes[i];if(hash(d?decodeFields(d.fields).value:null)!==hash(change.before))fail(409,'ROW_CONFLICT','Bản ghi đã thay đổi ngoài phiên bản.');}
    const receipt=committedRecord(plan,snapshots),pre=d=>d?{updateTime:d.updateTime}:{exists:false},writes=[];
    for(const [store,m] of Object.entries(receipt.afterMeta)){const ref=['stores',store,'meta','state'],envelope={revision:m.revision,mutationId:plan.id,updatedBy:plan.actor};writes.push(this._write(ref,{...envelope,auditId:m.auditId,adminEpoch:m.adminEpoch,...(m.generation===null?{}:{generation:m.generation})},pre(read(ref)),true));writes.push(this._write(['stores',store,'audit',m.auditId],{...envelope,value:snapshots[store].data.audit[0]},{exists:false},true));}
    for(let i=0;i<plan.changes.length;i++){const c=plan.changes[i],ref=changeRefs[i],m=receipt.afterMeta[c.store];if(c.after===null){ // Test-only physical deletion with atomic epoch invalidation; production remains locked.
      writes.push({delete:this.name(ref),currentDocument:pre(read(ref))});
    }else writes.push(this._write(ref,{revision:m.revision,mutationId:plan.id,updatedBy:plan.actor,value:c.after},pre(read(ref)),true));}
    writes.push(this._write(priorRef,receipt,{exists:false}),this._write(headRef,{id:receipt.id,recordHash:receipt.recordHash},pre(head)));
    if(job){const ref=this._ref('jobs',job.id),d=read(ref);if(!d||decodeFields(d.fields).summary?.cursor!==job.expectedCursor)fail(409,'STALE_JOB','Tiến độ tác vụ đã thay đổi.');const parts=chunksOf(job.value),old=decodeFields(d.fields);if(parts.length!==1||old.chunks!==1)fail(413,'JOB_LIMIT','Tác vụ lớn cần chia nhỏ.');const newWrites=this._blobWrites('jobs',job.id,job.value,pre(d));writes.push(...newWrites);}
    if(writes.length>200||byteLength(JSON.stringify(writes))>8*1024*1024)fail(413,'WRITE_LIMIT','Giao dịch vượt giới hạn an toàn.');
    await this._call(':commit',{transaction:tx.transaction,writes});committed=true;return receipt;
  }finally{if(!committed)await this._call(':rollback',{transaction:tx.transaction}).catch(()=>{});}
 }
}

export class PrivilegedRestSandbox extends RestTransactionEngine {
 constructor({host,project='demo-vlxd-superadmin',fetcher=fetch}={}){
  if(project!=='demo-vlxd-superadmin'||!/^127\.0\.0\.1:[0-9]{2,5}$/.test(host??'')||Number(host.split(':').at(-1))>65535)throw Error('REST sandbox chỉ nhận project thử nghiệm và host loopback 127.0.0.1.');
  const root=`projects/${project}/databases/(default)/documents`;
  super({root,base:`http://${host}/v1/${root}`,fetcher,authorization:async()=> 'Bearer owner',mayWrite:true,isolated:true});
 }
}
// Production connection to the SAME REST transaction engine, no live mutations.
// The facade never exposes _call, _write, credentials, or a user-selected endpoint.
export function createIamTransactionCandidate(secret,options={}){return createIamEngine(secret,options,false);}
export function createProductionWriter(secret,options={}){requireProductionRelease();const db=createIamEngine(secret,options,true);productionWriters.add(db);return db;}
function createIamEngine(secret,{fetcher=fetch,clock=()=>Date.now(),cryptoImpl=crypto,authLookup=false,authLifecycle=false,authSecret,apiKey}={},writable){
 let cfg;try{cfg=JSON.parse(secret);}catch{fail(503,'CREDENTIAL','Khóa dịch vụ không hợp lệ.');}
 if(cfg?.project_id!=='vlxd-bay-hai'||cfg?.client_email!=='vlxd-super-admin@vlxd-bay-hai.iam.gserviceaccount.com')fail(503,'CREDENTIAL','Cần đúng tài khoản dịch vụ Super Admin.');
 const token=googleServiceToken(secret,{fetcher,clock,cryptoImpl}),root='projects/vlxd-bay-hai/databases/(default)/documents';
 let authToken;
 if(writable&&(authLookup||authLifecycle)){
  try{authToken=googleAuthServiceToken(authSecret,{fetcher,clock,cryptoImpl});}
  catch{fail(503,'AUTH_CREDENTIAL','Chưa cấu hình tài khoản dịch vụ Firebase Auth riêng.');}
 }
 const engine=new RestTransactionEngine({root,base:`https://firestore.googleapis.com/v1/${root}`,fetcher,authorization:async()=>`Bearer ${await token()}`,mayWrite:writable,isolated:false});
 return Object.freeze({writable,isolated:false,snapshots:engine.snapshots.bind(engine),get:engine.get.bind(engine),list:engine.list.bind(engine),listPage:engine.listPage.bind(engine),businessHistory:engine.businessHistory.bind(engine),archiveBusinessHistory:engine.archiveBusinessHistory.bind(engine),headHash:engine.headHash.bind(engine),put:engine.put.bind(engine),commit:engine.commit.bind(engine),...(writable?{profileAdapter:engine.profileAdapter(authLookup?createAuthDirectory({token:authToken,fetcher}):null),...(authLifecycle?{authLifecycle:new AuthLifecycle({store:engine.authLifecycleStore(),auth:restIdentity({token:authToken,apiKey,fetcher,clock}),allowDelete:false})}:{})}: {})});
}
