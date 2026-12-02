import { createHash } from 'node:crypto';

export const STORES = Object.freeze({ 'bay-hai': 'Bảy Hải', 'hai-soc': 'Hai Sóc' });
export const COLLECTIONS = Object.freeze({ products: 'Hàng hóa và đơn vị', orders: 'Hóa đơn và giao dịch', customers: 'Khách hàng', deliveries: 'Giao hàng', stockMoves: 'Nhập xuất kho', payroll: 'Lương nhân viên', audit: 'Nhật ký nghiệp vụ', notifications: 'Thông báo', requests: 'Giao dịch đồng bộ' });
export const COPY_FIELDS = Object.freeze(['code', 'name', 'size', 'images', 'unit', 'secondaryUnit', 'ratio', 'price', 'supplier', 'minimum', 'note']);
export class ApiError extends Error {
  constructor(status, code, message) { super(message); this.status = status; this.code = code; }
}
export function assertStore(store) {
  if (!Object.hasOwn(STORES, store)) throw new ApiError(400, 'INVALID_STORE', 'Cửa hàng không hợp lệ.');
  return store;
}
export function assertCollection(collection) {
  if (!Object.hasOwn(COLLECTIONS, collection) && collection !== 'accounts') throw new ApiError(400, 'INVALID_COLLECTION', 'Loại dữ liệu không được phép.');
  return collection;
}
export function assertId(id) {
  if (typeof id !== 'string' || !id || id.length > 128 || /[\/\\\u0000-\u001f]/u.test(id) || id === '.' || id === '..') throw new ApiError(400, 'INVALID_ID', 'Mã dữ liệu không hợp lệ.');
  return id;
}
export function pageOptions(search) {
  const limit = Number(search.get('limit') ?? 25);
  if (!Number.isInteger(limit) || limit < 1 || limit > 100) throw new ApiError(400, 'INVALID_LIMIT', 'Mỗi trang từ 1 đến 100 dòng.');
  const after = search.get('after');
  if (after !== null) assertId(after);
  return { limit, after };
}
export function inventory(product) {
  if (!Array.isArray(product.lots)) return null;
  let stock = 0, reserved = 0;
  for (const lot of product.lots) {
    if (!Number.isSafeInteger(lot.area) || !Number.isSafeInteger(lot.reserved) || lot.reserved < 0) return null;
    stock += lot.area; reserved += lot.reserved;
    if (!Number.isSafeInteger(stock) || !Number.isSafeInteger(reserved)) return null;
  }
  const available = stock - reserved;
  if (!Number.isSafeInteger(available)) return null;
  return { stock, reserved, available, status: stock < 0 ? 'Tồn âm' : stock === 0 ? 'Hết tồn' : available < 0 ? 'Giữ vượt tồn' : available === 0 ? 'Đã giữ hết' : product.minimum > 0 && available <= product.minimum ? 'Sắp hết khả dụng' : 'Còn hàng' };
}
export function inspectRows(collection, rows) {
  const issues = [];
  const add = (id, message) => issues.push({ id, message });
  const sku = new Map();
  for (const row of rows) {
    const value = row.value;
    if (!value || value.id !== row.id) { add(row.id, 'ID trong dữ liệu không khớp document.'); continue; }
    if (collection === 'products') {
      const inv = inventory(value);
      if (!inv) add(row.id, 'Thiếu hoặc sai số lượng lô; không thể kết luận tồn kho.');
      else if (inv.stock < 0 || inv.available < 0) add(row.id, inv.status);
      if (sku.has(value.code)) add(row.id, `Trùng SKU với ${sku.get(value.code)} trong trang đang xem.`);
      sku.set(value.code, row.id);
    }
    if (collection === 'orders') {
      if (!['total', 'subtotal', 'ship'].every(key => Number.isSafeInteger(value[key]) && value[key] >= 0) || !Number.isSafeInteger(value.discount ?? 0) || (value.discount ?? 0) < 0) { add(row.id, 'Tiền không phải số nguyên VND hợp lệ.'); continue; }
      if (BigInt(value.total) !== BigInt(value.subtotal) + BigInt(value.ship)) add(row.id, 'Tổng thanh toán không khớp tiền hàng sau giảm giá + phí giao.');
      if (Array.isArray(value.lines) && value.lines.every(line => Number.isSafeInteger(line.amount))) {
        const goods = value.lines.reduce((sum, line) => sum + BigInt(line.amount), 0n);
        if (goods !== BigInt(value.subtotal) + BigInt(value.discount ?? 0)) add(row.id, 'Tổng dòng hàng không khớp tiền hàng trước giảm giá.');
      }
      if (Array.isArray(value.payments)) {
        if (value.payments.some(payment => !Number.isSafeInteger(payment.amount) || payment.amount < 0)) add(row.id, 'Khoản thu không hợp lệ.');
        else if (value.payments.filter(payment => !payment.voided).reduce((sum, payment) => sum + BigInt(payment.amount), 0n) > BigInt(value.total)) add(row.id, 'Tổng khoản thu hiệu lực vượt giá trị đơn.');
      }
    }
  }
  return { scope: 'Chỉ các dòng đã tải; không phải đối soát toàn kho hoặc Outbox trên thiết bị.', issues };
}
function canonicalUnit(product) {
  const raw = String(product.unit || product.size || '').trim().toLowerCase().replaceAll(' ', '');
  return ['m3', 'm^3', 'm³'].includes(raw) ? 'm³' : ['m2', 'm^2', 'm²'].includes(raw) ? 'm²' : product.unit?.trim() || 'm²';
}
function conversion(product) {
  const base = canonicalUnit(product);
  return [base, product.ratio > 0 ? String(product.secondaryUnit || (base === 'm³' ? '' : 'thùng')) : '', product.ratio ?? 0];
}
function validCatalog(value) {
  return typeof value.id === 'string' && typeof value.code === 'string' && /^[A-Za-z0-9_-]{1,40}$/.test(value.code) && typeof value.name === 'string' && value.name.trim().length > 0 && Number.isSafeInteger(value.price) && value.price > 0 && Number.isSafeInteger(value.ratio) && value.ratio >= 0 && Number.isSafeInteger(value.minimum) && value.minimum >= 0 && Array.isArray(value.images) && value.images.length <= 11 && value.images.every(image => typeof image === 'string') && ['size', 'supplier', 'unit', 'secondaryUnit', 'note'].every(key => value[key] === undefined || typeof value[key] === 'string') && (value.unit?.trim().length ?? 0) <= 40 && (value.secondaryUnit?.trim().length ?? 0) <= 40;
}
export function planCatalogCopy({ source, target, fields, strategy = 'skip', sourceRows, targetRows, revisions }) {
  assertStore(source); assertStore(target);
  if (source === target) throw new ApiError(400, 'SAME_STORE', 'Chọn hai cửa hàng khác nhau.');
  if (!Array.isArray(fields) || !fields.length || new Set(fields).size !== fields.length || fields.some(field => !COPY_FIELDS.includes(field))) throw new ApiError(400, 'INVALID_FIELDS', 'Chỉ sao chép các trường danh mục cho phép.');
  if (!['skip', 'update'].includes(strategy)) throw new ApiError(400, 'INVALID_STRATEGY', 'Chọn bỏ qua hoặc cập nhật các trường đã chọn.');
  const rows = [], seen = new Set();
  for (const row of sourceRows) {
    const value = row.value;
    const conflicts = targetRows.filter(item => item.value?.code === value?.code);
    const existing = conflicts[0];
    if (!value || value.id !== row.id || typeof value.code !== 'string' || !/^[A-Za-z0-9_-]{1,40}$/.test(value.code) || seen.has(value.code) || conflicts.length > 1) { rows.push({ sourceId: row.id, status: 'conflict', reason: 'Sai ID hoặc trùng SKU. Cần đối chiếu thủ công.' }); continue; }
    seen.add(value.code);
    if (value.deleted || value.archivedFromLists) { rows.push({ sourceId: row.id, status: 'conflict', reason: 'Nguồn đã xóa mềm/ẩn; không tự khôi phục sang cửa hàng khác.' }); continue; }
    if (existing && strategy === 'skip') { rows.push({ sourceId: row.id, targetId: existing.id, status: 'skip', reason: 'SKU đã tồn tại.' }); continue; }
    if (existing && (existing.value.deleted || existing.value.archivedFromLists)) { rows.push({ sourceId: row.id, targetId: existing.id, status: 'conflict', reason: 'SKU đích đã xóa hoặc ẩn. Khôi phục/đối chiếu thủ công trước khi cập nhật.' }); continue; }
    if (fields.some(field => ['price', 'ratio', 'minimum'].includes(field) && !Number.isSafeInteger(value[field]))) { rows.push({ sourceId: row.id, status: 'conflict', reason: 'Nguồn thiếu hoặc sai giá/quy đổi/ngưỡng; không tự đoán giá trị.' }); continue; }
    const patch = Object.fromEntries(fields.filter(field => Object.hasOwn(value, field)).map(field => [field, structuredClone(value[field])]));
    // An absent optional source field clears that selected catalog field only.
    for (const field of fields) if (!Object.hasOwn(value, field)) patch[field] = ['images'].includes(field) ? [] : ['ratio', 'minimum'].includes(field) ? 0 : '';
    const after = existing ? { ...structuredClone(existing.value), ...patch } : { id: value.code, code: value.code, name: '', size: '', supplier: '', unit: '', secondaryUnit: '', price: 0, ratio: 0, minimum: 0, active: value.active === true, images: [], ...patch, lots: [] };
    const collision = targetRows.find(item => item.id === after.id && item.id !== existing?.id);
    if (!validCatalog(after) || collision || (existing && existing.value.id !== existing.id)) { rows.push({ sourceId: row.id, status: 'conflict', reason: 'Thiếu trường bắt buộc, sai dữ liệu hoặc ID đích đã dùng.' }); continue; }
    if (existing && JSON.stringify(conversion(existing.value)) !== JSON.stringify(conversion(after))) { rows.push({ sourceId: row.id, targetId: existing.id, status: 'conflict', reason: 'Khác đơn vị/quy đổi: không tự ghi đè sản phẩm đích.' }); continue; }
    rows.push({ sourceId: row.id, targetId: after.id, status: existing ? 'update' : 'create', before: existing ? structuredClone(existing.value) : null, after, patch: existing ? patch : after });
  }
  const plan = { source, target, strategy, fields, revisions, rows, executable: false, warnings: ['Chỉ xem trước; chưa ghi dữ liệu, chưa tạo backup.', 'Outbox trên thiết bị offline chưa thể kiểm chứng từ website.', 'Muốn áp dụng phải có backup, kiểm tra lại revision/generation, checkpoint và idempotency phía server.'] };
  return { ...plan, digest: createHash('sha256').update(JSON.stringify(plan)).digest('hex') };
}

