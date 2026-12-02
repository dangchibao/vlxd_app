// Identity lifecycle. No passwords or tokens are persisted in plans, locks or receipts.
import {randomUUID} from 'node:crypto';
import {ApiError,assertStore,assertId} from './core.mjs';
import {hash,assertFreshPlan} from './state.mjs';
import {reasonText} from './workflows.mjs';
const deny=(code,msg,status=422)=>{throw new ApiError(status,code,msg);};
const protectedIds=new Set(['vTqMT6544MUVsymit010zVhkIo03','DmO4EXiTUTVQMiBIN83FyDYkNK63','unified-test-a','unified-test-b']);
export const actions=Object.freeze(['create','reset','disable','revoke','enable','delete']);
const roles=['sales','driver','other'];
const otherStore=s=>s==='bay-hai'?'hai-soc':'bay-hai';
export function emailValue(v){if(typeof v!=='string'||v.length>254||!/^\S+@\S+\.\S+$/.test(v.trim()))deny('AUTH_EMAIL','Email không hợp lệ.');return v.trim().toLowerCase();}
export function passwordValue(v){if(typeof v!=='string'||v.length<12||v.length>128||!/[a-z]/.test(v)||!/[A-Z]/.test(v)||!/[0-9]/.test(v))deny('AUTH_PASSWORD','Mật khẩu tạm từ 12–128 ký tự, có chữ hoa, chữ thường và số.');return v;}
export function protect(uid,actor){assertId(uid);if(protectedIds.has(uid)||uid===actor)deny('AUTH_PROTECTED','Không thay đổi tài khoản quản trị hoặc của chính mình.',403);}
export function checkMembership(plan,current,other){
 protect(plan.uid,plan.actor);if(plan.action==='delete'){if(!current||hash(current)!==hash(plan.before)||hash(other)!==hash(plan.otherBefore))deny('AUTH_STALE','Hồ sơ đã thay đổi; xem trước lại.',409);return;}if(other!==null)deny('AUTH_SHARED','Tài khoản có hồ sơ ở cả hai cửa hàng; không thực hiện thao tác Auth toàn cục.');
 if(hash(current)!==hash(plan.before))deny('AUTH_STALE','Hồ sơ đã thay đổi; xem trước lại.',409);
 if(plan.action==='create'){if(current!==null)deny('AUTH_EXISTS','Hồ sơ đã tồn tại.',409);return;}
 if(!current||!roles.includes(current.role)||typeof current.active!=='boolean'||typeof current.mustChangePassword!=='boolean')deny('AUTH_PROTECTED','Chỉ quản lý nhân viên thông thường có hồ sơ hợp lệ; không thay đổi chủ cửa hàng.');
 if(plan.action==='enable'&&current.active!==false)deny('AUTH_STATE','Chỉ mở lại hồ sơ đã khóa.');
 if(plan.action!=='enable'&&current.active!==true)deny('AUTH_STATE','Hồ sơ đang khóa; hãy kiểm tra trạng thái trước.');
}
function identity(u){if(!u)return null;return {uid:assertId(u.uid),email:emailValue(u.email),disabled:u.disabled===true,validSince:String(u.validSince??'0')};}
export function stagedProfile(p){if(p.action==='revoke')return p.before;if(p.action==='create')return {...p.profile,active:false,mustChangePassword:true};return {...p.before,active:false,...(p.action==='reset'?{mustChangePassword:true}:{})};}
export function stagedOtherProfile(p){return p.action==='delete'&&p.otherBefore?{...p.otherBefore,active:false}:null;}
export function finalProfile(p){if(p.action==='delete')return null;const s=stagedProfile(p);return ['create','reset','enable'].includes(p.action)?{...s,active:true}:s;}
export class AuthLifecycle {
 constructor({store,auth,clock=Date.now,uuid=randomUUID,allowDelete=true}){this.store=store;this.auth=auth;this.clock=clock;this.uuid=uuid;this.allowDelete=allowDelete;}
 #checkDelete(action){if(action==='delete'&&!this.allowDelete)deny('PHYSICAL_DELETE_LOCKED','Xóa vĩnh viễn chưa được bật. Có thể khóa tài khoản và thu hồi phiên.');}
 async preview(b,actor){const store=assertStore(b.store),action=b.action;if(!actions.includes(action))deny('AUTH_ACTION','Thao tác không hợp lệ.');const reason=reasonText(b.reason);const id=this.uuid(),uid=action==='create'?'vlxd-staff-'+id:assertId(b.uid);protect(uid,actor.uid);
  this.#checkDelete(action);
  const before=await this.store.profile(store,uid),other=await this.store.profile(otherStore(store),uid);let account=null,profile=null;
  if(action==='create'){const email=emailValue(b.email);if(!roles.includes(b.role)||typeof b.displayName!=='string'||!b.displayName.trim()||b.displayName.length>150)deny('AUTH_PROFILE','Nhập tên và vai trò nhân viên hợp lệ.');if(await this.auth.byEmail(email))deny('AUTH_EXISTS','Email đã tồn tại; sử dụng cấp quyền hồ sơ có sẵn.');profile={displayName:b.displayName.trim(),role:b.role};account={uid,email};}
  else {account=identity(await this.auth.byUid(uid));if(!account||account.uid!==uid)deny('AUTH_NOT_FOUND','Không tìm thấy danh tính Firebase.');if(action!=='delete'&&account.disabled!==(action==='enable'))deny('AUTH_STATE','Trạng thái đăng nhập không phù hợp thao tác.');}
  const plan={id,store,action,uid,actor:actor.uid,reason,before,...(action==='delete'?{otherBefore:other}:{}),account,profile,at:new Date(this.clock()).toISOString()};checkMembership(plan,before,other);plan.digest=hash(plan);await this.store.save(plan);return plan;
 }
 async apply(b,actor){const id=assertId(b.id),p=await this.store.plan(id);if(!p||p.id!==id||p.actor!==actor.uid||p.digest!==b.digest||b.confirm!==true)deny('AUTH_CONFIRM','Xác nhận hoặc kế hoạch không hợp lệ.',403);const {digest,...rest}=p;if(hash(rest)!==digest)deny('AUTH_PLAN','Kế hoạch bị thay đổi.',409);protect(p.uid,actor.uid);
  const receipt=await this.store.status(p);if(receipt?.state==='done')return receipt;if(receipt)deny('AUTH_REVIEW_REQUIRED','Thao tác trước chưa có kết quả chắc chắn. Kiểm tra nhật ký và Firebase trước khi thử lại.',409);
  this.#checkDelete(p.action);
  assertFreshPlan(p,this.clock());const pw=['create','reset'].includes(p.action)?passwordValue(b.password):null;
  if(p.action==='create'){if(await this.auth.byEmail(p.account.email)||await this.auth.byUid(p.uid))deny('AUTH_EXISTS','Danh tính đã tồn tại.',409);}else if(hash(identity(await this.auth.byUid(p.uid)))!==hash(p.account))deny('AUTH_STALE','Danh tính Firebase đã thay đổi; xem trước lại.',409);
  const claim=await this.store.claim(p);if(claim.state==='done')return claim; // only one concurrent claimant reaches Auth
  try{
   const guarded=async fn=>{await this.store.guard(p);return fn();};
   if(p.action==='create'){await guarded(()=>this.auth.create({uid:p.uid,email:p.account.email,password:pw,displayName:p.profile.displayName,disabled:true}));await guarded(()=>this.auth.update(p.uid,{disabled:false}));}
   else if(p.action==='reset'){await guarded(()=>this.auth.update(p.uid,{disabled:true}));await guarded(()=>this.auth.update(p.uid,{password:pw}));await guarded(()=>this.auth.revoke(p.uid));await guarded(()=>this.auth.update(p.uid,{disabled:false}));}
   else if(p.action==='disable'){await guarded(()=>this.auth.update(p.uid,{disabled:true}));await guarded(()=>this.auth.revoke(p.uid));}
   else if(p.action==='enable'){await guarded(()=>this.auth.update(p.uid,{disabled:false}));}
   else if(p.action==='delete'){await guarded(()=>this.auth.update(p.uid,{disabled:true}));await guarded(()=>this.auth.revoke(p.uid));await guarded(()=>this.auth.remove(p.uid));}
   else await guarded(()=>this.auth.revoke(p.uid));
   const actual=identity(await this.auth.byUid(p.uid));if(p.action==='delete'?actual!==null:(!actual||actual.uid!==p.uid||actual.email!==p.account.email||actual.disabled!==(p.action==='disable')))deny('AUTH_UNCERTAIN','Không xác minh được trạng thái Auth.');
   return await this.store.finish(p);
  }catch{ // No automatic retries: Auth may have committed despite a lost response.
   // A failed create/reset/disable has an inactive membership. Never reactivate it on error.
   deny('AUTH_REVIEW_REQUIRED','Thao tác có thể đã thực hiện một phần. Hồ sơ và nhật ký cần được đối chiếu; không tự thử lại.',409);
  }
 }
}
// Adapter for the Firebase Admin SDK, used exclusively by the isolated emulator server.
export function sdkIdentity(auth){const get=async(fn)=>{try{const u=await fn();return {uid:u.uid,email:u.email,disabled:u.disabled,validSince:u.tokensValidAfterTime??'0'};}catch(e){if(e.code==='auth/user-not-found')return null;deny('AUTH_SERVICE','Không truy cập được dịch vụ Auth.',502);}};return {byUid:uid=>get(()=>auth.getUser(uid)),byEmail:email=>get(()=>auth.getUserByEmail(email)),create:args=>auth.createUser(args),update:(uid,args)=>auth.updateUser(uid,args),revoke:uid=>auth.revokeRefreshTokens(uid),remove:uid=>auth.deleteUser(uid)};}
// Fixed project and fixed Auth operations only; never relay raw caller payloads.
export function restIdentity({token,apiKey,fetcher=fetch,clock=Date.now}){
 if(typeof token!=='function'||!/^AIza[0-9A-Za-z_-]{35}$/.test(apiKey??''))throw Error('Fixed-project Auth configuration required');
 const call=async(suffix,body)=>{const r=await fetcher('https://identitytoolkit.googleapis.com/v1/projects/vlxd-bay-hai/accounts'+suffix+'?key='+encodeURIComponent(apiKey),{method:'POST',headers:{Authorization:'Bearer '+await token(),'Content-Type':'application/json'},body:JSON.stringify(body),redirect:'manual',signal:AbortSignal.timeout(15000)});if(!r.ok)deny('AUTH_SERVICE','Firebase Auth từ chối hoặc chưa xác nhận thao tác; kiểm tra IAM.',502);return r.json();};
 const lookup=async(query)=>{const r=await call(':lookup',query);if(r.users===undefined||Array.isArray(r.users)&&r.users.length===0)return null;if(!Array.isArray(r.users)||r.users.length!==1)deny('AUTH_SERVICE','Kết quả tra cứu Auth không hợp lệ.',502);const u=r.users[0];return {uid:assertId(u.localId),email:emailValue(u.email),disabled:u.disabled===true,validSince:String(u.validSince??'0')};};
 const update=async(uid,fields)=>{assertId(uid);const r=await call(':update',{localId:uid,...fields});if(r.localId!==uid)deny('AUTH_UNCERTAIN','UID phản hồi không khớp.',502);};
 return {byUid:uid=>lookup({localId:[assertId(uid)]}),byEmail:email=>lookup({email:[emailValue(email)]}),async create({uid,email,password,displayName,disabled}){if(disabled!==true)throw Error('Create disabled only');const r=await call('',{localId:assertId(uid),email:emailValue(email),password:passwordValue(password),displayName,disabled:true});if(r.localId!==uid)deny('AUTH_UNCERTAIN','UID tạo không khớp.',502);},update:(uid,v)=>{if(Object.keys(v).length!==1)throw Error('Invalid Auth update');if(typeof v.disabled==='boolean')return update(uid,{disableUser:v.disabled});return update(uid,{password:passwordValue(v.password)});},revoke:uid=>update(uid,{validSince:String(Math.floor(clock()/1000))}),async remove(uid){await call(':delete',{localId:assertId(uid)});}};
}
