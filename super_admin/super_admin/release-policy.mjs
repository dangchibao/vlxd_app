import {ApiError} from './core.mjs';
// This candidate has not passed a real-device migration or Cloudflare runtime acceptance.
// Do not turn this on by environment variable, query, or user role.
export const RELEASE_READY=false;
export const RELEASE_ID='vlxd-admin-1.0.0-candidate';
export function requireProductionRelease(){if(!RELEASE_READY)throw new ApiError(503,'RELEASE_LOCKED','Chưa nghiệm thu phát hành quyền ghi thật.');}
export const rolloutRef=Object.freeze(['superAdminControlSystem','rollout']);
export function requireRollout(value,now=Date.now()){
 if(!value||value.release!==RELEASE_ID||value.enabled!==true||value.rulesVerified!==true||value.backupVerified!==true||value.stores?.['bay-hai']!==true||value.stores?.['hai-soc']!==true||(value.permanent!==true&&(!Number.isSafeInteger(value.expiresAt)||value.expiresAt<=now||value.expiresAt>now+86400000)))throw new ApiError(409,'ROLLOUT_REQUIRED','Chưa xác nhận cập nhật thiết bị, Rules và bản sao lưu cho cả hai cửa hàng.');
}