// Independent high-entropy access secret; not an OTP or phishing-resistant MFA.
// Only SHA-256 verifiers are configured on the server. Never log the header.
import {timingSafeEqual} from 'node:crypto';

export function accessKeyDigest(uid,key){return createHash('sha256').update(`vlxd-super-admin-access-v1\0${uid}\0${key}`,'utf8').digest('hex');}
export function validatedAccessVerifiers(env,accounts){
 const configError=()=>{throw new ApiError(503,'ACCESS_KEY_CONFIG','Chưa cấu hình mã truy cập riêng cho cả hai tài khoản.');};
 let map;try{map=JSON.parse(env.VLXD_ACCESS_VERIFIERS);}catch{configError();}
 if(!map||Object.getPrototypeOf(map)!==Object.prototype||Object.keys(map).length!==accounts.size||[...accounts.keys()].some(uid=>!Object.hasOwn(map,uid)||typeof map[uid]!=='string'||! /^[a-f0-9]{64}$/.test(map[uid]))||new Set(Object.values(map)).size!==accounts.size)configError();
 return map;
}
export function requireAccessKey(request,actor,env,accounts){
 const map=validatedAccessVerifiers(env,accounts);
 const key=request.headers.get('X-VLXD-Access-Key')??'';
 if(!/^[a-f0-9]{64}$/.test(key)||!Object.hasOwn(map,actor.uid)||!timingSafeEqual(Buffer.from(accessKeyDigest(actor.uid,key),'hex'),Buffer.from(map[actor.uid],'hex')))throw new ApiError(403,'ACCESS_KEY_REQUIRED','Mã truy cập quản trị không đúng hoặc chưa được nhập.');
}

