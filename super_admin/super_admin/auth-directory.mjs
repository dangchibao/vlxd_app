// Fixed-project, read-only Identity Platform directory. Never returns tokens or password hashes.
import {ApiError,assertId} from './core.mjs';
const fail=(status,code,message)=>{throw new ApiError(status,code,message);};
export function createAuthDirectory({token,fetcher=fetch}={}) {
 if(typeof token!=='function')throw Error('Server OAuth provider required');
 async function lookup(criteria){
  const r=await fetcher('https://identitytoolkit.googleapis.com/v1/projects/vlxd-bay-hai/accounts:lookup',{method:'POST',headers:{Authorization:'Bearer '+await token(),'Content-Type':'application/json'},body:JSON.stringify(criteria),redirect:'manual',signal:AbortSignal.timeout(15000)});
  if(!r.ok)fail(r.status===403?503:502,'AUTH_DIRECTORY','Không đọc được Firebase Auth. Kiểm tra IAM firebaseauth.users.get và OAuth scope.');
  const result=await r.json();if(!Array.isArray(result.users)||result.users.length!==1)fail(422,'AUTH_NOT_FOUND','Không tìm thấy đúng một tài khoản Firebase.');
  const u=result.users[0];assertId(u.localId);if(typeof u.email!=='string'||u.disabled===true)fail(422,'AUTH_DISABLED','Tài khoản Firebase bị khóa hoặc chưa có email.');
  return {uid:u.localId,email:u.email};
 }
 return Object.freeze({async resolve(email){if(typeof email!=='string'||email.length>254||!/^\S+@\S+\.\S+$/.test(email.trim()))fail(422,'AUTH_EMAIL','Email đăng nhập không hợp lệ.');const normalized=email.trim().toLowerCase();const u=await lookup({email:[normalized]});if(u.email.toLowerCase()!==normalized)fail(422,'AUTH_MISMATCH','Email Firebase không khớp.');return u.uid;},async verify(uid){assertId(uid);const u=await lookup({localId:[uid]});if(u.uid!==uid)fail(422,'AUTH_MISMATCH','UID Firebase không khớp.');return u;}});
}
