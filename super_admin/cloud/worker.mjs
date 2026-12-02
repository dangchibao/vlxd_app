// Unified Pages entrypoint candidate. Never run a deployment from this package.
import {ApiError} from '../super_admin/core.mjs';
import {ApiError as ApiError2} from '../online/core.mjs';
import {RELEASE_READY,RELEASE_ID} from '../super_admin/release-policy.mjs';
import {createProductionWriter,createIamTransactionCandidate} from '../super_admin/privileged-rest.mjs';
import {allowedAccounts,authenticated,decodeClaims} from '../online/worker.mjs';
import {requireAccessKey,validatedAccessVerifiers} from '../online/access-key.mjs';
import {createCloudGateway} from '../integration/gateway.mjs';
import {createLiveReader} from '../integration/live-read.mjs';
import {loadCalculator} from '../integration/domain-js.mjs';
const origin2='https://vlxd-admin.pages.dev';
const approved=new Map([['vTqMT6544MUVsymit010zVhkIo03','admin@accounts.bayhai.invalid'],['DmO4EXiTUTVQMiBIN83FyDYkNK63','dangchibao2001@gmail.com']]);
const assets2=new Set(['/','/index.html','/app.js','/admin-ui.js','/business-ui.js','/form-ui.js','/friendly-ui.js','/workflow-ui.js','/quote-files.js','/unit-edit.js','/style.css','/pwa.js','/manifest.webmanifest','/sw.js','/icon-192.png','/icon-512.png','/icon-maskable.png']);
const headers={'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','X-Frame-Options':'DENY','Referrer-Policy':'no-referrer','Strict-Transport-Security':'max-age=31536000','Content-Security-Policy':"default-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self' https://identitytoolkit.googleapis.com; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; form-action 'self'; object-src 'none'"};
const reject=(status,code,message)=>{throw new ApiError(status,code,message);};
const safeResponse=r=>{const h=new Headers(r.headers);for(const [k,v] of Object.entries(headers))h.set(k,v);return new Response(r.body,{status:r.status,headers:h});};
import {googleServiceToken} from '../super_admin/service-account.mjs';
import {timingSafeEqual} from 'node:crypto';
// Persistent trusted-device credentials; Firebase authentication remains mandatory on every request.
import { createHmac as trustedHmac, randomBytes as trustedRandom, createCipheriv as sessionCipher, createDecipheriv as sessionDecipher } from 'node:crypto';
const trustedMaxAge=400*24*60*60;
const trustedId=/^[a-f0-9]{64}$/;
const trustedCookieName=actor=>'__Host-vlxd-trust-'+actor.uid;
function trustedCookieValue(request,actor){
  const prefix=trustedCookieName(actor)+'=';
  const values=(request.headers.get('Cookie')||'').split(';').map(s=>s.trim()).filter(s=>s.startsWith(prefix));
  return values.length===1?values[0].slice(prefix.length):'';
}
function trustedSignature(actor,verifiers,id){
  return trustedHmac('sha256',Buffer.from(verifiers[actor.uid],'hex')).update(JSON.stringify(['vlxd-device-v1',actor.uid,id,actor.validSince,Number.isFinite(actor.passwordUpdatedAt)?actor.passwordUpdatedAt:0])).digest('hex');
}
function trustedParse(request,actor,verifiers){
  const token=trustedCookieValue(request,actor);
  const parts=token.split('.');
  if(parts.length!==2||!parts.every(p=>trustedId.test(p)))return null;
  const [id,mac]=parts;
  return timingSafeEqual(Buffer.from(mac,'hex'),Buffer.from(trustedSignature(actor,verifiers,id),'hex'))?id:null;
}
function trustedSetCookie(actor,verifiers,id){
  return `${trustedCookieName(actor)}=${id}.${trustedSignature(actor,verifiers,id)}; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=${trustedMaxAge}`;
}
function trustedClearCookie(actor){return `${trustedCookieName(actor)}=; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=0`;}
function trustedWithCookie(response,cookie){const h=new Headers(response.headers);h.append('Set-Cookie',cookie);return new Response(response.body,{status:response.status,headers:h});}
// Resume only the original short-lived Firebase ID token, never a refresh token.
// A trusted-device credential and Firebase account validation are still mandatory.
const resumeCookieName='__Host-vlxd-admin-session';
function resumeCookie(value='',age=0){return `${resumeCookieName}=${value}; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=${age}`;}
function resumeRead(request){const p=resumeCookieName+'=';const items=(request.headers.get('Cookie')||'').split(';').map(x=>x.trim()).filter(x=>x.startsWith(p));const value=items.length===1?items[0].slice(p.length):'';return value.length<=3500&&/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(value)?value:'';}
function resumeFor(actor){const exp=decodeClaims(actor.token).exp;const age=Math.min(3600,exp-Math.floor(Date.now()/1000));return age>0&&actor.token.length<=3500?resumeCookie(actor.token,age):resumeCookie();}
// Long-lived session: encrypted refresh token, bound to a revocable trusted device.
// Only Firebase issues new ID tokens; auth_time is never modified.
const persistentCookieName='__Host-vlxd-admin-refresh';
function persistentCookie(value='',age=0){return `${persistentCookieName}=${value}; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=${age}`;}
function validRefreshToken(value){return typeof value==='string'&&value.length>=16&&value.length<=2200&&/^[!-~]+$/.test(value);}
function persistentKey(verifiers,uid){return trustedHmac('sha256',Buffer.from(verifiers[uid],'hex')).update('vlxd-refresh-encryption-v1').digest();}
function sealRefresh(uid,id,token,verifiers){
  if(!validRefreshToken(token)||!trustedId.test(id))reject(503,'SESSION_CONFIG','Không thể lưu phiên đăng nhập.');
  const iv=trustedRandom(12),prefix=uid+'.'+id,c=sessionCipher('aes-256-gcm',persistentKey(verifiers,uid),iv);
  c.setAAD(Buffer.from('vlxd-refresh-v1:'+prefix));
  const encrypted=Buffer.concat([c.update(token,'utf8'),c.final()]);
  return persistentCookie([prefix,iv.toString('base64url'),encrypted.toString('base64url'),c.getAuthTag().toString('base64url')].join('.'),trustedMaxAge);
}
function openRefresh(request,env,accounts){
  const prefix=persistentCookieName+'=',items=(request.headers.get('Cookie')||'').split(';').map(s=>s.trim()).filter(s=>s.startsWith(prefix));
  if(!items.length)return null;
  if(items.length!==1)reject(403,'LOGIN_REQUIRED','Phiên không hợp lệ.');
  const value=items[0].slice(prefix.length),[uid,id,iv,data,tag,...extra]=value.split('.');
  if(value.length>3500||extra.length||!accounts.has(uid)||!trustedId.test(id||'')||![iv,data,tag].every(x=>typeof x==='string'&&/^[A-Za-z0-9_-]+$/.test(x)))reject(403,'LOGIN_REQUIRED','Phiên không hợp lệ.');
  const verifiers=validatedAccessVerifiers(env,accounts);let token;
  try{const d=sessionDecipher('aes-256-gcm',persistentKey(verifiers,uid),Buffer.from(iv,'base64url'));d.setAAD(Buffer.from('vlxd-refresh-v1:'+uid+'.'+id));d.setAuthTag(Buffer.from(tag,'base64url'));token=Buffer.concat([d.update(Buffer.from(data,'base64url')),d.final()]).toString('utf8');if(!validRefreshToken(token))throw Error();}catch{reject(403,'LOGIN_REQUIRED','Phiên đã hết hiệu lực.');}
  if(!trustedCookieValue(request,{uid}).startsWith(id+'.'))reject(403,'ACCESS_KEY_REQUIRED','Thiết bị chưa được ghi nhớ.');
  return {uid,id,token,verifiers};
}
async function exchangeRefresh(token,env,fetcher){
  if(!validRefreshToken(token))reject(400,'BAD_REQUEST','Phiên không hợp lệ.');
  const r=await fetcher('https://securetoken.googleapis.com/v1/token?key='+encodeURIComponent(env.FIREBASE_API_KEY),{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:new URLSearchParams({grant_type:'refresh_token',refresh_token:token}).toString(),redirect:'manual',signal:AbortSignal.timeout(15000)});
  if(r.status>=500||r.status===429)reject(503,'SESSION_TEMPORARY','Chưa kết nối được dịch vụ xác thực.');
  if(!r.ok)reject(403,'LOGIN_REQUIRED','Phiên đã hết hiệu lực. Đăng nhập lại.');
  const v=await r.json();if(typeof v.id_token!=='string'||v.id_token.length>8192||!validRefreshToken(v.refresh_token)||typeof v.user_id!=='string')reject(503,'SESSION_TEMPORARY','Phản hồi xác thực không hợp lệ.');
  return {idToken:v.id_token,refreshToken:v.refresh_token,uid:v.user_id};
}
function withBearer(request,token){const h=new Headers(request.headers);h.set('Authorization','Bearer '+token);h.delete('X-VLXD-Access-Key');return new Request(request.url,{method:'GET',headers:h});}
function trustedRecent(actor){const now=Math.floor(Date.now()/1000);if(!Number.isInteger(actor.authTime)||actor.authTime<now-300||actor.authTime>now+30)reject(403,'REAUTH_REQUIRED','Đăng nhập lại trước khi quản lý thiết bị.');}
function trustedVersion(actor,verifiers){return trustedSignature(actor,verifiers,'device-generation');}
function trustedStore(secret,fetcher){
  const cfg=JSON.parse(secret);if(cfg?.project_id!=='vlxd-bay-hai'||cfg?.client_email!=='vlxd-super-admin@vlxd-bay-hai.iam.gserviceaccount.com')reject(503,'CONFIG','Sai tài khoản dịch vụ.');
  const token=googleServiceToken(secret,{fetcher});
  const uri=uid=>'https://firestore.googleapis.com/v1/projects/vlxd-bay-hai/databases/(default)/documents/superAdminControlSystem/trustedDevices_'+encodeURIComponent(uid);
  async function call(uid,method,query='',body){const r=await fetcher(uri(uid)+query,{method,headers:{Authorization:'Bearer '+await token(),...(body?{'Content-Type':'application/json'}:{})},...(body?{body:JSON.stringify(body)}:{}),redirect:'manual',signal:AbortSignal.timeout(15000)});return r;}
  return {
    async read(uid){const r=await call(uid,'GET');if(r.status===404)return {entries:[],updateTime:null};if(!r.ok)reject(503,'TRUST_STORE','Không đọc được danh sách thiết bị.');const doc=await r.json();let entries;try{entries=JSON.parse(doc.fields?.devices?.stringValue);if(!Array.isArray(entries)||entries.length>12||new Set(entries.map(e=>e.id)).size!==entries.length||entries.some(e=>!e||!trustedId.test(e.id)||!trustedId.test(e.version)||!Number.isSafeInteger(e.createdAt))||typeof doc.updateTime!=='string')throw Error();}catch{reject(503,'TRUST_STORE','Dữ liệu thiết bị không hợp lệ.');}return {entries,updateTime:doc.updateTime};},
    async save(uid,previous,entries){const q='?updateMask.fieldPaths=devices&'+(previous.updateTime?'currentDocument.updateTime='+encodeURIComponent(previous.updateTime):'currentDocument.exists=false');const r=await call(uid,'PATCH',q,{fields:{devices:{stringValue:JSON.stringify(entries)}}});if(!r.ok)reject(409,'TRUST_CONFLICT','Chưa lưu được thiết bị. Vui lòng thử lại.');}
  };
}
async function trustedAuthorize(request,actor,env,accounts,getStore){
  // Always validate the configured verifier map, even on trusted devices.
  const verifiers=validatedAccessVerifiers(env,accounts);
  if(request.headers.get('X-VLXD-Access-Key')){requireAccessKey(request,actor,env,accounts);return {verifiers,raw:true,id:null};}
  const id=trustedParse(request,actor,verifiers);
  if(id){const records=await getStore().read(actor.uid);if(records.entries.some(e=>e.id===id&&e.version===trustedVersion(actor,verifiers)))return {verifiers,raw:false,id,records};}
  reject(403,'ACCESS_KEY_REQUIRED','Thiết bị chưa được ghi nhớ hoặc đã bị thu hồi. Nhập lại mật khẩu và mã truy cập.');
}
async function trustedRoute(request,url,actor,auth,getStore){
  const store=getStore();const version=trustedVersion(actor,auth.verifiers);
  if(url.pathname==='/api/trusted-devices'&&request.method==='GET'){
    const records=auth.records||await store.read(actor.uid);
    const current=trustedParse(request,actor,auth.verifiers);
    return Response.json({devices:records.entries.filter(e=>e.version===version).map(e=>({id:e.id,createdAt:e.createdAt,current:e.id===current}))});
  }
  if(request.method!=='POST')reject(405,'METHOD','Thao tác không được phép.');
  trustedRecent(actor);
  if(url.pathname==='/api/trusted-devices/enroll'){
    if(!auth.raw)reject(403,'ACCESS_KEY_REQUIRED','Cần mã truy cập để thêm thiết bị.');
    const previous=await store.read(actor.uid),id=trustedRandom(32).toString('hex');
    const current=trustedParse(request,actor,auth.verifiers);
    const entries=previous.entries.filter(e=>e.version===version&&e.id!==current);
    if(entries.length>=12)reject(409,'TRUST_LIMIT','Đã có 12 thiết bị. Thu hồi thiết bị cũ trước.');
    entries.push({id,version,createdAt:Date.now()});await store.save(actor.uid,previous,entries);
    return trustedWithCookie(Response.json({ok:true}),trustedSetCookie(actor,auth.verifiers,id));
  }
  if(url.pathname==='/api/trusted-devices/revoke'){
    let body;try{const text=await request.text();if(text.length>1024)throw Error();body=JSON.parse(text);}catch{reject(400,'BAD_REQUEST','Yêu cầu không hợp lệ.');}
    if(body?.all!==true&&!trustedId.test(body?.id||''))reject(400,'BAD_REQUEST','Thiếu mã thiết bị.');
    const previous=await store.read(actor.uid),current=trustedParse(request,actor,auth.verifiers);
    const entries=body.all===true?[]:previous.entries.filter(e=>e.id!==body.id);
    await store.save(actor.uid,previous,entries);
    const clear=body.all===true||body.id===current;const response=Response.json({ok:true,currentRevoked:clear});
    return clear?trustedWithCookie(response,trustedClearCookie(actor)):response;
  }
  reject(404,'NOT_FOUND','Không tìm thấy trang.');
}