const createLiveReader=(()=>{
// Server-side Google OAuth credential exchange, not wired to the public Worker
// in this candidate. No key is bundled and no credential ever reaches UI/logs.
const TOKEN_URL='https://oauth2.googleapis.com/token';
const SCOPE='https://www.googleapis.com/auth/datastore';
const AUTH_SCOPE='https://www.googleapis.com/auth/cloud-platform';
const AUTH_SERVICE_ACCOUNT='vlxd-super-admin-auth@vlxd-bay-hai.iam.gserviceaccount.com';
const bytes=s=>new TextEncoder().encode(s);
const base64url=b=>{let text='';for(const n of new Uint8Array(b))text+=String.fromCharCode(n);return btoa(text).replaceAll('+','-').replaceAll('/','_').replace(/=+$/,'');};
function parseSecret(secret){
 let value;try{value=JSON.parse(secret);}catch{throw Error('Thông tin xác thực máy chủ không hợp lệ.');}
 if(value?.type!=='service_account'||value.project_id!=='vlxd-bay-hai'||typeof value.client_email!=='string'||!value.client_email.endsWith('@vlxd-bay-hai.iam.gserviceaccount.com')||typeof value.private_key!=='string'||!value.private_key.startsWith('-----BEGIN PRIVATE KEY-----')||value.private_key.length>16000)throw Error('Cần tài khoản dịch vụ riêng của dự án VLXD.');
 const raw=value.private_key.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g,'');let der;try{der=Uint8Array.from(atob(raw),c=>c.charCodeAt(0));}catch{throw Error('Khóa máy chủ không hợp lệ.');}return {email:value.client_email,der};
}
function googleServiceToken(secret,{fetcher=fetch,clock=()=>Date.now(),cryptoImpl=crypto}={}){
 return serviceToken(parseSecret(secret),SCOPE,fetcher,clock,cryptoImpl);
}
function googleAuthServiceToken(secret,{fetcher=fetch,clock=()=>Date.now(),cryptoImpl=crypto}={}){
 const cfg=parseSecret(secret);
 if(cfg.email!==AUTH_SERVICE_ACCOUNT)throw Error('Cần tài khoản dịch vụ Firebase Auth riêng.');
 return serviceToken(cfg,AUTH_SCOPE,fetcher,clock,cryptoImpl);
}
function serviceToken(cfg,scope,fetcher,clock,cryptoImpl){
 let cached=null,pending=null,keyPromise;
 async function exchange(){
  const now=Math.floor(clock()/1000);if(cached&&cached.expires>now+90)return cached.token;
  try{
   keyPromise??=cryptoImpl.subtle.importKey('pkcs8',cfg.der,{name:'RSASSA-PKCS1-v1_5',hash:'SHA-256'},false,['sign']);
   const key=await keyPromise,head=base64url(bytes(JSON.stringify({alg:'RS256',typ:'JWT'}))),body=base64url(bytes(JSON.stringify({iss:cfg.email,scope,aud:TOKEN_URL,iat:now,exp:now+3600}))),unsigned=head+'.'+body;
   const signature=await cryptoImpl.subtle.sign('RSASSA-PKCS1-v1_5',key,bytes(unsigned));
   const response=await fetcher(TOKEN_URL,{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:new URLSearchParams({grant_type:'urn:ietf:params:oauth:grant-type:jwt-bearer',assertion:unsigned+'.'+base64url(signature)}),redirect:'manual',signal:AbortSignal.timeout(15000)});
   if(!response.ok)throw Error();const data=await response.json();const seconds=Number(data.expires_in);if(typeof data.access_token!=='string'||data.access_token.length<20||data.access_token.length>8192||String(data.token_type).toLowerCase()!=='bearer'||!Number.isSafeInteger(seconds)||seconds<60||seconds>3600)throw Error();cached={token:data.access_token,expires:now+seconds};return cached.token;
  }catch{throw Error('Không xác thực được tài khoản dịch vụ máy chủ. Kiểm tra cấu hình quyền IAM ở nơi quản lý bí mật.');}
 }
 return async()=>{if(pending)return pending;pending=exchange();try{return await pending;}finally{pending=null;}};
}

// Live IAM transport, intentionally read-only. Never expose credentials to browser.
// Credentials are server-side only. Never use this as a browser module.
const project='vlxd-bay-hai';
const serviceEmail='vlxd-super-admin@vlxd-bay-hai.iam.gserviceaccount.com';
const root=`projects/${project}/databases/(default)/documents`;
const base=`https://firestore.googleapis.com/v1/${root}`;
const fail=(status,code,message)=>{throw new ApiError(status,code,message);};
const key=id=>encodeURIComponent(assertId(id));
const projections={products:['id','code','name','size','unit','secondaryUnit','ratio','price','minimum','supplier','active','deleted','archivedFromLists','lots'],orders:['id','customerName','customerId','customerPhone','customerAddress','at','soldAt','returnedAt','status','subtotal','discount','ship','total','payments','lines','lastPartialReturnId'],customers:['id','name','phone','address','active','receivableAdjustment','receivedAdjustment'],accounts:['displayName','role','active','mustChangePassword']};
function fields(obj={}){if(!obj||typeof obj!=='object'||Array.isArray(obj))fail(422,'BAD_FIELDS','Dữ liệu Firebase không hợp lệ.');return Object.fromEntries(Object.entries(obj).map(([k,v])=>{if(['__proto__','constructor','prototype'].includes(k))fail(422,'BAD_FIELDS','Tên trường không hợp lệ.');return[k,decode(v)];}));}
function decode(v){if(!v||typeof v!=='object')fail(422,'BAD_VALUE','Dữ liệu Firebase không hợp lệ.');if('nullValue'in v)return null;if(typeof v.stringValue==='string')return v.stringValue;if(typeof v.timestampValue==='string')return v.timestampValue;if(typeof v.booleanValue==='boolean')return v.booleanValue;if('integerValue'in v){const n=Number(v.integerValue);if(!/^-?\d+$/.test(String(v.integerValue))||!Number.isSafeInteger(n))fail(422,'BAD_NUMBER','Số vượt giới hạn an toàn.');return n;}if('doubleValue'in v&&Number.isFinite(v.doubleValue))return v.doubleValue;if('mapValue'in v)return fields(v.mapValue.fields);if('arrayValue'in v)return(v.arrayValue.values??[]).map(decode);fail(422,'BAD_VALUE','Kiểu dữ liệu chưa hỗ trợ.');}
function locate(store,collection){assertStore(store);assertCollection(collection);return collection==='accounts'?(store==='bay-hai'?{parent:'',collection:'users'}:{parent:`/stores/${store}`,collection:'members'}):{parent:`/stores/${store}`,collection};}
function safeRow(doc,expectedPrefix,collection){if(typeof doc?.name!=='string'||!doc.name.startsWith(expectedPrefix))fail(422,'BAD_DOCUMENT','Bản ghi không đúng phạm vi.');const id=assertId(doc.name.slice(expectedPrefix.length));const data=fields(doc.fields);if(collection==='accounts'){const {displayName,role,active,mustChangePassword}=data;return {id,revision:null,value:{id,displayName,role,active,mustChangePassword}};}if(!data.value||data.value.id!==id||!Number.isSafeInteger(data.revision)||data.revision<0)fail(422,'BAD_DOCUMENT','Mã hoặc phiên bản bản ghi không hợp lệ.');return{id,revision:data.revision,value:data.value};}
function createLiveReader(secret,{fetcher=fetch,clock=()=>Date.now(),cryptoImpl=crypto}={}){
 let cfg;try{cfg=JSON.parse(secret);}catch{fail(503,'CREDENTIAL','Khóa dịch vụ không hợp lệ.');}
 if(cfg?.client_email!==serviceEmail||cfg?.project_id!==project)fail(503,'CREDENTIAL','Cần đúng Service Account VLXD Super Admin.');
 const getToken=googleServiceToken(secret,{fetcher,clock,cryptoImpl});
 // Closure: no arbitrary URL, caller-supplied body, or write endpoint is exposed.
 async function call(suffix,body,missing=false){let token;try{token=await getToken();}catch{fail(503,'LIVE_AUTH_FAILED','Không xác thực được dịch vụ Firestore. Kiểm tra IAM trên máy chủ.');}let response;try{response=await fetcher(base+suffix,{method:body===undefined?'GET':'POST',headers:{Authorization:`Bearer ${token}`,...(body===undefined?{}:{'Content-Type':'application/json'})},...(body===undefined?{}:{body:JSON.stringify(body)}),redirect:'manual',signal:AbortSignal.timeout(15000)});}catch(e){const timeout=e?.name==='TimeoutError'||e?.name==='AbortError';fail(timeout?504:502,timeout?'LIVE_READ_TIMEOUT':'LIVE_READ_NETWORK','Không nhận được phản hồi Firestore. Dữ liệu chưa được tải; thử tải lại trang.');}if(response.status===404&&missing)return null;if(response.status===401||response.status===403)fail(403,'LIVE_IAM_DENIED','Dịch vụ máy chủ không có quyền đọc Firestore. Kiểm tra IAM.');if(response.status===429)fail(429,'LIVE_RATE_LIMIT','Firestore đang giới hạn yêu cầu; tải lại sau.');if(!response.ok)fail(502,'LIVE_READ_FAILED','Không đọc được Firestore.');const reader=response.body?.getReader();if(!reader)fail(502,'LIVE_READ_FAILED','Thiếu phản hồi Firestore.');let bytes=0,text='';const decoder=new TextDecoder();for(;;){const {done,value}=await reader.read();if(done)break;bytes+=value.byteLength;if(bytes>8*1024*1024){await reader.cancel();fail(413,'READ_LIMIT','Phản hồi quá lớn; giảm số bản ghi mỗi trang.');}text+=decoder.decode(value,{stream:true});}text+=decoder.decode();try{return JSON.parse(text);}catch{fail(502,'LIVE_READ_FAILED','Phản hồi Firestore không hợp lệ.');}}
 async function meta(store){const path=`/stores/${assertStore(store)}/meta/state`;const doc=await call(path,undefined,true);if(!doc)return {revision:0,generation:null,adminEpoch:0,exists:false};if(doc.name!==root+path)fail(422,'BAD_DOCUMENT','Metadata sai phạm vi.');const x=fields(doc.fields);if(!Number.isSafeInteger(x.revision)||x.revision<0||x.generation!=null&&typeof x.generation!=='string')fail(422,'BAD_META','Phiên bản cửa hàng không hợp lệ.');if(x.adminEpoch!=null&&(!Number.isSafeInteger(x.adminEpoch)||x.adminEpoch<0))fail(422,'BAD_META','Phiên bản quản trị không hợp lệ.');return{revision:x.revision,generation:x.generation??null,adminEpoch:x.adminEpoch??0,exists:true};}
 async function detail(store,collection,id){const p=locate(store,collection),prefix=`${p.parent}/${p.collection}/`;const d=await call(prefix+key(id),undefined,true);if(!d)fail(404,'NOT_FOUND','Không tìm thấy bản ghi.');if(d.name!==root+prefix+id)fail(422,'BAD_DOCUMENT','Bản ghi không đúng mã yêu cầu.');return safeRow(d,root+prefix,collection);}
 async function list(store,collection,{limit=10,after}={}){if(!Number.isSafeInteger(limit)||limit<1||limit>25)fail(400,'PAGE_LIMIT','Mỗi trang tối đa 25 bản ghi.');const p=locate(store,collection),prefix=`${root}${p.parent}/${p.collection}/`,before=await meta(store),query={from:[{collectionId:p.collection}],orderBy:[{field:{fieldPath:'__name__'},direction:'ASCENDING'}],limit:limit+1};if(after!==undefined&&after!==null){assertId(after);query.startAt={values:[{referenceValue:prefix+after}],before:false};}if(projections[collection])query.select={fields:projections[collection].map(fieldPath=>({fieldPath:collection==='accounts'?fieldPath:`value.${fieldPath}`})).concat(collection==='accounts'?[]:[{fieldPath:'revision'}])};const result=await call(p.parent+':runQuery',{structuredQuery:query});if(!Array.isArray(result)||result.some(x=>!x.document&&!x.readTime&&!x.done))fail(422,'BAD_QUERY','Kết quả truy vấn không hợp lệ.');const docs=result.filter(x=>x.document).map(x=>x.document);if(docs.length>limit+1)fail(422,'BAD_QUERY','Kết quả vượt giới hạn.');if(JSON.stringify(before)!==JSON.stringify(await meta(store)))fail(409,'STALE_READ','Dữ liệu vừa thay đổi. Tải lại trang.');const rows=docs.slice(0,limit).map(d=>safeRow(d,prefix,collection));return{meta:before,rows,next:docs.length>limit?rows.at(-1).id:null};}
 async function overview(store){assertStore(store);const before=await meta(store);const counts=Object.fromEntries(await Promise.all(['products','orders','customers','stockMoves'].map(async collection=>{const result=await call(`/stores/${store}:runAggregationQuery`,{structuredAggregationQuery:{structuredQuery:{from:[{collectionId:collection}]},aggregations:[{alias:'n',count:{}}]}});if(!Array.isArray(result))fail(422,'BAD_QUERY','Kết quả thống kê không hợp lệ.');const count=decode(result.find(x=>x.result)?.result?.aggregateFields?.n);if(!Number.isSafeInteger(count)||count<0)fail(422,'BAD_QUERY','Số lượng không hợp lệ.');return[collection,count];})));if(JSON.stringify(before)!==JSON.stringify(await meta(store)))fail(409,'STALE_READ','Dữ liệu vừa thay đổi. Tải lại trang.');return {meta:before,counts,financials:null,financialsUnavailable:'Chưa tổng hợp tiền toàn kho. Xem chi tiết tại từng mục.',telemetry:null,backup:null};}
 return Object.freeze({meta,detail,list,overview,writable:false,isolated:false});
}

return createLiveReader;
})();

