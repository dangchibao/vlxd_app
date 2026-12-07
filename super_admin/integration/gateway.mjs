// Shared Request/Response gateway. This revision is deliberately isolated;
// never pass production credentials, URLs or data to this entry point.
import {Operations,COMMANDS} from '../super_admin/operations.mjs';
import {ApiError,STORES,COLLECTIONS,COPY_FIELDS,assertStore,assertCollection,assertId,inspectRows,pageOptions} from '../super_admin/core.mjs';
import {demoAdapter} from '../super_admin/demo.mjs';
import {ProfileOperations} from '../super_admin/profile-admin.mjs';
import {PrivilegedRestSandbox,isProductionWriter} from '../super_admin/privileged-rest.mjs';
import {RELEASE_READY} from '../super_admin/release-policy.mjs';
import {listRefundVouchers} from '../super_admin/refund-vouchers.mjs';
const error=(status,code,message)=>{throw new ApiError(status,code,message);};
const headers={'Cache-Control':'no-store','Content-Type':'application/json; charset=utf-8','X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer','X-Frame-Options':'DENY'};
const reply=(value,status=200)=>Response.json(value,{status,headers});
function failure(e,method){
 if(e instanceof ApiError)return {code:e.code,message:e.message};
 return method==='GET'?{code:'READ_FAILED',message:'Không tải được dữ liệu. Thao tác đọc không thay đổi dữ liệu; hãy kiểm tra kết nối hoặc tải lại trang.'}:{code:'REQUEST_FAILED',message:'Chưa xác nhận kết quả lưu. Kiểm tra lịch sử thao tác trước khi thử lại; không gửi lại bằng mã mới.'};
}

