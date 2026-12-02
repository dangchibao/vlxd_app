import {localProfiles,ProfileOperations} from './profile-admin.mjs';
import http from 'node:http';
import {dailyBackup,listDaily,readDaily} from './automatic-backup.mjs';
import { readFile } from 'node:fs/promises';
import { mkdirSync, openSync, closeSync, writeFileSync, unlinkSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { fileURLToPath } from 'node:url';
import { Operations, COMMANDS } from './operations.mjs';
import { ApiError, COLLECTIONS, COPY_FIELDS, STORES, assertCollection, assertId, assertStore, inspectRows, pageOptions, planCatalogCopy } from './core.mjs';

const assets = new Map([['/unit-edit.js',['unit-edit.js','text/javascript; charset=utf-8']],['/workflow-ui.js', ['workflow-ui.js', 'text/javascript; charset=utf-8']], ['/business-ui.js', ['business-ui.js', 'text/javascript; charset=utf-8']], ['/', ['index.html', 'text/html; charset=utf-8']], ['/app.js', ['app.js', 'text/javascript; charset=utf-8']], ['/admin-ui.js', ['admin-ui.js', 'text/javascript; charset=utf-8']], ['/form-ui.js', ['form-ui.js', 'text/javascript; charset=utf-8']], ['/style.css', ['style.css', 'text/css; charset=utf-8']], ['/friendly-ui.js', ['friendly-ui.js', 'text/javascript; charset=utf-8']]]);
async function jsonBody(request, limit = 65536) {
  if (request.headers['content-type']?.split(';')[0] !== 'application/json') throw new ApiError(415, 'JSON_REQUIRED', 'Yêu cầu JSON.');
  const body = await new Promise((resolve, reject) => {
    const chunks = []; let size = 0;
    request.on('data', chunk => {
      size += chunk.length;
      if (size > limit) reject(new ApiError(413, 'BODY_TOO_LARGE', 'Yêu cầu quá lớn.'));
      else chunks.push(chunk);
    });
    request.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
    request.on('error', reject);
  });
  try { const value = JSON.parse(body); if (!value || Array.isArray(value) || typeof value !== 'object') throw new Error(); return value; }
  catch { throw new ApiError(400, 'INVALID_JSON', 'JSON không hợp lệ.'); }
}
// Public hosting is an explicit read-only mode. Do not trust arbitrary proxy headers.
export function configuredOrigin(value){if(!value)return null;let url;try{url=new URL(value);}catch{throw Error('Invalid public HTTPS origin.');}if(url.protocol!=='https:'||url.username||url.password||url.pathname!=='/'||url.search||url.hash||url.origin!==value||['localhost','127.0.0.1','[::1]'].includes(url.hostname))throw Error('Set exact public HTTPS origin, no path or trailing slash.');return url;}
export function createAdminServer({ adapter, demo = false, apiKey = '', maxRequests = 120, publicOrigin = '' }) {
  const publicUrl=configuredOrigin(publicOrigin);
  if(publicUrl&&(demo||adapter.backend||adapter.authBase||adapter.project!=='vlxd-bay-hai'||adapter.publicReadOnly!==true))throw Error('Public mode refuses all demo/emulator/write adapters.');
  if (apiKey && !/^AIza[0-9A-Za-z_-]{35}$/.test(apiKey)) throw new Error('Firebase Web API key không đúng định dạng công khai; không dùng credential/token tại đây.');
  const rates = new Map();
  const operations = adapter.backend ? new Operations(adapter.backend) : null;
  const profileAdapter=adapter.profileAdmin??(demo&&adapter.backend?.isolated&&adapter.backend?.atomic?localProfiles(adapter.backend):null);
  const profiles=profileAdapter?new ProfileOperations(profileAdapter):null;
  const writable = Boolean(adapter.backend?.writable && adapter.backend?.isolated);
  const authOrigin = adapter.authBase ? new URL(adapter.authBase).origin : '';
  const server = http.createServer(async (request, response) => {
    const headers = {
      'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'DENY', 'Referrer-Policy': 'no-referrer', ...(publicUrl?{'Strict-Transport-Security':'max-age=31536000'}:{}),
      'Content-Security-Policy': `default-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self' https://identitytoolkit.googleapis.com ${authOrigin}; img-src 'self' data: https:; frame-ancestors 'none'; base-uri 'none'; form-action 'self'; object-src 'none'`,
    };
    const send = (status, value) => {
      if (response.writableEnded) return;
      response.writeHead(status, { ...headers, 'Content-Type': 'application/json; charset=utf-8' });
      response.end(JSON.stringify(value));
    };
    try {
      const port = server.address().port;
      const validHosts = publicUrl?[publicUrl.host]:[`127.0.0.1:${port}`, `localhost:${port}`];
      if (!validHosts.includes(request.headers.host)) throw new ApiError(403, 'INVALID_HOST', 'Host không được phép.');
      const origin = publicUrl?.origin??`http://${request.headers.host}`;
      if(typeof request.url!=='string'||!request.url.startsWith('/')||request.url.startsWith('//'))throw new ApiError(400,'INVALID_PATH','Đường dẫn không hợp lệ.');
      const url = new URL(request.url, origin);if(url.origin!==origin)throw new ApiError(400,'INVALID_PATH','Đường dẫn không hợp lệ.');
      const publicNavigation = request.method === 'GET' && url.pathname === '/' && request.headers['sec-fetch-mode'] === 'navigate' && request.headers['sec-fetch-dest'] === 'document' && !request.headers.origin;
      if ((request.headers.origin && request.headers.origin !== origin) || (request.headers['sec-fetch-site'] === 'cross-site' && !publicNavigation)) throw new ApiError(403, 'INVALID_ORIGIN', 'Nguồn truy cập không được phép.');
      const asset = assets.get(url.pathname);
      if (request.method === 'GET' && asset) {
        response.writeHead(200, { ...headers, 'Content-Type': asset[1] });
        response.end(await readFile(new URL(`./public/${asset[0]}`, import.meta.url))); return;
      }
      if (!url.pathname.startsWith('/api/')) throw new ApiError(404, 'NOT_FOUND', 'Không có trang này.');
      const now = Date.now();
      const address = request.socket.remoteAddress;
      const rate = rates.get(address);
      if (!rate || rate.until < now) {if(rates.size>=4096){for(const [key,value] of rates)if(value.until<now)rates.delete(key);if(rates.size>=4096&&!rates.has(address))throw new ApiError(429,'RATE_LIMIT','Máy chủ đang bận. Thử lại sau.');}rates.set(address,{count:1,until:now+60000});}
      else if (++rate.count > maxRequests) throw new ApiError(429, 'RATE_LIMIT', 'Quá nhiều yêu cầu; thử lại sau một phút.');
      if (request.method === 'GET' && url.pathname === '/api/config') {
        send(200, { demo, readOnly: !writable, project: adapter.project ?? (demo ? 'demo-local' : 'vlxd-bay-hai'), apiKey, authBase: adapter.authBase ?? 'https://identitytoolkit.googleapis.com', commands: writable ? COMMANDS : {}, automaticBackup: Boolean(demo&&adapter.daily), profileMode: writable?profileAdapter?.mode??null:null, stores: STORES, collections: COLLECTIONS, copyFields: COPY_FIELDS }); return;
      }
      const match = /^Bearer ([^\s]{1,8192})$/.exec(request.headers.authorization ?? '');
      if (!match) throw new ApiError(401, 'LOGIN_REQUIRED', 'Cần đăng nhập Super Admin.');
      const actor = await adapter.authenticate(match[1]);
      if (request.method === 'GET' && url.pathname === '/api/session') { send(200, { uid: actor.uid, readOnly: !writable, demo }); return; }
      const parts = url.pathname.split('/').slice(2).map(decodeURIComponent);
      if (parts[0] === 'admin') {
        if (!writable || !operations) throw new ApiError(403, 'PRODUCTION_WRITE_DISABLED', 'Bộ quản trị ghi chỉ dùng DEMO/Emulator; production vẫn chỉ đọc.');
        if (request.method === 'GET') {
          if(parts[1]==='profiles'&&profileAdapter&&parts.length===2){const store=assertStore(url.searchParams.get('store'));send(200,{rows:await profileAdapter.list(store),history:await profileAdapter.history(store)});return;}
          if(parts[1]==='daily-backups'&&demo&&adapter.daily){if(parts.length===2){send(200,{files:await listDaily(adapter.daily.directory),last:adapter.daily.last});return;}if(parts.length===3){send(200,await readDaily(adapter.daily.directory,parts[2]));return;}}
          if (parts[1] === 'related' && parts.length === 3) { send(200, await operations.related(assertStore(url.searchParams.get('store')), assertId(parts[2]))); return; }
          if (parts[1] === 'doctor' && parts.length === 2) { send(200, await operations.doctor(assertStore(url.searchParams.get('store')), actor)); return; }
          if (['plans', 'operations', 'backups', 'jobs'].includes(parts[1]) && [2, 3].includes(parts.length)) {
            const value = parts.length === 2 ? await adapter.backend.list(parts[1]) : await adapter.backend.get(parts[1], assertId(parts[2]));
            if (!value) throw new ApiError(404, 'NOT_FOUND', 'Không có bản ghi quản trị.');
            send(200, value); return;
          }
        }
        if (request.method === 'POST') {
          if (request.headers.origin !== origin) throw new ApiError(403, 'ORIGIN_REQUIRED', 'Thiếu origin đúng.');
          const nowSeconds = Math.floor(Date.now() / 1000);
          if (!Number.isInteger(actor.authTime) || actor.authTime < nowSeconds - 300 || actor.authTime > nowSeconds + 30) throw new ApiError(403, 'REAUTH_REQUIRED', 'Đăng nhập lại để xác thực thao tác quản trị (trong 5 phút).');
          const body = await jsonBody(request, 8 * 1024 * 1024);
          if(parts[1]==='profiles'&&profiles&&parts.length===3){if(parts[2]==='preview'){send(200,await profiles.preview(body,actor));return;}if(parts[2]==='apply'){send(200,await profiles.apply(body,actor));return;}}
          if (parts[1] === 'transfer' && parts[2] === 'preview' && parts.length === 3) { send(200, await operations.previewTransfer(body, actor)); return; }
          if (parts[1] === 'catalog-import' && parts[2] === 'preview' && parts.length === 3) { send(200, await operations.previewImport(body, actor)); return; }
          if (parts[1] === 'preview' && parts.length === 2) { send(200, await operations.preview(body, actor)); return; }
          if (parts[1] === 'plans' && parts[3] === 'apply' && parts.length === 4) {
            if (body.accepted !== true) throw new ApiError(400, 'CONFIRM_REQUIRED', 'Cần tích xác nhận áp dụng kế hoạch.');
            send(200, await operations.apply(parts[2], body.digest, actor)); return;
          }
          if (parts[1] === 'undo' && parts.length === 3) { send(200, await operations.undo(parts[2], actor, body.reason)); return; }
          if (parts[1] === 'backups' && parts.length === 2) { send(200, await operations.backup(body.stores, actor)); return; }
          if (parts[1] === 'backups' && parts[2] === 'import' && parts.length === 3) { send(200, await operations.importBackup(body.backup, actor)); return; }
          if (parts[1] === 'restore' && parts.length === 2) { send(200, await operations.restore(body, actor)); return; }
          if (parts[1] === 'copy' && parts[2] === 'preview' && parts.length === 3) { send(200, await operations.previewCopy(body)); return; }
          if (parts[1] === 'jobs' && parts.length === 2) {
            if(body.accepted!==true)throw new ApiError(400,'CONFIRM_REQUIRED','Cần tích xác nhận sao chép.');
            if (typeof body.previewDigest !== 'string' || !/^[a-f0-9]{64}$/.test(body.previewDigest)) throw new ApiError(400, 'COPY_PREVIEW_REQUIRED', 'Cần xem trước danh mục và gửi mã đối chiếu mới.');
            send(200, await operations.createCopyJob(body, actor)); return;
          }
          if (parts[1] === 'jobs' && parts[3] === 'step' && parts.length === 4) { send(200, await operations.stepCopy(parts[2], body.cursor, actor)); return; }
          if (parts[1] === 'jobs' && parts[3] === 'rollback' && parts.length === 4) { if(body.accepted!==true)throw new ApiError(400,'CONFIRM_REQUIRED','Cần tích xác nhận hoàn tác.');send(200, await operations.rollbackCopy(parts[2], actor, body.reason, body.index)); return; }
        }
        throw new ApiError(405, 'ADMIN_ROUTE', 'Không có thao tác quản trị này.');
      }
      if (request.method === 'GET' && parts[0] === 'stores' && parts.length >= 3) {
        const store = assertStore(parts[1]);
        if (parts[2] === 'overview' && parts.length === 3) { send(200, writable ? await operations.overview(store, actor) : await adapter.overview(store)); return; }
        const collection = assertCollection(parts[2]);
        if (parts.length === 3) {
          const result = await adapter.list(store, collection, pageOptions(url.searchParams));
          send(200, { ...result, inspection: inspectRows(collection, result.rows) }); return;
        }
        if (parts.length === 4) { const row = await adapter.detail(store, collection, assertId(parts[3])); send(200, { ...row, inspection: inspectRows(collection, [row]) }); return; }
      }
      if (request.method === 'POST' && url.pathname === '/api/copy/preview') {
        if (request.headers.origin !== origin) throw new ApiError(403, 'ORIGIN_REQUIRED', 'Thiếu nguồn yêu cầu.');
        const body = await jsonBody(request);
        assertStore(body.source); assertStore(body.target);
        if (body.source === body.target) throw new ApiError(400, 'SAME_STORE', 'Chọn hai cửa hàng khác nhau.');
        if (!Array.isArray(body.ids) || !body.ids.length || body.ids.length > 100 || new Set(body.ids).size !== body.ids.length) throw new ApiError(400, 'INVALID_SELECTION', 'Chọn từ 1 đến 100 sản phẩm khác nhau.');
        body.ids.forEach(assertId);
        if (!Array.isArray(body.fields) || !body.fields.length || body.fields.some(field => !COPY_FIELDS.includes(field))) throw new ApiError(400, 'INVALID_FIELDS', 'Trường sao chép không được phép.');
        if (body.strategy !== undefined && !['skip', 'update'].includes(body.strategy)) throw new ApiError(400, 'INVALID_STRATEGY', 'Cách xử lý SKU không được phép.');
        const inputs = await adapter.copyInputs(body.source, body.target, body.ids);
        send(200, planCatalogCopy({ ...body, ...inputs })); return;
      }
      // All writes go through the isolated command API above, never generic CRUD.
      throw new ApiError(405, 'READ_ONLY_PHASE', 'Bản thẩm định chỉ đọc và xem trước; chưa mở ghi/xóa dữ liệu.');
    } catch (error) {
      if (error instanceof URIError) send(400, { code: 'INVALID_PATH', message: 'Đường dẫn không hợp lệ.' });
      else send(error instanceof ApiError ? error.status : 500, { code: error instanceof ApiError ? error.code : 'READ_FAILED', message: error instanceof ApiError ? error.message : 'Không hoàn tất yêu cầu. Kiểm tra nhật ký operation trước khi thử lại; không gửi lại bằng ID mới.' });
    }
  });
  server.requestTimeout = 15000;
  server.headersTimeout = 10000;
  return server;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const demo = process.argv.includes('--demo');
  const restEmulator = process.argv.includes('--emulator-rest');
  const emulator = process.argv.includes('--emulator') || restEmulator;
  const publicOrigin=process.env.SUPER_ADMIN_PUBLIC_ORIGIN??'';configuredOrigin(publicOrigin);if(process.env.SUPER_ADMIN_HOSTED==='1'&&(!publicOrigin||!/^AIza[0-9A-Za-z_-]{35}$/.test(process.env.SUPER_ADMIN_FIREBASE_API_KEY??'')))throw new Error('Hosted mode requires exact HTTPS origin and public Firebase Web API key.');if(publicOrigin&&(demo||emulator))throw new Error('Không công khai môi trường thử.');
  if (demo && emulator) throw new Error('Chỉ chọn --demo hoặc --emulator.');
  let adapter;
  if (demo) {
    const { demoAdapter, seedStores } = await import('./demo.mjs');
    const { LocalState } = await import('./state.mjs');
    const directory = fileURLToPath(new URL('./.state/', import.meta.url));
    mkdirSync(directory, { recursive: true });
    const lockPath = fileURLToPath(new URL('./.state/demo.lock', import.meta.url));
    let lock;
    try { lock = openSync(lockPath, 'wx', 0o600); } catch { throw new Error('DEMO state đang được dùng hoặc còn lock sau crash. Xác minh PID trong .state/demo.lock đã dừng trước khi xóa lock; không xóa demo.json.'); }
    writeFileSync(lock, String(process.pid)); closeSync(lock);
    process.once('exit', () => { try { unlinkSync(lockPath); } catch {} });
    for (const signal of ['SIGINT', 'SIGTERM']) process.once(signal, () => process.exit(0));
    const backend = new LocalState(seedStores(), { file: fileURLToPath(new URL('./.state/demo.json', import.meta.url)) });
    await backend.initialize(); adapter = demoAdapter({ backend });
    adapter.daily={directory:fileURLToPath(new URL('./.state/automatic_backups/',import.meta.url)),last:null};
    let backupRunning=false;
    const backupTick=async()=>{if(backupRunning)return;backupRunning=true;try{adapter.daily.last=await dailyBackup(backend.file,adapter.daily.directory);}catch{adapter.daily.last={status:'error'};}finally{backupRunning=false;}};
    void backupTick();setInterval(backupTick,15*60*1000).unref();
  } else if (emulator) { adapter = await (await import('./emulator.mjs')).emulatorAdapter(); if(restEmulator){ const {PrivilegedRestSandbox}=await import('./privileged-rest.mjs');const {demoAdapter}=await import('./demo.mjs');const backend=new PrivilegedRestSandbox({host:process.env.FIRESTORE_EMULATOR_HOST});const readWrite=demoAdapter({backend});adapter={...adapter,...readWrite,authenticate:adapter.authenticate,project:adapter.project,authBase:adapter.authBase,profileAdmin:adapter.profileAdmin};} }
  else { adapter = await (await import('./firestore.mjs')).liveAdapter(); }
  const port = Number(process.env.SUPER_ADMIN_PORT ?? (publicOrigin?process.env.PORT:undefined) ?? 8797);
  if (!Number.isInteger(port) || port < 1024 || port > 65535) throw new Error('SUPER_ADMIN_PORT must be 1024..65535.');
  createAdminServer({ adapter, demo, publicOrigin, apiKey: emulator ? `AIza${'0'.repeat(35)}` : process.env.SUPER_ADMIN_FIREBASE_API_KEY ?? '' }).listen(port, publicOrigin?'0.0.0.0':'127.0.0.1', () => console.log(`VLXD SUPER ADMIN ${demo ? '[DEMO WRITE - NO FIREBASE]' : emulator ? '[ISOLATED EMULATOR]' : '[READ ONLY]'} ${publicOrigin||`http://127.0.0.1:${port}`}`));
}