// Live catalog maintenance through existing user permissions; no Admin SDK, no raw patch route.
const LIVE_GENERATION='reset-20261113';
const CATALOG_FIELDS=new Set(['price','supplier','minimum','note','active','lifecycle']);
const LIVE_LIMIT=5;
const liveFail=(s,c,m)=>{throw new ApiError(s,c,m)};
const liveHash=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
const liveStr=x=>({stringValue:x});
const liveInt=x=>({integerValue:String(x)});
const liveVal=x=>typeof x==='number'?liveInt(x):typeof x==='boolean'?{booleanValue:x}:liveStr(x);
const liveDocId=x=>{assertId(x);if(!/^[A-Za-z0-9_-]{1,128}$/.test(x))liveFail(422,'ID','Mã nội bộ cũ không được hỗ trợ chỉnh sửa online.');return x;};
const livePlain=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
function liveInput(raw,apply){
 if(!livePlain(raw)||Object.keys(raw).some(k=>!['store','ids','field','value','reason','operationId','digest'].includes(k)))liveFail(400,'INVALID_INPUT','Thông tin thay đổi không hợp lệ.');
 const {store,ids,field,value,reason,operationId,digest}=raw;assertStore(store);
 if(!Array.isArray(ids)||ids.length<1||ids.length>LIVE_LIMIT||new Set(ids).size!==ids.length)liveFail(400,'LIMIT','Chọn từ 1 đến 5 hàng hóa mỗi lần lưu.');
 ids.forEach(liveDocId);if(!CATALOG_FIELDS.has(field))liveFail(400,'FIELD','Thông tin này chưa hỗ trợ sửa trực tuyến.');
 if(typeof reason!=='string'||reason.trim().length<5||reason.length>300)liveFail(400,'REASON','Nhập lý do từ 5 đến 300 ký tự.');
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(operationId??''))liveFail(400,'OPERATION','Mã thao tác không hợp lệ.');
 if(apply&&!/^[0-9a-f]{64}$/.test(digest??''))liveFail(400,'REVIEW','Cần xem trước rồi xác nhận.');
 if(field==='price'&&(!Number.isSafeInteger(value)||value<1||value>1000000000))liveFail(422,'PRICE','Giá bán phải là số nguyên từ 1 đến 1 tỷ đồng.');
 if(field==='minimum'&&(!Number.isSafeInteger(value)||value<0||value>1000000000000))liveFail(422,'MINIMUM','Ngưỡng tồn không hợp lệ.');
 if(['supplier','note'].includes(field)&&(typeof value!=='string'||value.length>(field==='note'?1000:300)||/[\u0000-\u0008\u000b-\u001f]/.test(value)))liveFail(422,'TEXT','Nội dung quá dài hoặc không hợp lệ.');
 if(field==='lifecycle'&&!['delete','hide','restore'].includes(value))liveFail(422,'STATUS','Thao tác hàng hóa không hợp lệ.');
 if(field==='active'&&typeof value!=='boolean')liveFail(422,'STATUS','Trạng thái không hợp lệ.');
 return {store,ids:[...ids].sort(),field,value:typeof value==='string'?value.trim():value,reason:reason.trim(),operationId};
}
async function liveBody(request){
 if(!/^application\/json(?:\s*;|$)/i.test(request.headers.get('content-type')??''))liveFail(415,'CONTENT','Dữ liệu gửi không hợp lệ.');
 const reader=request.body?.getReader();if(!reader)liveFail(400,'BODY','Thiếu thông tin.');let n=0;const decoder=new TextDecoder('utf-8',{fatal:true});let text='';try{while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>16384){await reader.cancel();liveFail(413,'BODY','Yêu cầu quá lớn.');}text+=decoder.decode(value,{stream:true});}text+=decoder.decode();return JSON.parse(text);}catch(e){if(e instanceof ApiError)throw e;liveFail(400,'BODY','Không đọc được yêu cầu.');}
}
function liveAuth(actor){
 const now=Math.floor(Date.now()/1000);
 if(now-actor.authTime>300)liveFail(401,'REAUTH_REQUIRED','Để sửa dữ liệu thật, hãy đăng nhập lại rồi thực hiện trong vòng 5 phút.');
 // The old admin password was disclosed. Require a password update after disclosure, not a client-side checkbox.
 if(actor.email==='admin@accounts.bayhai.invalid'&&!(actor.passwordUpdatedAt>Date.parse('2026-11-24T17:34:00Z')))liveFail(403,'PASSWORD_CHANGE_REQUIRED','Tài khoản admin cần đổi mật khẩu mạnh trước khi chỉnh sửa trực tuyến.');
}
function liveBackend(actor,fetcher){
 const base=`https://firestore.googleapis.com/v1/${root}`;
 const auth={Authorization:`Bearer ${actor.token}`};
 async function get(p,optional=false){const r=await fetcher(base+'/'+p,{headers:auth});if(r.status===404&&optional)return null;if(r.status===403)liveFail(403,'STORE_PERMISSION','Tài khoản chưa có quyền tại cửa hàng này.');if(r.status===401)liveFail(401,'LOGIN_REQUIRED','Phiên hết hạn.');if(!r.ok)liveFail(502,'READ_FAILED','Không đọc được dữ liệu.');return r.json();}
 async function commit(writes){let r;try{r=await fetcher(base+':commit',{method:'POST',headers:{...auth,'Content-Type':'application/json'},body:JSON.stringify({writes})});}catch{liveFail(502,'COMMIT_UNKNOWN','Chưa xác nhận được kết quả. Bấm lại Xác nhận với cùng bản xem trước để kiểm tra, không tạo thao tác mới.');}if(!r.ok){const e=await r.json().catch(()=>({}));if([409,412].includes(r.status)||['ABORTED','FAILED_PRECONDITION','ALREADY_EXISTS'].includes(e.error?.status))liveFail(409,'STALE_PLAN','Dữ liệu vừa thay đổi. Xem trước lại.');if(r.status===403)liveFail(403,'STORE_PERMISSION','Kho dữ liệu từ chối thay đổi; không có dữ liệu nào được lưu.');if(r.status===429)liveFail(429,'QUOTA','Đã đạt giới hạn miễn phí. Thử lại sau.');liveFail(502,'COMMIT_UNKNOWN','Chưa xác nhận được kết quả. Bấm lại Xác nhận với cùng bản xem trước để kiểm tra, không tạo thao tác mới.');}return r.json();}
 async function history(store,collection){
  // Bound the read: a truncated scan never proves that deletion is safe.
  const response=await fetcher(base+`/stores/${store}:runQuery`,{method:'POST',headers:{...auth,'Content-Type':'application/json'},body:JSON.stringify({structuredQuery:{from:[{collectionId:collection}],limit:201}})});
  if(!response.ok)liveFail(403,'HISTORY_UNAVAILABLE','Không kiểm tra được lịch sử. Chưa xóa hàng.');
  const reader=response.body?.getReader();if(!reader)liveFail(422,'HISTORY_UNAVAILABLE','Không kiểm tra được lịch sử.');const decoder=new TextDecoder();let text='',bytes=0;while(true){const {value,done}=await reader.read();if(done)break;bytes+=value.byteLength;if(bytes>512000){await reader.cancel();liveFail(422,'HISTORY_LIMIT','Lịch sử quá lớn để kiểm tra trực tuyến. Hãy dùng Ngừng bán hoặc Ẩn hàng hết tồn.');}text+=decoder.decode(value,{stream:true});}text+=decoder.decode();
  const result=JSON.parse(text);if(!Array.isArray(result))liveFail(422,'HISTORY_UNAVAILABLE','Không kiểm tra được lịch sử.');
  const docs=result.filter(x=>x.document).map(x=>x.document);if(docs.length>200||result.some(x=>!x.document&&!x.readTime&&!x.done))liveFail(422,'HISTORY_LIMIT','Lịch sử vượt phạm vi kiểm tra an toàn. Hãy dùng Ngừng bán hoặc Ẩn hàng hết tồn.');
  return docs.map(doc=>{if(!doc.fields?.value?.mapValue)liveFail(422,'HISTORY_UNAVAILABLE','Có chứng từ thiếu dữ liệu; chưa xóa hàng.');return JSON.stringify(fields(doc.fields).value);});
 }
 return {get,commit,history};
}
function liveValidateDoc(doc,path){if(!doc||doc.name!==root+'/'+path||typeof doc.updateTime!=='string'||!doc.fields)liveFail(422,'INVALID_ROW','Bản ghi thiếu thông tin phiên bản; chưa thể sửa.');}
async function livePlan(db,actor,input){
 const {store,ids,field,value,operationId}=input,prefix=`stores/${store}`;
 const [meta,...docs]=await Promise.all([db.get(`${prefix}/meta/state`),...ids.map(id=>db.get(`${prefix}/products/${encodeURIComponent(id)}`))]);
 liveValidateDoc(meta,`${prefix}/meta/state`);const m=fields(meta.fields);
 if(m.generation!==LIVE_GENERATION||!Number.isSafeInteger(m.revision)||m.revision<1||m.revision>=Number.MAX_SAFE_INTEGER)liveFail(409,'VERSION','Phiên bản kho dữ liệu chưa tương thích; không ghi thay đổi.');
 const rows=[];
 if(field==='lifecycle'){const profile=await db.get(store==='bay-hai'?`users/${actor.uid}`:`${prefix}/members/${actor.uid}`);const p=fields(profile.fields);if(p.role!=='owner'||p.active!==true||p.mustChangePassword!==false)liveFail(403,'OWNER_REQUIRED','Cần quyền Chủ cửa hàng để xóa, ẩn hoặc khôi phục hàng.');}
 for(let i=0;i<docs.length;i++){
  const doc=docs[i],id=ids[i];liveValidateDoc(doc,`${prefix}/products/${id}`);const env=fields(doc.fields),p=env.value;
  if(!p||p.id!==id||!Number.isSafeInteger(env.revision)||env.revision<1||env.revision>m.revision||(field!=='lifecycle'&&(p.deleted===true||p.archivedFromLists===true))||typeof p.active!=='boolean'||typeof p.name!=='string'||typeof p.code!=='string')liveFail(422,'PRODUCT_STATE','Hàng đã xóa/ẩn hoặc thiếu thông tin; không sửa bằng thao tác này.');
  if(field==='lifecycle'){
   if(!Array.isArray(p.lots)||p.lots.some(l=>!l||!Number.isSafeInteger(l.area)||l.area<0||!Number.isSafeInteger(l.reserved??0)||(l.reserved??0)<0))liveFail(422,'PRODUCT_STATE','Lô hàng chưa hợp lệ. Chưa thay đổi trạng thái.');
   const previous={active:p.active,deleted:p.deleted===true,archivedFromLists:p.archivedFromLists===true};
   const zero=p.lots.every(l=>l.area===0&&(l.reserved??0)===0);
   let next;
   if(value==='delete'){if(previous.deleted||previous.archivedFromLists||p.lots.length!==0||!p.code.trim())liveFail(422,'PRODUCT_USED',`${p.name}: chỉ xóa hàng chưa từng nhập kho hoặc sử dụng. Có thể ngừng bán hoặc ẩn hàng hết tồn.`);next={active:false,deleted:true,archivedFromLists:false};}
   if(value==='hide'){if(previous.deleted||previous.archivedFromLists||previous.active||!zero)liveFail(422,'PRODUCT_USED',`${p.name}: chỉ ẩn hàng đã ngừng bán, không còn tồn và không giữ hàng.`);next={...previous,archivedFromLists:true};}
   if(value==='restore'){if(previous.deleted){if(!zero)liveFail(422,'PRODUCT_USED',`${p.name}: cần đối chiếu tồn trước khi khôi phục.`);next={active:true,deleted:false,archivedFromLists:false};}else if(previous.archivedFromLists)next={...previous,archivedFromLists:false};else liveFail(422,'PRODUCT_STATE','Hàng chưa xóa hoặc ẩn. Dùng Kinh doanh lại nếu cần.');}
   rows.push({id,name:p.name,code:p.code,previous,next,changed:true,version:doc.updateTime});continue;
  }
  const previous=p[field]??(['supplier','note'].includes(field)?'':null);
  if(['price','minimum'].includes(field)&&!Number.isSafeInteger(previous)||['supplier','note'].includes(field)&&typeof previous!=='string'||field==='active'&&typeof previous!=='boolean')liveFail(422,'PRODUCT_STATE','Giá trị cũ không hợp lệ; chưa thể sửa.');
  if(field==='active'&&value===false){if(!Array.isArray(p.lots)||p.lots.some(l=>!l||!Number.isSafeInteger(l.area)||l.area<0||!Number.isSafeInteger(l.reserved??0)||(l.reserved??0)!==0))liveFail(422,'RESERVED','Có hàng đang giữ cho đơn hoặc lô chưa hợp lệ. Cả nhóm chưa được sửa.');}
  rows.push({id,name:p.name,code:p.code,previous,next:value,changed:previous!==value,version:doc.updateTime});
 }
 if(field==='lifecycle'&&value==='delete'){const history=(await Promise.all(['orders','deliveries','stockMoves'].map(c=>db.history(store,c)))).flat();for(const row of rows)if(history.some(text=>text.includes(row.id)||text.includes(row.code)))liveFail(422,'PRODUCT_USED',`${row.name}: có chứng từ hoặc lịch sử liên quan. Hãy dùng Ngừng bán, không xóa.`);}
 if(!rows.some(r=>r.changed))liveFail(422,'NO_CHANGE','Không có thay đổi để lưu.');
 const intent=liveHash([actor.uid,input]);const digest=liveHash([intent,meta.updateTime,m.revision,m.generation,rows]);
 return {input,rows,meta,revision:m.revision+1,intent,digest,operationId};
}
function liveWrites(plan,actor){
 const {input,rows,meta,revision,intent,digest,operationId}=plan,{store,field,reason}=input,prefix=`${root}/stores/${store}`,auditId=`commit-${operationId}`;
 const envelope={revision:liveInt(revision),mutationId:liveStr(operationId),updatedBy:liveStr(actor.uid)};
 const transform=[{fieldPath:'updatedAt',setToServerValue:'REQUEST_TIME'}];
 const write=(name,fields,currentDocument,mask)=>({update:{name,fields},currentDocument,updateTransforms:transform,...(mask?{updateMask:{fieldPaths:mask}}:{})});
 const changed=rows.filter(r=>r.changed);
 const beforeAfter=changed.map(({id,code,name,previous,next})=>({id,code,name,previous,next}));
 const detail=JSON.stringify({kind:'super-admin-catalog-v1',intent,digest,field,reason,rows:beforeAfter});
 if(new TextEncoder().encode(detail).length>65536)liveFail(413,'AUDIT_SIZE','Thông tin thay đổi quá lớn; chọn ít hàng hơn.');
 const audit={id:auditId,actor:actor.uid,action:'Super Admin · Cập nhật hàng hóa',target:operationId,at:new Date().toISOString(),detail};
 return [write(prefix+'/meta/state',{...envelope,auditId:liveStr(auditId),generation:liveStr(LIVE_GENERATION)},{updateTime:meta.updateTime}),write(prefix+'/audit/'+auditId,{...envelope,value:{mapValue:{fields:Object.fromEntries(Object.entries(audit).map(([k,v])=>[k,liveStr(v)]))}}},{exists:false}),...changed.map(r=>{const patch=field==='lifecycle'?r.next:{[field]:r.next};return write(prefix+'/products/'+r.id,{...envelope,value:{mapValue:{fields:Object.fromEntries(Object.entries(patch).map(([k,v])=>[k,liveVal(v)]))}}},{updateTime:r.version},['revision','mutationId','updatedBy',...Object.keys(patch).map(k=>`value.${k}`)]);})];
}
async function liveCatalog(request,actor,fetcher,apply){
 liveAuth(actor);const raw=await liveBody(request),input=liveInput(raw,apply),db=liveBackend(actor,fetcher);
 const intent=liveHash([actor.uid,input]),auditPath=`stores/${input.store}/audit/commit-${input.operationId}`;
 if(apply){const existing=await db.get(auditPath,true);if(existing){let receipt;try{const val=fields(existing.fields).value;if(val.actor!==actor.uid)throw Error();receipt=JSON.parse(val.detail);}catch{liveFail(409,'OPERATION_USED','Mã thao tác đã được dùng.');}if(receipt.kind!=='super-admin-catalog-v1'||receipt.intent!==intent||receipt.digest!==raw.digest)liveFail(409,'OPERATION_USED','Mã thao tác đã được dùng cho thay đổi khác.');return {saved:true,replayed:true,changed:receipt.rows.length,operationId:input.operationId};}}
 const plan=await livePlan(db,actor,input);
 if(!apply)return {digest:plan.digest,operationId:input.operationId,rows:plan.rows.map(({version,...r})=>r),store:input.store,field:input.field};
 if(raw.digest!==plan.digest)liveFail(409,'STALE_PLAN','Dữ liệu đã thay đổi từ lúc xem trước. Hãy tải lại và xem trước.');
 await db.commit(liveWrites(plan,actor));return {saved:true,changed:plan.rows.filter(r=>r.changed).length,operationId:input.operationId};
}