async function body(request){if(request.headers.get('content-type')?.split(';')[0]!=='application/json')error(415,'JSON_REQUIRED','Yêu cầu JSON.');const reader=request.body?.getReader();if(!reader)error(400,'INVALID_JSON','Thiếu nội dung.');let size=0,text='';const decoder=new TextDecoder();for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>8*1024*1024){await reader.cancel();error(413,'BODY_LIMIT','Nội dung quá lớn.');}text+=decoder.decode(value,{stream:true});}text+=decoder.decode();let value;try{value=JSON.parse(text);}catch{error(400,'INVALID_JSON','Nội dung không hợp lệ.');}if(!value||Array.isArray(value)||typeof value!=='object')error(400,'INVALID_JSON','Nội dung không hợp lệ.');return value;}
export function createGateway({backend,authenticate,calculate,origin,authBase,apiKey,readAdapter,profileAdapter,authLifecycle}={}){
 if(!(backend instanceof PrivilegedRestSandbox)||!backend.isolated||!backend.base.startsWith('http://127.0.0.1:')||!backend.root.startsWith('projects/demo-vlxd-superadmin/'))throw Error('Only the isolated REST emulator is allowed.');
 if(!/^http:\/\/127\.0\.0\.1:\d+$/.test(origin??'')||!/^http:\/\/127\.0\.0\.1:\d+\/identitytoolkit\.googleapis\.com$/.test(authBase??''))throw Error('Only loopback origins are allowed.');
 return sharedGateway({backend,authenticate,calculate,origin,authBase,apiKey,readAdapter,profileAdapter,authLifecycle,cloud:false});
}
export function createCloudGateway({backend,authenticate,calculate,apiKey,readAdapter}={}){
 if(!readAdapter||backend?.isolated!==false||backend.writable!==false&&(!RELEASE_READY||!isProductionWriter(backend)))throw Error('Cloud adapter not permitted.');
 return sharedGateway({backend,authenticate,calculate,apiKey,readAdapter,profileAdapter:backend.writable?backend.profileAdapter:undefined,authLifecycle:backend.writable?backend.authLifecycle:undefined,origin:'https://vlxd-admin.pages.dev',authBase:'https://identitytoolkit.googleapis.com',cloud:true});
}
function sharedGateway({backend,authenticate,calculate,origin,authBase,apiKey,readAdapter,profileAdapter,authLifecycle,cloud}){
 if(typeof authenticate!=='function'||typeof calculate!=='function')throw Error('Authentication and domain calculator required.');
 const readOnly=cloud&&(!RELEASE_READY||!isProductionWriter(backend));
 const ops=new Operations(backend,{calculate}),db=readAdapter??demoAdapter({backend});
 if(profileAdapter&&!(cloud?['iam-existing','iam-lookup'].includes(profileAdapter.mode)&&isProductionWriter(backend):['emulator','iam-existing'].includes(profileAdapter.mode)))throw Error('Only emulator profile adapter allowed.');
 const profiles=profileAdapter?new ProfileOperations(profileAdapter):null;
 return async request=>{try{
 const url=new URL(request.url),method=request.method,from=request.headers.get('origin');
 if(url.origin!==origin||from&&from!==origin||request.headers.get('sec-fetch-site')==='cross-site')error(403,'INVALID_ORIGIN','Nguồn truy cập không được phép.');
 if(method!=='GET'&&!(method==='POST'&&from===origin))error(405,'METHOD','Thao tác không được phép.');
 if(method==='GET'&&url.pathname==='/api/config')return reply({demo:false,readOnly,onlineReadOnly:readOnly,accessKeyRequired:cloud,apiKey,authBase,stores:STORES,collections:COLLECTIONS,copyFields:COPY_FIELDS,commands:readOnly?{}:COMMANDS,automaticBackup:false,profileMode:profileAdapter?.mode??null,authLifecycle:!readOnly&&Boolean(authLifecycle),release:cloud?'unified-cloud-candidate':'unified-isolated'});
 if(readOnly&&method!=='GET')error(503,'RELEASE_LOCKED','Chưa mở quyền ghi dữ liệu thật.');
 if(!url.pathname.startsWith('/api/'))error(404,'NOT_FOUND','Không tìm thấy chức năng.');
 const token=/^Bearer ([^\s]{1,8192})$/.exec(request.headers.get('authorization')??'')?.[1];if(!token)error(401,'LOGIN_REQUIRED','Cần đăng nhập.');
 const actor=await authenticate(token);if(!actor?.uid)error(403,'ACCESS_DENIED','Không có quyền quản trị.');
 const p=url.pathname.split('/').slice(2).map(decodeURIComponent);
 if(method==='GET'&&url.pathname==='/api/session')return reply({uid:actor.uid,readOnly,demo:false});
 if(method==='GET'&&p[0]==='stores'&&[3,4].includes(p.length)){const store=assertStore(p[1]);if(p[2]==='overview'&&p.length===3)return reply(cloud?await db.overview(store):await ops.overview(store,actor));const collection=assertCollection(p[2]);if(collection==='accounts'&&!cloud)error(501,'ACCOUNT_MANAGEMENT_PENDING','Quản lý tài khoản chưa được tích hợp vào bộ API này.');if(p.length===3){const options=pageOptions(url.searchParams);if(cloud)options.limit=Math.min(options.limit,25);const result=await db.list(store,collection,options);return reply({...result,inspection:inspectRows(collection,result.rows)});}const row=await db.detail(store,collection,assertId(p[3]));return reply({...row,inspection:inspectRows(collection,[row])});}
 if(readOnly)error(503,'RELEASE_LOCKED','Chức năng quản trị chưa được phát hành.');
 if(p[0]!=='admin')error(404,'NOT_FOUND','Không tìm thấy chức năng.');
 const kind=p[1];
 if(method==='GET'){
 if(kind==='refund-vouchers'&&p.length===3){
  const store=assertStore(url.searchParams.get('store')),orderId=assertId(p[2]);
  const {data}=(await backend.snapshots([store]))[store];
  const order=data.orders.find(row=>row.id===orderId);
  if(!order)error(404,'NOT_FOUND','Không tìm thấy hóa đơn.');
  const rows=listRefundVouchers(data.audit,orderId);
  return reply({rows,legacyAmount:(order.refund??0)-rows.filter(row=>!row.voided).reduce((sum,row)=>sum+row.amount,0)});
 }
 if(kind==='auth-lifecycle'&&p.length===2&&authLifecycle)return reply({rows:await authLifecycle.store.history(assertStore(url.searchParams.get('store')))});
 if(kind==='profiles'&&p.length===2&&profiles){const store=assertStore(url.searchParams.get('store'));const rows=await profileAdapter.list(store);try{const history=await profileAdapter.history(store);if(!Array.isArray(history)||history.some(row=>!row||typeof row.after!=='object'||row.after===null))error(422,'PROFILE_HISTORY_INVALID','Lịch sử quyền có bản ghi không hợp lệ.');return reply({rows,history});}catch(e){return reply({rows,history:null,historyError:failure(e,'GET')});}}
 if(kind==='suppliers'&&p.length===2)return reply(await ops.suppliers(assertStore(url.searchParams.get('store'))));
 if(kind==='supplier-return-estimate'&&p.length===2)return reply(await ops.supplierReturnEstimate(url.searchParams.get('store'),url.searchParams.get('bill'),Number(url.searchParams.get('quantity')),actor));
 if(kind==='related'&&p.length===3)return reply(await ops.related(assertStore(url.searchParams.get('store')),assertId(p[2])));
 if(kind==='doctor'&&p.length===2)return reply(await ops.doctor(assertStore(url.searchParams.get('store')),actor));
 if(kind==='business-history'&&p.length===2)return reply(await backend.businessHistory(assertStore(url.searchParams.get('store')),{...pageOptions(url.searchParams),archived:url.searchParams.get('archived')==='1'}));
 if(['plans','operations','backups','jobs'].includes(kind)&&[2,3].includes(p.length)){
  if(p.length===2&&kind!=='plans'&&url.searchParams.has('limit'))return reply(await backend.listPage(kind,pageOptions(url.searchParams)));
  const value=p.length===2?await backend.list(kind):await backend.get(kind,assertId(p[2]));
  if(!value)error(404,'NOT_FOUND','Không tìm thấy bản lưu.');return reply(value);
 }
 }
 if(method==='POST'){
 const now=Math.floor(Date.now()/1000);if(!Number.isInteger(actor.authTime)||actor.authTime<now-300||actor.authTime>now+30)error(403,'REAUTH_REQUIRED','Đăng nhập lại trước khi lưu.');
 const b=await body(request);const consent=()=>{if(b.accepted!==true)error(400,'CONFIRM_REQUIRED','Cần tích ô xác nhận.');};
 if(kind==='auth-lifecycle'&&p.length===3&&authLifecycle){if(p[2]==='preview')return reply(await authLifecycle.preview(b,actor));if(p[2]==='apply')return reply(await authLifecycle.apply(b,actor));}
 if(kind==='profiles'&&p.length===3&&profiles){if(p[2]==='preview')return reply(await profiles.preview(b,actor));if(p[2]==='apply')return reply(await profiles.apply(b,actor));}
 if(kind==='preview'&&p.length===2)return reply(await ops.preview(b,actor));
 if(kind==='plans'&&p.length===4&&p[3]==='apply'){consent();return reply(await ops.apply(assertId(p[2]),b.digest,actor));}
 if(kind==='transfer'&&p.length===3&&p[2]==='preview')return reply(await ops.previewTransfer(b,actor));
 if(kind==='suppliers'&&p.length===3&&p[2]==='preview')return reply(await ops.previewSupplier(b,actor));
 if(kind==='catalog-import'&&p.length===3&&p[2]==='preview')return reply(await ops.previewImport(b,actor));
 if(kind==='undo'&&p.length===3)return reply(await ops.undo(assertId(p[2]),actor,b.reason));
 if(kind==='backups'&&p.length===2)return reply(await ops.backup(b.stores,actor));
 if(kind==='business-history'&&p.length===3&&p[2]==='archive'){consent();return reply(await backend.archiveBusinessHistory(actor));}
 if(kind==='backups'&&p.length===3&&p[2]==='import')return reply(await ops.importBackup(b.backup,actor));
 if(kind==='restore'&&p.length===2)return reply(await ops.restore(b,actor));
 if(kind==='copy'&&p.length===3&&p[2]==='preview')return reply(await ops.previewCopy(b));
 if(kind==='jobs'&&p.length===2){consent();if(!/^[a-f0-9]{64}$/.test(b.previewDigest??''))error(400,'COPY_PREVIEW_REQUIRED','Cần xem trước.');return reply(await ops.createCopyJob(b,actor));}
 if(kind==='jobs'&&p.length===4&&p[3]==='step')return reply(await ops.stepCopy(assertId(p[2]),b.cursor,actor));
 if(kind==='jobs'&&p.length===4&&p[3]==='rollback'){consent();return reply(await ops.rollbackCopy(assertId(p[2]),actor,b.reason,b.index));}
 }
 error(405,'ADMIN_ROUTE','Chưa hỗ trợ thao tác này.');
 }catch(e){return reply(failure(e,request.method),e instanceof ApiError?e.status:500);}};
}
