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