// Catalog creation and copy: no existing destination row or inventory is modified.
const CREATE_LIMIT=5, CREATE_SCAN_LIMIT=2000;
function createText(v,max,required=false){if(typeof v!=='string'||v.length>max||/[\u0000-\u001f\u007f]/.test(v)||(required&&!v.trim()))liveFail(422,'INPUT','Kiểm tra tên, mã hàng, đơn vị hoặc nội dung nhập.');return v.trim();}
function createUnit(v){const s=createText(v,40);switch(s.toLowerCase().replace(/ /g,'')){case 'm2':case 'm^2':case 'm²':return 'm²';case 'm3':case 'm^3':case 'm³':return 'm³';default:return s;}}
const createAccents=Object.fromEntries(['àáạảãâầấậẩẫăằắặẳẵ','èéẹẻẽêềếệểễ','ìíịỉĩ','òóọỏõôồốộổỗơờớợởỡ','ùúụủũưừứựửữ','ỳýỵỷỹ','đ'].flatMap((g,i)=>Array.from(g,c=>[c,'aeiouyd'[i]])));
const createAccentRegex=new RegExp('['+Object.keys(createAccents).join('')+']','g');
function createNorm(v){return v.trim().toLowerCase().replace(/(\d)\s*[x×]\s*(\d)/g,'$1x$2').replace(/(\d)\s+(kg|g|mm|cm|ml|lit|l)\b/g,'$1$2').replace(createAccentRegex,c=>createAccents[c]).replace(/[^a-z0-9]+/g,' ').trim();}
function baseUnit(p){return createUnit(p.unit||'')||(['m3','m^3','m³'].includes(p.size.trim().toLowerCase().replace(/ /g,''))?'m³':'m²');}
function createIdentity(p){return JSON.stringify([createNorm(p.name),createNorm(baseUnit(p)),createNorm(p.size)]);}
function createProductData(p,source=false){if(!livePlain(p))liveFail(422,'INPUT','Thiếu thông tin hàng hóa.');const code=createText(p.code,40,true),name=createText(p.name,200,true),size=createText(p.size??'',100),unit=source?baseUnit(p):createUnit(createText(p.unit,40,true));const ratio=p.ratio??0,price=p.price,minimum=p.minimum??0;let secondaryUnit=createUnit(p.secondaryUnit??'');if(source&&ratio>0&&!secondaryUnit&&unit!=='m³')secondaryUnit='thùng';
 if(!/^[A-Za-z0-9_-]{1,40}$/.test(code)||!Number.isSafeInteger(price)||price<1||price>1000000000||!Number.isSafeInteger(ratio)||ratio<0||ratio>100000000||!Number.isSafeInteger(minimum)||minimum<0||minimum>1000000000000||((ratio>0)!==!!secondaryUnit)||secondaryUnit.toLowerCase()===unit.toLowerCase())liveFail(422,'PRODUCT_INPUT','Kiểm tra mã hàng không dấu, giá bán và quy đổi đơn vị. Hàng cũ có quy đổi không rõ cần sửa tại cửa hàng nguồn.');
 return {code,name,size,unit,secondaryUnit,ratio,price,minimum,supplier:createText(p.supplier??'',300),note:createText(p.note??'',1000),active:true,images:[],lots:[]};}
