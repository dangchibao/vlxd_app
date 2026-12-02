import { mkdir, readdir, readFile, link, open, unlink } from 'node:fs/promises';
import { join } from 'node:path';
import { randomUUID } from 'node:crypto';
import { hash, verifyBackup } from './state.mjs';
export const backupDay=date=>new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Ho_Chi_Minh'}).format(date);
// Read only the last durable DEMO snapshot, never write to the running state.
// A hard link publishes a completed, fsynced file without replacing an existing file.
export async function dailyBackup(stateFile,directory,now=new Date()){
 const day=backupDay(now),filename=`vlxd-demo-${day}.json`,path=join(directory,filename);
 await mkdir(directory,{recursive:true,mode:0o700});
 const files=(await readdir(directory)).filter(n=>/^vlxd-demo-\d{4}-\d{2}-\d{2}\.json$/.test(n));
 if(files.includes(filename)){verifyBackup(JSON.parse(await readFile(path,'utf8')));return {status:'exists',day};}
 if(files.length>=14)return {status:'full',day};
 let envelope;try{envelope=JSON.parse(await readFile(stateFile,'utf8'));}catch(e){if(e.code==='ENOENT')return {status:'empty',day};throw e;}
 if(envelope.value?.version!==1||hash(envelope.value)!==envelope.sha256)throw Error('Dữ liệu thử bị lỗi kiểm tra; chưa sao lưu.');
 const backup={id:randomUUID(),format:'vlxd-superadmin-backup-1',at:now.toISOString(),actor:'DEMO-AUTOMATIC-BACKUP',stores:envelope.value.stores,excludes:['Firebase Auth/password/token','Outbox/SQLite trên thiết bị','Ảnh ngoài Firestore','Nhật ký quản trị ngoài snapshot','Hồ sơ quyền cửa hàng' ]};backup.sha256=hash(backup);verifyBackup(backup);
 const encoded=JSON.stringify(backup);if(Buffer.byteLength(encoded)>16*1024*1024)throw Error('Bản sao vượt 16 MiB; cần xuất theo cửa hàng.');
 const temp=join(directory,`.pending-${randomUUID()}`);try{const handle=await open(temp,'wx',0o600);try{await handle.writeFile(encoded);await handle.sync();}finally{await handle.close();}try{await link(temp,path);}catch(e){if(e.code==='EEXIST'){verifyBackup(JSON.parse(await readFile(path,'utf8')));return {status:'exists',day};}throw e;}return {status:'saved',day};}finally{await unlink(temp).catch(()=>{});}
}
export async function listDaily(directory){const names=await readdir(directory).catch(e=>{if(e.code==='ENOENT')return [];throw e;});return names.filter(n=>/^vlxd-demo-\d{4}-\d{2}-\d{2}\.json$/.test(n)).sort().reverse();}
export async function readDaily(directory,name){if(!/^vlxd-demo-\d{4}-\d{2}-\d{2}\.json$/.test(name))throw Error('Tên bản sao không hợp lệ.');const data=JSON.parse(await readFile(join(directory,name),'utf8'));verifyBackup(data);return data;}
