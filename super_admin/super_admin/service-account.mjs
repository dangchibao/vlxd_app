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
export function googleServiceToken(secret,{fetcher=fetch,clock=()=>Date.now(),cryptoImpl=crypto}={}){
 return serviceToken(parseSecret(secret),SCOPE,fetcher,clock,cryptoImpl);
}
export function googleAuthServiceToken(secret,{fetcher=fetch,clock=()=>Date.now(),cryptoImpl=crypto}={}){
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