function createInput(raw,apply){if(!livePlain(raw)||Object.keys(raw).some(k=>!['store','source','ids','product','reason','operationId','digest'].includes(k)))liveFail(400,'INPUT','Yêu cầu không hợp lệ.');assertStore(raw.store);const reason=createText(raw.reason,300,true);if(reason.length<5||!/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(raw.operationId??'')||apply&&!/^[0-9a-f]{64}$/.test(raw.digest??''))liveFail(400,'REVIEW','Nhập lý do và xem trước khi lưu.');const input={store:raw.store,reason,operationId:raw.operationId};if(raw.source!==undefined){assertStore(raw.source);if(raw.store===raw.source||raw.product!==undefined||!Array.isArray(raw.ids)||!raw.ids.length||raw.ids.length>CREATE_LIMIT||new Set(raw.ids).size!==raw.ids.length)liveFail(422,'SELECTION','Chọn 1–5 hàng và hai cửa hàng khác nhau.');input.source=raw.source;input.ids=[...raw.ids].sort().map(liveDocId);}else{if(raw.ids!==undefined||!livePlain(raw.product)||Object.keys(raw.product).some(k=>!['code','name','size','unit','secondaryUnit','ratio','price','minimum','supplier','note'].includes(k)))liveFail(422,'INPUT','Thông tin hàng hóa không hợp lệ.');input.product=createProductData(raw.product);}return input;}
async function createReadIndex(store,actor,fetcher){const r=await fetcher(`https://firestore.googleapis.com/v1/${root}/stores/${store}:runQuery`,{method:'POST',headers:{Authorization:`Bearer ${actor.token}`,'Content-Type':'application/json'},body:JSON.stringify({structuredQuery:{from:[{collectionId:'products'}],select:{fields:['id','code','name','size','unit'].map(k=>({fieldPath:`value.${k}`}))},limit:CREATE_SCAN_LIMIT+1}})});if(!r.ok)liveFail(r.status===429?429:403,'INDEX_UNAVAILABLE','Không kiểm tra được danh mục đích. Chưa lưu.');const reader=r.body?.getReader();if(!reader)liveFail(422,'INDEX_UNAVAILABLE','Không đọc được danh mục đích.');let bytes=0,text='';const dec=new TextDecoder();while(true){const {done,value}=await reader.read();if(done)break;bytes+=value.byteLength;if(bytes>1500000){await reader.cancel();liveFail(422,'INDEX_LIMIT','Danh mục quá lớn để kiểm tra trùng an toàn trực tuyến.');}text+=dec.decode(value,{stream:true});}text+=dec.decode();const result=JSON.parse(text);if(!Array.isArray(result)||result.some(x=>!x.document&&!x.readTime&&!x.done))liveFail(422,'INDEX_UNAVAILABLE','Danh mục đích không đầy đủ.');const docs=result.filter(x=>x.document);if(docs.length>CREATE_SCAN_LIMIT)liveFail(422,'INDEX_LIMIT','Danh mục đích vượt 2.000 hàng. Chưa thể kiểm tra trùng an toàn.');const codes=new Map(),identities=new Map();for(const {document:d} of docs){const p=fields(d.fields).value;if(!p||typeof p.code!=='string'||typeof p.name!=='string'||typeof p.size!=='string'||(p.unit!==undefined&&typeof p.unit!=='string')||!p.code.trim()||!p.name.trim())liveFail(422,'INDEX_UNAVAILABLE','Có hàng thiếu mã hoặc tên. Không thể kiểm tra trùng an toàn.');codes.set(p.code.toLowerCase(),p.code);identities.set(createIdentity(p),p.code);}return {codes,identities};}
async function createPlan(db,actor,fetcher,input){const prefix=`stores/${input.store}`,meta=await db.get(prefix+'/meta/state');liveValidateDoc(meta,prefix+'/meta/state');const m=fields(meta.fields);if(m.generation!==LIVE_GENERATION||!Number.isSafeInteger(m.revision)||m.revision<1||m.revision>=Number.MAX_SAFE_INTEGER)liveFail(409,'VERSION','Phiên bản kho dữ liệu chưa tương thích.');const profile=await db.get(input.store==='bay-hai'?`users/${actor.uid}`:`${prefix}/members/${actor.uid}`);const pr=fields(profile.fields);if(pr.role!=='owner'||pr.active!==true||pr.mustChangePassword!==false)liveFail(403,'OWNER_REQUIRED','Cần quyền Chủ cửa hàng đích để tạo hoặc sao chép hàng.');
 const list=input.source?await Promise.all(input.ids.map(async id=>{const path=`stores/${input.source}/products/${id}`,doc=await db.get(path);liveValidateDoc(doc,path);const p=fields(doc.fields).value;if(!p||p.id!==id||p.active!==true||p.deleted||p.archivedFromLists)liveFail(422,'PRODUCT_STATE','Chỉ sao chép hàng đang bán.');return {product:createProductData(p,true),sourceVersion:doc.updateTime,sourceId:id};})): [{product:input.product}];
 const {codes,identities}=await createReadIndex(input.store,actor,fetcher);const after=await db.get(prefix+'/meta/state');if(after.updateTime!==meta.updateTime)liveFail(409,'STALE_PLAN','Danh mục đích vừa thay đổi. Xem trước lại.');
 const rows=list.map((entry,i)=>{const p=entry.product,code=p.code.toLowerCase(),identity=createIdentity(p),duplicate=codes.get(code)??identities.get(identity);if(duplicate!==undefined){if(!input.source)liveFail(409,'DUPLICATE',`Hàng tương tự hoặc mã đã tồn tại (${duplicate}). Hãy tìm và sửa/khôi phục hàng cũ.`);return {...entry,status:'skip',message:`Đã có hàng tương tự hoặc trùng mã (${duplicate}). Không ghi đè.`};}codes.set(code,p.code);identities.set(identity,p.code);return {...entry,status:'create',product:{...p,id:`sa-${input.operationId}-${i}`}};});const intent=liveHash([actor.uid,input]),digest=liveHash([intent,meta.updateTime,m.revision,rows]);return {input,meta,revision:m.revision+1,intent,digest,rows};}