export function createUnifiedCloudWorker(fetcher = fetch) {
  let trustedStorage, trustedSecret;
  let cached, secret, lastAuthSecret, writeMode, lookupMode, lifecycleMode, keyMode, calculator;
  return { async fetch(request, env) {
    try {
      const url = new URL(request.url), from = request.headers.get("Origin"), method = request.method;
      if (url.origin !== origin2 || from && from !== origin2 || request.headers.get("Sec-Fetch-Site") === "cross-site" && !(method === "GET" && url.pathname === "/" && request.headers.get("Sec-Fetch-Mode") === "navigate")) reject(403, "INVALID_ORIGIN", "Ngu\u1ED3n truy c\u1EADp kh\xF4ng \u0111\u01B0\u1EE3c ph\xE9p.");
      if (assets2.has(url.pathname)) {
        if (method !== "GET") reject(405, "METHOD", "Thao t\xE1c kh\xF4ng \u0111\u01B0\u1EE3c ph\xE9p.");
        return safeResponse(await env.ASSETS.fetch(request));
      }
      if (!url.pathname.startsWith("/api/")) reject(404, "NOT_FOUND", "Kh\xF4ng t\xECm th\u1EA5y trang.");
      // Logout is a same-origin cookie operation, independent of the business write switch.
      if(url.pathname==='/api/session/end'){
        if(method!=='POST'||from!==origin2)reject(403,'INVALID_ORIGIN','Yêu cầu đăng xuất không hợp lệ.');
        return safeResponse(trustedWithCookie(trustedWithCookie(Response.json({ok:true}),resumeCookie()),persistentCookie()));
      }
      const writable = RELEASE_READY && env.VLXD_ENABLE_WRITES === "1";
      const authLookup = writable && env.VLXD_ENABLE_AUTH_LOOKUP === "1";
      const authLifecycle = authLookup && env.VLXD_ENABLE_AUTH_LIFECYCLE === "1";
      if (method !== "GET" && ((!writable && url.pathname!=='/api/session/persist') || method !== "POST" || from !== origin2)) reject(503, "RELEASE_LOCKED", "Ch\u01B0a ph\xE1t h\xE0nh quy\u1EC1n ghi d\u1EEF li\u1EC7u th\u1EADt.");
      if (!/^AIza[0-9A-Za-z_-]{35}$/.test(env.FIREBASE_API_KEY ?? "")) reject(503, "CONFIG", "Ch\u01B0a c\u1EA5u h\xECnh \u0111\u0103ng nh\u1EADp.");
      const accounts = allowedAccounts(env);
      if (accounts.size !== approved.size || [...approved].some(([uid, email]) => accounts.get(uid) !== email)) reject(503, "CONFIG", "Danh s\xE1ch qu\u1EA3n tr\u1ECB kh\xF4ng \u0111\xFAng c\u1EA5u h\xECnh \u0111\xE3 duy\u1EC7t.");
      const config = url.pathname === "/api/config";
      if (config && method === "GET") {
        const { STORES: STORES3, COLLECTIONS: COLLECTIONS3, COPY_FIELDS: COPY_FIELDS3 } = await import('../super_admin/core.mjs');
        const { COMMANDS: COMMANDS2 } = await import('../super_admin/operations.mjs');
        return safeResponse(Response.json({ demo: false, readOnly: !writable, onlineReadOnly: !writable, accessKeyRequired: true, trustedDevices: true, persistentLogin: true, apiKey: env.FIREBASE_API_KEY, authBase: "https://identitytoolkit.googleapis.com", stores: STORES3, collections: COLLECTIONS3, copyFields: COPY_FIELDS3, commands: writable ? COMMANDS2 : {}, automaticBackup: false, authLifecycle, profileMode: writable ? authLookup ? "iam-lookup" : "iam-existing" : null, release: RELEASE_ID }));
      }
      const resuming=url.pathname==='/api/session/resume';
      const getStore=()=>{if(!trustedStorage||trustedSecret!==env.VLXD_IAM_SECRET){trustedStorage=trustedStore(env.VLXD_IAM_SECRET,fetcher);trustedSecret=env.VLXD_IAM_SECRET;}return trustedStorage;};
      let persistent=null, renewed=null;
      if(resuming){
        if(method!=='GET'||request.headers.get('Sec-Fetch-Site')!=='same-origin')reject(403,'INVALID_ORIGIN','Yêu cầu khôi phục không hợp lệ.');
        persistent=openRefresh(request,env,accounts);
        if(persistent){
          const records=await getStore().read(persistent.uid);
          if(!records.entries.some(e=>e.id===persistent.id))reject(403,'ACCESS_KEY_REQUIRED','Thiết bị đã bị thu hồi.');
          renewed=await exchangeRefresh(persistent.token,env,fetcher);
          if(renewed.uid!==persistent.uid)reject(403,'ACCESS_DENIED','Phiên không hợp lệ.');
          request=withBearer(request,renewed.idToken);
        }else{
          const token=resumeRead(request);if(!token)return safeResponse(Response.json({code:'LOGIN_REQUIRED'},{status:401}));
          request=withBearer(request,token);
        }
      }
      const actor = await authenticated(request, env, fetcher);
      const deviceAuth=await trustedAuthorize(request,actor,env,accounts,getStore);
      if(resuming){
        if(!deviceAuth.id||persistent&&(actor.uid!==persistent.uid||deviceAuth.id!==persistent.id))reject(403,'ACCESS_KEY_REQUIRED','Thiết bị chưa được ghi nhớ.');
        const response=trustedWithCookie(Response.json({idToken:actor.token}),trustedSetCookie(actor,deviceAuth.verifiers,deviceAuth.id));
        return safeResponse(renewed?trustedWithCookie(response,sealRefresh(actor.uid,deviceAuth.id,renewed.refreshToken,deviceAuth.verifiers)):response);
      }
      if(url.pathname==='/api/session/persist'){
        if(method!=='POST'||from!==origin2||request.headers.get('Sec-Fetch-Site')!=='same-origin'||!deviceAuth.id||deviceAuth.raw)reject(403,'ACCESS_KEY_REQUIRED','Cần thiết bị tin cậy để duy trì đăng nhập.');
        trustedRecent(actor);
        let body;try{const text=await request.text();if(text.length>3000)throw Error();body=JSON.parse(text);}catch{reject(400,'BAD_REQUEST','Yêu cầu không hợp lệ.');}
        const fresh=await exchangeRefresh(body?.refreshToken,env,fetcher);
        if(fresh.uid!==actor.uid)reject(403,'ACCESS_DENIED','Phiên không đúng tài khoản.');
        const verified=await authenticated(withBearer(request,fresh.idToken),env,fetcher);
        if(verified.uid!==actor.uid||verified.authTime!==actor.authTime)reject(403,'ACCESS_DENIED','Phiên không đúng tài khoản.');
        const trust=await trustedAuthorize(withBearer(request,fresh.idToken),verified,env,accounts,getStore);
        if(trust.id!==deviceAuth.id)reject(403,'ACCESS_KEY_REQUIRED','Thiết bị đã bị thu hồi.');
        const response=trustedWithCookie(Response.json({idToken:verified.token}),trustedSetCookie(verified,trust.verifiers,trust.id));
        return safeResponse(trustedWithCookie(response,sealRefresh(verified.uid,trust.id,fresh.refreshToken,trust.verifiers)));
      }
      if(url.pathname==='/api/trusted-devices'||url.pathname.startsWith('/api/trusted-devices/'))return safeResponse(await trustedRoute(request,url,actor,deviceAuth,getStore));
      if (typeof env.VLXD_IAM_SECRET !== "string" || !env.VLXD_IAM_SECRET) reject(503, "CONFIG", "Ch\u01B0a c\u1EA5u h\xECnh kh\xF3a d\u1ECBch v\u1EE5 m\xE1y ch\u1EE7.");
      const authSecret = authLookup ? env.VLXD_AUTH_IAM_SECRET : void 0;
      if (!cached || secret !== env.VLXD_IAM_SECRET || lastAuthSecret !== authSecret || writeMode !== writable || lookupMode !== authLookup || lifecycleMode !== authLifecycle || keyMode !== env.FIREBASE_API_KEY) {
        const reader = createLiveReader(env.VLXD_IAM_SECRET, { fetcher });
        const backend = writable ? createProductionWriter(env.VLXD_IAM_SECRET, { fetcher, authLookup, authLifecycle, authSecret, apiKey: env.FIREBASE_API_KEY }) : createIamTransactionCandidate(env.VLXD_IAM_SECRET, { fetcher });
        cached = { reader, backend };
        secret = env.VLXD_IAM_SECRET;
        lastAuthSecret = authSecret;
        writeMode = writable;
        lookupMode = authLookup;
        lifecycleMode = authLifecycle;
        keyMode = env.FIREBASE_API_KEY;
      }
      const calculate = async (...args) => {
        calculator ??= loadCalculator();
        return (await calculator)(...args);
      };
      const gateway = createCloudGateway({ backend: cached.backend, readAdapter: cached.reader, authenticate: async (token) => token === actor.token ? actor : null, calculate, apiKey: env.FIREBASE_API_KEY });
      const result=await gateway(request);
      if(result.ok&&method==='GET'&&url.pathname==='/api/session'){
        const renewed=deviceAuth.id?trustedWithCookie(result,trustedSetCookie(actor,deviceAuth.verifiers,deviceAuth.id)):result;
        const sessionResponse=trustedWithCookie(renewed,deviceAuth.id?resumeFor(actor):resumeCookie());
        return safeResponse(deviceAuth.id?sessionResponse:trustedWithCookie(sessionResponse,persistentCookie()));
      }
      return safeResponse(result);
    } catch (error2) {
      const known = error2 instanceof ApiError || error2 instanceof ApiError2;
      return safeResponse(Response.json({ code: known ? error2.code : "REQUEST_FAILED", message: known ? error2.message : "Kh\xF4ng ho\xE0n t\u1EA5t y\xEAu c\u1EA7u. Ki\u1EC3m tra c\u1EA5u h\xECnh v\xE0 k\u1EBFt n\u1ED1i." }, { status: known ? error2.status : 500 }));
    }
  } };
}
export default createUnifiedCloudWorker();
