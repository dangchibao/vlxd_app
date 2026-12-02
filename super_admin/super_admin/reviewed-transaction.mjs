// Server-side foundation for the future online command adapter.
// This module builds a Firestore REST Commit request ONLY. No network, no credential,
// no route and no deployment. The plan MUST be loaded from trusted server storage.
import {createHash} from 'node:crypto';
const stores=new Set(['bay-hai','hai-soc']);
const collections=new Set(['products','orders','customers','deliveries','payroll','audit','stockMoves','notifications','requests','businessEntries']);
const immutable=new Set(['audit','stockMoves','notifications','requests','businessEntries']);
const root='projects/vlxd-bay-hai/databases/(default)/documents';
const idRe=/^[A-Za-z0-9_-]{1,128}$/;
const uuidRe=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const assert=(ok,msg)=>{if(!ok)throw Error(msg);};
const plain=x=>x!==null&&typeof x==='object'&&!Array.isArray(x)&&Object.getPrototypeOf(x)===Object.prototype;
function canonical(x,depth=0){
 assert(depth<=40,'Dữ liệu lồng quá sâu.');
 if(x===null||typeof x==='boolean'||typeof x==='string')return x;
 if(typeof x==='number'){assert(Number.isSafeInteger(x),'Số không an toàn.');return x;}
 if(Array.isArray(x))return x.map(v=>canonical(v,depth+1));
 assert(plain(x),'Dữ liệu không hợp lệ.');
 return Object.fromEntries(Object.keys(x).sort().map(k=>{assert(!['__proto__','constructor','prototype'].includes(k),'Tên trường không hợp lệ.');return[k,canonical(x[k],depth+1)];}));
}
export const reviewHash=x=>createHash('sha256').update(JSON.stringify(canonical(x))).digest('hex');
const enc=x=>{if(x===null)return{nullValue:null};if(typeof x==='boolean')return{booleanValue:x};if(typeof x==='number')return{integerValue:String(x)};if(typeof x==='string')return{stringValue:x};if(Array.isArray(x))return{arrayValue:{values:x.map(enc)}};return{mapValue:{fields:Object.fromEntries(Object.entries(x).map(([k,v])=>[k,enc(v)]))}};};
const f=x=>Object.fromEntries(Object.entries(x).map(([k,v])=>[k,enc(v)]));
const time=x=>typeof x==='string'&&/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,9})?Z$/.test(x)&&Number.isFinite(Date.parse(x));
const size=x=>new TextEncoder().encode(JSON.stringify(x)).length;
export function compileReviewedCommit({plan,actor,review,metas,rows,now=Date.now()}){
 assert(plain(plan)&&plain(actor)&&plain(review)&&plain(metas)&&plain(rows),'Thiếu thông tin giao dịch.');
 assert(idRe.test(actor.uid??'')&&actor.uid===plan.actor,'Không đúng người xem trước.');
 // Upstream must verify the Firebase identity and account allowlist; this is a
 // second check, not a substitute for token validation or server authorization.
 assert(Number.isInteger(actor.authTime)&&actor.authTime<=Math.floor(now/1000)+30&&actor.authTime>=Math.floor(now/1000)-300,'Cần đăng nhập lại.');
 assert(review.accepted===true&&review.digest===plan.digest,'Chưa xác nhận đúng thay đổi.');
 assert(uuidRe.test(plan.id??'')&&time(plan.at)&&Number.isFinite(now)&&now-Date.parse(plan.at)>=-30000&&now-Date.parse(plan.at)<=300000,'Kế hoạch hết hạn hoặc không hợp lệ.');
 const {digest,...body}=plan;
 assert(reviewHash(body)===digest,'Nội dung xem trước đã thay đổi.');
 assert(typeof plan.summary==='string'&&plan.summary.trim().length>=5&&plan.summary.length<=2000,'Thiếu lý do thay đổi.');
 assert(plain(plan.expected)&&Array.isArray(plan.changes)&&plan.changes.length>=1&&plan.changes.length<=120,'Kế hoạch vượt phạm vi.');
 const scopes=Object.keys(plan.expected);
 assert(scopes.length>=1&&scopes.length<=2&&scopes.every(s=>stores.has(s)),'Cửa hàng không hợp lệ.');
 const touched=new Set(), unique=new Set(), versions=new Map(), writes=[];
 for(const store of scopes){
  const expected=plan.expected[store],meta=metas[store];
  assert(plain(expected)&&plain(meta)&&time(meta.updateTime)&&Number.isSafeInteger(expected.revision)&&expected.revision>=1&&expected.revision<Number.MAX_SAFE_INTEGER&&typeof expected.generation==='string'&&expected.generation.length>0,'Phiên bản không hợp lệ.');
  assert(expected.revision===meta.revision&&expected.generation===meta.generation,'Dữ liệu cửa hàng vừa thay đổi.');
  versions.set(store,expected.revision+1);
 }
 for(const change of plan.changes){
  assert(plain(change)&&scopes.includes(change.store)&&collections.has(change.collection)&&idRe.test(change.id??''),'Bản ghi ngoài phạm vi.');
  const key=`${change.store}/${change.collection}/${change.id}`;
  assert(!unique.has(key),'Trùng bản ghi trong kế hoạch.');unique.add(key);touched.add(change.store);
  assert(change.after!==null&&plain(change.after)&&change.after.id===change.id,'Xóa vật lý chưa hỗ trợ trên ứng dụng hiện hành.');
  assert(change.before===null||plain(change.before)&&change.before.id===change.id,'Bản ghi trước khi sửa không hợp lệ.');
  assert(change.before===null||!immutable.has(change.collection),'Không được sửa hoặc xóa nhật ký, biến động kho, mã giao dịch gốc.');
  assert(!(change.collection==='audit'&&change.id.startsWith('commit-')),'Mã nhật ký được dành riêng cho giao dịch.');
  assert(reviewHash(change.before)!==reviewHash(change.after),'Không có thay đổi.');
  const actual=Object.hasOwn(rows,key)?rows[key]:undefined;
  if(change.before===null)assert(actual===null,'Bản ghi đã tồn tại hoặc chưa kiểm tra.');
  else assert(plain(actual)&&time(actual.updateTime)&&reviewHash(actual.value)===reviewHash(change.before),'Bản ghi vừa thay đổi.');
  assert(size(change.after)<=600000,'Bản ghi quá lớn.');
 }
 // A cross-store plan must validate every store. For a read-only source store,
 // require a Firestore transaction or another explicit read precondition in the
 // caller; a mere metadata read before commit is NOT atomic. This compiler fails
 // closed until that facility is implemented.
 assert(scopes.every(s=>touched.has(s)),'Kế hoạch có nguồn chỉ đọc cần giao dịch kiểm tra nguồn riêng.');
 const write=(name,data,pre,stamp=true)=>({update:{name:root+'/'+name,fields:f(data)},currentDocument:pre,...(stamp?{updateTransforms:[{fieldPath:'updatedAt',setToServerValue:'REQUEST_TIME'}]}:{})});
 for(const store of scopes){
  const revision=versions.get(store),prefix=`stores/${store}`,auditId=`commit-${plan.id}`;
  const envelope={revision,mutationId:plan.id,updatedBy:actor.uid};
  // Before/after is retained together with the audit, in the SAME atomic commit.
  // Fail closed for large plans rather than write data without a recovery image.
  const backup=JSON.stringify({kind:'super-admin-reviewed-transaction-v1',digest,summary:plan.summary,changes:plan.changes.filter(c=>c.store===store)});
  assert(size(backup)<=500000,'Bản sao trước/sau quá lớn; cần chia thành nhóm an toàn.');
  writes.push(write(`${prefix}/meta/state`,{...envelope,generation:plan.expected[store].generation,auditId},{updateTime:metas[store].updateTime}));
  writes.push(write(`${prefix}/audit/${auditId}`,{...envelope,value:{id:auditId,actor:actor.uid,action:'Super Admin · Điều chỉnh dữ liệu',target:plan.id,at:plan.at,detail:backup}},{exists:false}));
 }
 for(const change of plan.changes){
  const key=`${change.store}/${change.collection}/${change.id}`;
  writes.push(write(`stores/${key}`,{revision:versions.get(change.store),mutationId:plan.id,updatedBy:actor.uid,value:change.after},change.before===null?{exists:false}:{updateTime:rows[key].updateTime}));
 }
 assert(size(writes)<=5*1024*1024,'Giao dịch quá lớn.');
 return {writes};
}