function createEncode(v){if(Array.isArray(v))return {arrayValue:{values:v.map(createEncode)}};if(livePlain(v))return {mapValue:{fields:Object.fromEntries(Object.entries(v).map(([k,x])=>[k,createEncode(x)]))}};return liveVal(v);}
function createWrites(plan,actor){const {input,meta,revision,intent,digest,rows}=plan,prefix=`${root}/stores/${input.store}`,auditId=`commit-${input.operationId}`,envelope={revision:liveInt(revision),mutationId:liveStr(input.operationId),updatedBy:liveStr(actor.uid)},transform=[{fieldPath:'updatedAt',setToServerValue:'REQUEST_TIME'}];const write=(name,fields,currentDocument)=>({update:{name,fields},currentDocument,updateTransforms:transform});const detail=JSON.stringify({kind:'super-admin-create-v1',intent,digest,source:input.source??null,reason:input.reason,rows:rows.map(r=>({status:r.status,sourceId:r.sourceId??null,product:r.product}))});if(new TextEncoder().encode(detail).length>65536)liveFail(413,'AUDIT_SIZE','Chọn ít hàng hơn.');const audit={id:auditId,actor:actor.uid,action:input.source?'Super Admin · Sao chép hàng hóa':'Super Admin · Thêm hàng hóa',target:input.operationId,at:new Date().toISOString(),detail};return [write(prefix+'/meta/state',{...envelope,auditId:liveStr(auditId),generation:liveStr(LIVE_GENERATION)},{updateTime:meta.updateTime}),write(prefix+'/audit/'+auditId,{...envelope,value:createEncode(audit)},{exists:false}),...rows.filter(r=>r.status==='create').map(r=>write(prefix+'/products/'+r.product.id,{...envelope,value:createEncode(r.product)},{exists:false}))];}
async function createCatalog(request,actor,fetcher,apply){liveAuth(actor);const raw=await liveBody(request),input=createInput(raw,apply),db=liveBackend(actor,fetcher),intent=liveHash([actor.uid,input]);if(apply){const old=await db.get(`stores/${input.store}/audit/commit-${input.operationId}`,true);if(old){let receipt;try{const val=fields(old.fields).value;if(val.actor!==actor.uid)throw Error();receipt=JSON.parse(val.detail);}catch{liveFail(409,'OPERATION_USED','Mã thao tác đã dùng.');}if(receipt.kind!=='super-admin-create-v1'||receipt.intent!==intent||receipt.digest!==raw.digest)liveFail(409,'OPERATION_USED','Mã thao tác đã dùng.');return {saved:true,replayed:true,changed:receipt.rows.filter(r=>r.status==='create').length};}}const plan=await createPlan(db,actor,fetcher,input);if(!apply)return {digest:plan.digest,rows:plan.rows.map(({product,status,message})=>({name:product.name,code:product.code,unit:product.unit,secondaryUnit:product.secondaryUnit,ratio:product.ratio,price:product.price,minimum:product.minimum,supplier:product.supplier,note:product.note,size:product.size,status,message})),store:input.store};if(raw.digest!==plan.digest)liveFail(409,'STALE_PLAN','Dữ liệu vừa thay đổi. Xem trước lại.');const changed=plan.rows.filter(r=>r.status==='create').length;if(!changed)liveFail(422,'NO_CHANGE','Tất cả hàng đã tồn tại. Không có thay đổi.');await db.commit(createWrites(plan,actor));return {saved:true,changed};}

