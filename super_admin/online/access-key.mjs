// Independent high-entropy access secret; not an OTP or phishing-resistant MFA.
// Only SHA-256 verifiers are configured on the server. Never log the header.
import {createHash,timingSafeEqual} from 'node:crypto';
import {ApiError} from './core.mjs';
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