const project='vlxd-bay-hai';
const root=`projects/${project}/databases/(default)/documents`;
const origin='https://vlxd-admin.pages.dev';
function allowedAccounts(env){
  try {
    const a=JSON.parse(env.ADMIN_ACCOUNTS);
    if(!Array.isArray(a)||a.length<1||a.length>20||a.some(x=>!x||typeof x.uid!=='string'||!/^[-_a-zA-Z0-9]{1,128}$/.test(x.uid)||typeof x.email!=='string'||!/^\S+@\S+\.\S+$/.test(x.email))||new Set(a.map(x=>x.uid)).size!==a.length||new Set(a.map(x=>x.email.toLowerCase())).size!==a.length)throw Error('invalid');
    return new Map(a.map(x=>[x.uid,x.email]));
  } catch { fail(503,'CONFIG','Chưa cấu hình danh sách tài khoản quản trị.'); }
}
const fail=(status,code,message)=>{throw new ApiError(status,code,message)};
const denied=()=>fail(403,'ACCESS_DENIED','Tài khoản không có quyền hoặc phiên đăng nhập đã hết hiệu lực.');
const headers={'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','X-Frame-Options':'DENY','Referrer-Policy':'no-referrer','Strict-Transport-Security':'max-age=31536000','Content-Security-Policy':"default-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self' https://identitytoolkit.googleapis.com; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; form-action 'self'"};
function json(value,status=200){return new Response(JSON.stringify(value),{status,headers:{...headers,'Content-Type':'application/json; charset=utf-8'}})}
function decodeClaims(token){try{const p=token.split('.');if(p.length!==3)denied();const b=p[1].replace(/-/g,'+').replace(/_/g,'/');return JSON.parse(atob(b.padEnd(Math.ceil(b.length/4)*4,'=')));}catch{denied()}}
async function authenticated(request,env,fetcher){const token=/^Bearer ([^\s]{1,8192})$/.exec(request.headers.get('Authorization')??'')?.[1];if(!token)fail(401,'LOGIN_REQUIRED','Cần đăng nhập.');const c=decodeClaims(token);const now=Math.floor(Date.now()/1000);const expectedEmail=allowedAccounts(env).get(c.sub);if(!expectedEmail||c.aud!==project||c.iss!==`https://securetoken.google.com/${project}`||!Number.isInteger(c.auth_time)||!Number.isInteger(c.exp)||c.exp<=now||c.auth_time>now+30)denied();
// Claims above only reject; Google validates the actual token before any authorization.
const r=await fetcher(`https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(env.FIREBASE_API_KEY)}`,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({idToken:token}),redirect:'manual',signal:AbortSignal.timeout(15000)});if(!r.ok)denied();const a=(await r.json()).users?.[0];const since=Number(a?.validSince);if(!a||a.localId!==c.sub||a.email!==expectedEmail||a.disabled===true||!Number.isSafeInteger(since)||since<=0||c.auth_time<since)denied();return {token,uid:c.sub,authTime:c.auth_time,email:a.email,validSince:since,passwordUpdatedAt:Number(a.passwordUpdatedAt)};}
function decode(v){if(!v||typeof v!=='object')throw Error('invalid Firestore value');if('nullValue'in v)return null;if('booleanValue'in v)return v.booleanValue;if('stringValue'in v)return v.stringValue;if('timestampValue'in v)return v.timestampValue;if('integerValue'in v){const n=Number(v.integerValue);if(!Number.isSafeInteger(n))throw Error('unsafe integer');return n;}if('doubleValue'in v){if(!Number.isFinite(v.doubleValue))throw Error('unsafe number');return v.doubleValue;}if('arrayValue'in v)return(v.arrayValue.values??[]).map(decode);if('mapValue'in v)return fields(v.mapValue.fields);if('referenceValue'in v)return v.referenceValue;if('geoPointValue'in v)return v.geoPointValue;if('bytesValue'in v)return v.bytesValue;throw Error('unknown Firestore type');}
function fields(f={}){return Object.fromEntries(Object.entries(f).map(([k,v])=>[k,decode(v)]));}
function path(store,collection){assertStore(store);assertCollection(collection);return collection==='accounts'?(store==='bay-hai'?['users']:[`stores/${store}`,'members']):[`stores/${store}`,collection];}
function row(doc,collection){const id=assertId(doc.name.split('/').at(-1));const data=fields(doc.fields);if(collection==='accounts'){const {displayName,role,active,mustChangePassword}=data;return {id,revision:null,value:{id,displayName,role,active,mustChangePassword}};}if(!data.value||typeof data.value!=='object')fail(422,'INVALID_ROW','Dữ liệu thiếu cấu trúc.');return {id,revision:data.revision??null,value:data.value};}
function firestore(token,fetcher){async function call(suffix,body,missing=false){const r=await fetcher(`https://firestore.googleapis.com/v1/${root}${suffix}`,{method:body?'POST':'GET',headers:{Authorization:`Bearer ${token}`,...(body?{'Content-Type':'application/json'}:{})},...(body?{body:JSON.stringify(body)}:{})});if(r.status===404&&missing)return null;if(r.status===401)fail(401,'LOGIN_REQUIRED','Phiên hết hạn. Đăng nhập lại.');if(r.status===403)fail(403,'STORE_PERMISSION','Tài khoản chưa có quyền đọc mục này tại cửa hàng đã chọn.');if(r.status===429)fail(429,'QUOTA','Đã chạm giới hạn truy cập. Thử lại sau.');if(!r.ok)fail(502,'READ_FAILED','Không đọc được Firebase.');return r.json();}
async function meta(store){const d=await call(`/stores/${assertStore(store)}/meta/state`,null,true);const x=fields(d?.fields);return {revision:x.revision??0,generation:x.generation??null};}
const suffix=(p,verb)=>`${p[0].includes('/')?'/'+p[0]:''}:${verb}`;
const collectionId=p=>p.at(-1);
const projections={products:['id','code','name','size','unit','secondaryUnit','ratio','price','minimum','supplier','active','deleted','archivedFromLists','lots'],orders:['id','customerName','customerId','customerPhone','customerAddress','at','soldAt','status','subtotal','discount','ship','total','payments'],customers:['id','name','phone','address','active','receivableAdjustment','receivedAdjustment'],accounts:['displayName','role','active','mustChangePassword']};
async function list(store,collection,{limit,after}){const p=path(store,collection),before=await meta(store);const query={from:[{collectionId:collectionId(p)}],orderBy:[{field:{fieldPath:'__name__'},direction:'ASCENDING'}],limit:limit+1};if(projections[collection])query.select={fields:projections[collection].map(field=>({fieldPath:collection==='accounts'?field:`value.${field}`})).concat(collection==='accounts'?[]:[{fieldPath:'revision'}])};if(after)query.startAt={values:[{referenceValue:`${root}/${p.join('/')}/${after}`}],before:false};const res=await call(suffix(p,'runQuery'),{structuredQuery:query});const docs=res.filter(x=>x.document).map(x=>x.document);if(JSON.stringify(before)!==JSON.stringify(await meta(store)))fail(409,'STALE_READ','Dữ liệu vừa thay đổi. Tải lại trang.');const rows=docs.slice(0,limit).map(x=>row(x,collection));return {meta:before,rows,next:docs.length>limit?rows.at(-1).id:null};}
async function detail(store,collection,id){const p=path(store,collection);const d=await call('/'+p.join('/')+'/'+encodeURIComponent(assertId(id)),null,true);if(!d)fail(404,'NOT_FOUND','Không tìm thấy dữ liệu.');return row(d,collection);}
async function overview(store){const before=await meta(store);const counts=Object.fromEntries(await Promise.all(['products','orders','customers','stockMoves'].map(async collection=>{const p=path(store,collection);const result=await call(suffix(p,'runAggregationQuery'),{structuredAggregationQuery:{structuredQuery:{from:[{collectionId:collection}]},aggregations:[{alias:'n',count:{}}]}});const value=result.find(x=>x.result)?.result?.aggregateFields?.n;const n=decode(value);if(!Number.isSafeInteger(n)||n<0)throw Error('invalid count');return[collection,n];})));if(JSON.stringify(before)!==JSON.stringify(await meta(store)))fail(409,'STALE_READ','Dữ liệu vừa thay đổi. Tải lại trang.');return {meta:before,counts,financials:null,financialsUnavailable:'Chưa tổng hợp tiền toàn kho. Xem chi tiết tại từng mục.',telemetry:null,backup:null};}return {list,detail,overview};}
const assets=new Set(['/','/index.html','/app.js','/admin-ui.js','/business-ui.js','/form-ui.js','/friendly-ui.js','/workflow-ui.js','/style.css','/live-ui.js','/pwa.js','/manifest.webmanifest','/sw.js','/icon-192.png','/icon-512.png','/icon-maskable.png']);
export function createWorker(fetcher=fetch){let iamReader,iamSecret;const exactAccounts=new Map([['vTqMT6544MUVsymit010zVhkIo03','admin@accounts.bayhai.invalid'],['DmO4EXiTUTVQMiBIN83FyDYkNK63','dangchibao2001@gmail.com']]);return {async fetch(request,env){try{const u=new URL(request.url);if(u.origin!==origin)fail(403,'INVALID_HOST','Địa chỉ không được phép.');const from=request.headers.get('Origin');const cross=request.headers.get('Sec-Fetch-Site')==='cross-site';const navigation=request.method==='GET'&&u.pathname==='/'&&request.headers.get('Sec-Fetch-Mode')==='navigate';if((from&&from!==origin)||(cross&&!navigation))fail(403,'INVALID_ORIGIN','Nguồn truy cập không được phép.');const iamMode=env.IAM_READ_ONLY==='1';const catalogWrite=!iamMode&&env.CATALOG_WRITE==='1';const liveRoute=['/api/catalog/preview','/api/catalog/apply','/api/catalog/create-preview','/api/catalog/create-apply'].includes(u.pathname);if(request.method!=='GET'&&!(catalogWrite&&liveRoute&&request.method==='POST'&&from===origin))fail(405,'READ_ONLY','Thao tác chưa được hỗ trợ trực tuyến.');if(liveRoute&&request.method!=='POST')fail(405,'METHOD','Yêu cầu không hợp lệ.');if(assets.has(u.pathname)){const res=await env.ASSETS.fetch(request);const h=new Headers(res.headers);for(const[k,v]of Object.entries(headers))h.set(k,v);return new Response(res.body,{status:res.status,headers:h});}if(!/^AIza[0-9A-Za-z_-]{35}$/.test(env.FIREBASE_API_KEY??''))fail(503,'CONFIG','Chưa cấu hình đăng nhập.');const accounts=allowedAccounts(env);if(iamMode&&(accounts.size!==2||[...exactAccounts].some(([id,email])=>accounts.get(id)!==email)))fail(503,'CONFIG','Danh sách Super Admin không khớp cấu hình đã duyệt.');if(u.pathname==='/api/config')return json({demo:false,readOnly:true,onlineReadOnly:true,liveCatalog:catalogWrite,liveCreate:catalogWrite,iamReadOnly:iamMode,accessKeyRequired:iamMode,release:'1.0-catalog-create-copy-pwa',project,apiKey:env.FIREBASE_API_KEY,authBase:'https://identitytoolkit.googleapis.com',commands:{},automaticBackup:false,profileMode:null,stores:STORES,collections:COLLECTIONS,copyFields:COPY_FIELDS});if(!u.pathname.startsWith('/api/'))fail(404,'NOT_FOUND','Không tìm thấy trang.');const actor=await authenticated(request,env,fetcher);const {token,uid}=actor;if(iamMode)requireAccessKey(request,actor,env,accounts);if(liveRoute&&u.pathname.includes('/create-'))return json(await createCatalog(request,actor,fetcher,u.pathname.endsWith('-apply')));if(liveRoute)return json(await liveCatalog(request,actor,fetcher,u.pathname.endsWith('/apply')));if(u.pathname==='/api/session')return json({uid,readOnly:true,demo:false});const p=u.pathname.split('/').slice(2).map(decodeURIComponent);if(p[0]!=='stores'||![3,4].includes(p.length))fail(404,'NOT_FOUND','Chức năng chưa được mở.');const store=assertStore(p[1]);let db;if(iamMode){if(typeof env.VLXD_IAM_SECRET!=='string'||!env.VLXD_IAM_SECRET)fail(503,'CONFIG','Chưa cấu hình khóa IAM phía máy chủ.');if(!iamReader||iamSecret!==env.VLXD_IAM_SECRET){iamReader=createLiveReader(env.VLXD_IAM_SECRET,{fetcher});iamSecret=env.VLXD_IAM_SECRET;}db=iamReader;}else db=firestore(token,fetcher);if(p[2]==='overview'&&p.length===3)return json(await db.overview(store));const collection=assertCollection(p[2]);if(p.length===3){const options=pageOptions(u.searchParams);if(iamMode)options.limit=Math.min(options.limit,25);const r=await db.list(store,collection,options);return json({...r,inspection:inspectRows(collection,r.rows)});}const r=await db.detail(store,collection,p[3]);return json({...r,inspection:inspectRows(collection,[r])});}catch(e){return json({code:e instanceof ApiError?e.code:'READ_FAILED',message:e instanceof ApiError?e.message:'Không đọc được dữ liệu. Thử lại hoặc kiểm tra quyền.'},e instanceof ApiError?e.status:500);}}};}
export {allowedAccounts,authenticated,decodeClaims};
export default createWorker();
