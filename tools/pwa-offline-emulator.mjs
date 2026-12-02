import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {setTimeout as delay} from 'node:timers/promises';
import {demoAdapter, seedStores} from '../super_admin/super_admin/demo.mjs';
import {COLLECTIONS, STORES, inspectRows} from '../super_admin/super_admin/core.mjs';
import {createGateway} from '../super_admin/integration/gateway.mjs';
import {loadCalculator} from '../super_admin/integration/domain-js.mjs';
import {PrivilegedRestSandbox} from '../super_admin/super_admin/privileged-rest.mjs';
import {systemAuthenticator} from '../super_admin/super_admin/firestore.mjs';

// Run against a fresh, loopback-only demo-vlxd-tests emulator and the PWA
// built by build-web-offline.ps1 -Emulator, served on loopback port 7374.
const origin = 'http://127.0.0.1:7374';
const firestore = 'http://127.0.0.1:8080';
const auth = 'http://127.0.0.1:9099';
const project = 'demo-vlxd-tests';
const docs = `${firestore}/v1/projects/${project}/databases/(default)/documents`;
const email = `pwa-${Date.now()}@example.test`;
const password = 'Emulator-only-12345';
const reverse = process.argv.includes('--reverse');
const operationsOnly = reverse || process.argv.includes('--operations');
const fixtures = seedStores();
const profile = {role:'owner', active:true, displayName:'Chủ cửa hàng thử', mustChangePassword:false};
const productId = 'DEMO-GACH-1';
const debtId = 'DEMO-DH-1';
const customerName = 'KHÁCH HÀNG DEMO';
const vendorName = 'Đá Minh Tâm';
const [bayHai, haiSoc] = [fixtures['bay-hai'].data, fixtures['hai-soc'].data];
haiSoc.orders = structuredClone(bayHai.orders);
haiSoc.customers = structuredClone(bayHai.customers);
haiSoc.requests = structuredClone(bayHai.requests);
bayHai.products.length = 1;
for (const [store, {data}] of Object.entries(fixtures)) {
  Object.assign(data.products[0], {secondaryUnit:'', ratio:0, supplier:vendorName});
  const vendor = `QA-VENDOR-${store}`;
  data.businessEntries.push({id:vendor, ref:vendor, kind:'supplierProfile',
    label:vendorName, amount:0, method:'none', note:'', date:'2026-11-24',
    actor:'DEMO', at:'2026-11-24T00:00:00Z',
    details:{code:'NCC-001', contact:'', phone:'', address:'', active:true}});
}

function encode(value) {
  if (Array.isArray(value)) return {arrayValue:{values:value.map(encode)}};
  if (value && typeof value === 'object') return {mapValue:{fields:fields(value)}};
  if (typeof value === 'boolean') return {booleanValue:value};
  if (typeof value === 'number' && Number.isSafeInteger(value)) return {integerValue:String(value)};
  assert.equal(typeof value, 'string');
  return {stringValue:value};
}
const fields = value => Object.fromEntries(Object.entries(value).map(([key, val]) => [key, encode(val)]));
function decode(value) {
  if (value.mapValue) return readFields(value.mapValue.fields);
  if (value.arrayValue) return (value.arrayValue.values ?? []).map(decode);
  if ('integerValue' in value) return Number(value.integerValue);
  return Object.values(value)[0];
}
const readFields = (value = {}) => Object.fromEntries(Object.entries(value).map(([key, val]) => [key, decode(val)]));
async function json(url, {method = 'GET', body, status = 200} = {}) {
  const res = await fetch(url, {method, signal:AbortSignal.timeout(10000),
    headers:{'Authorization':'Bearer owner', 'Content-Type':'application/json'},
    body:body === undefined ? undefined : JSON.stringify(body)});
  assert.equal(res.status, status, `${method} ${new URL(url).pathname}: ${res.status} ${res.statusText}`);
  return res.json();
}
const write = (path, value) => json(`${docs}/${path}`, {method:'PATCH', body:{fields:fields(value)}});
const read = async path => readFields((await json(`${docs}/${path}`)).fields);
const rows = async path => (await json(`${docs}/${path}`)).documents?.map(doc => readFields(doc.fields).value) ?? [];
async function snapshot(store) {
  const prefix = `stores/${store}`;
  const [meta, product, orders, requests, audit, stockMoves, businessEntries, deliveries, payroll] = await Promise.all([
    read(`${prefix}/meta/state`), read(`${prefix}/products/${productId}`),
    ...['orders','requests','audit','stockMoves','businessEntries','deliveries','payroll'].map(name => rows(`${prefix}/${name}`)),
  ]);
  return {meta, product:product.value, orders, requests, audit, stockMoves, businessEntries, deliveries, payroll};
}

async function editInAdmin(browser, store, before, identity) {
  const adminOrigin = 'http://127.0.0.1:7375';
  const adminProject = 'demo-vlxd-superadmin';
  // Both apps must see the same documents. Keep the sandbox project checks
  // intact and translate only emulator resource names at the test boundary.
  const backend = new PrivilegedRestSandbox({
    host: new URL(firestore).host,
    fetcher: async (url, options) => {
      assert(url.startsWith(`${firestore}/v1/projects/${adminProject}/`));
      const response = await fetch(url.replace(`projects/${adminProject}/`, `projects/${project}/`), {
        ...options,
        body: options.body?.replaceAll(`projects/${adminProject}/`, `projects/${project}/`),
      });
      const body = await response.text();
      return new Response(body.replaceAll(`projects/${project}/`, `projects/${adminProject}/`), {status:response.status});
    },
  });
  const gateway = createGateway({
    backend, calculate:await loadCalculator(), origin:adminOrigin,
    authBase:`${adminOrigin}/identitytoolkit.googleapis.com`, apiKey:'emulator-only-api-key',
    authenticate:identity.authenticate,
  });
  const [trip] = before.deliveries, [payroll] = before.payroll;
  const quote = before.businessEntries.find(row => row.kind === 'quote');
  const quoteData = JSON.parse(quote.note);
  const driver = `${trip.driver} (đã sửa)`;
  const context = await browser.newContext({serviceWorkers:'block'});
  const page = await context.newPage();
  page.setDefaultTimeout(12000);
  const button = name => page.getByRole('button',{name,exact:typeof name==='string'});
  const navigate = section => page.locator(`#nav [data-page="${section}"]`).click();
  await context.route('**/*', async route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin !== adminOrigin) return route.abort();
    if (request.method() === 'POST' && url.pathname === '/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword') {
      const response = await fetch(`${auth}${url.pathname}${url.search}`, {
        method:'POST',headers:{'content-type':'application/json'},body:request.postData(),
      });
      return route.fulfill({status:response.status,json:await response.json()});
    }
    if (url.pathname.startsWith('/api/')) {
      const response = await gateway(new Request(url,{
        method:request.method(), headers:await request.allHeaders(), body:request.postData(),
      }));
      const payload = await response.text();
      if (!response.ok) console.error(`${store} ${url.pathname}: ${payload}`);
      return route.fulfill({status:response.status,headers:Object.fromEntries(response.headers),body:payload});
    }
    const file = url.pathname === '/' ? 'index.html' : url.pathname.slice(1);
    if (request.method() !== 'GET' || !/^[a-z0-9-]+\.(?:html|js|css|webmanifest|png)$/.test(file)) return route.abort();
    return route.fulfill({path:fileURLToPath(new URL(`../super_admin/integration/public/${file}`,import.meta.url))});
  });
  const save = async () => {
    await page.getByLabel('Lý do điều chỉnh (bắt buộc)',{exact:true}).fill('Đối chiếu dữ liệu mẫu Emulator');
    await button('Xem trước thay đổi').click();
    await page.getByRole('checkbox',{name:'Tôi đã kiểm tra thay đổi.',exact:true}).check();
    const applied = page.waitForResponse(res => /\/api\/admin\/plans\/[^/]+\/apply$/.test(new URL(res.url()).pathname));
    await button(/^Xác nhận lưu · /).click();
    assert.equal((await applied).status(),200);
    await page.getByRole('dialog').waitFor({state:'hidden'});
  };
  try {
    await page.goto(adminOrigin);
    await page.locator('#email').fill(identity.email);
    await page.locator('#password').fill(password);
    const session = page.waitForResponse(res => res.url() === `${adminOrigin}/api/session`);
    await button('Đăng nhập').click();
    assert.equal((await (await session).json()).uid, identity.uid);
    await page.locator('#login').waitFor({state:'hidden'});
    await page.locator('#store').selectOption(store);
    await navigate('deliveries');
    await page.getByRole('row').filter({hasText:trip.driver}).getByRole('button',{name:'Chi tiết'}).click();
    await button('Chỉnh sửa thông tin').click();
    await page.getByLabel('Tài xế',{exact:true}).fill(driver);
    await page.getByLabel('Chi phí giao hàng (đ)',{exact:true}).fill('45000');
    await save();
    await navigate('payroll');
    await page.getByRole('row').filter({hasText:payroll.name}).getByRole('button',{name:'Chi tiết'}).click();
    await button('Chỉnh sửa thông tin').click();
    await page.getByLabel('Lương (đ)',{exact:true}).fill('1800000');
    await save();
    await navigate('quotes');
    const quoteTotal = new Intl.NumberFormat('vi-VN').format(quote.amount)+' đ';
    await page.getByRole('row').filter({hasText:quoteTotal}).getByRole('button',{name:'Mở báo giá'}).click();
    await button('Sửa báo giá').click();
    await page.getByLabel('Phí giao (đ)',{exact:true}).fill('30000');
    await save();
  } catch (error) {
    console.error(`${store} Super Admin: ${error}\n${(await page.locator('body').ariaSnapshot()).slice(-5300)}`);
    throw error;
  } finally {
    await context.close();
  }
  const after = await snapshot(store);
  assert.equal(after.meta.revision,before.meta.revision+3);
  assert.equal(after.meta.updatedBy,identity.uid);
  assert.deepEqual(after.deliveries, [{...trip,driver,cost:45000}]);
  assert.deepEqual(after.payroll, [{...payroll,salary:1800000}]);
  assert.deepEqual(after.businessEntries.find(row => row.id === quote.id), quote);
  const revisions = after.businessEntries.filter(row => row.kind === 'quoteRevision' && row.ref === quote.id);
  assert.equal(revisions.length,1);
  const [revised] = revisions;
  assert.equal(revised.amount, quote.amount + 5000);
  assert.deepEqual(JSON.parse(revised.note), {...quoteData,shipping:30000});
  for (const field of ['orders','product','stockMoves','requests']) assert.deepEqual(after[field], before[field]);
  return {driver, quoteLabel:quote.label, quoteTotal:new Intl.NumberFormat('vi-VN').format(revised.amount)};
}

async function checkAdmin(browser, store, expected) {
  const adminOrigin = 'http://127.0.0.1:7375';
  const context = await browser.newContext({serviceWorkers:'block'});
  const page = await context.newPage();
  page.setDefaultTimeout(12000);
  // Serve the real UI with read-only test routes backed by the same emulator
  // project the PWA writes to. Production Auth and write APIs are out of scope.
  const adapter = demoAdapter({backend:{async snapshots(stores) {
    return Object.fromEntries(await Promise.all(stores.map(async (id) => {
      const {meta, product, ...data} = await snapshot(id);
      const customers = await rows(`stores/${id}/customers`);
      return [id, {meta, data:{...data, products:[product], customers}}];
    })));
  }}});
  await context.route('**/*', async route => {
    const url = new URL(route.request().url());
    if(url.origin!==adminOrigin||route.request().method()!=='GET')return route.abort();
    if(url.pathname==='/api/config')return route.fulfill({json:{demo:true,readOnly:true,stores:STORES,collections:COLLECTIONS,commands:{}}});
    if(url.pathname==='/api/session')return route.fulfill({json:{uid:'fixture',readOnly:true}});
    const path=/^\/api\/stores\/(bay-hai|hai-soc)\/([a-zA-Z]+)(?:\/([^/]+))?$/.exec(url.pathname);
    if(path){
      const [,id,collection,key]=path;
      if(collection==='overview')return route.fulfill({json:await adapter.overview(id)});
      if(key){const row=await adapter.detail(id,collection,decodeURIComponent(key));return route.fulfill({json:{...row,inspection:inspectRows(collection,[row])}});}
      const result=await adapter.list(id,collection,{limit:Number(url.searchParams.get('limit')??25),after:url.searchParams.get('after')});
      return route.fulfill({json:{...result,inspection:inspectRows(collection,result.rows)}});
    }
    const file=url.pathname==='/'?'index.html':url.pathname.slice(1);
    if(!/^[a-z0-9-]+\.(?:html|js|css|webmanifest|png)$/.test(file))return route.abort();
    return route.fulfill({path:fileURLToPath(new URL(`../super_admin/integration/public/${file}`,import.meta.url))});
  });
  const button = name => page.getByRole('button',{name,exact:true});
  try {
    await page.goto(adminOrigin);
    await button('Mở dữ liệu DEMO cục bộ').click();
    await page.locator('#store').selectOption(store);
    if(operationsOnly){
      const [trip]=expected.deliveries, [salary]=expected.payroll;
      await page.locator('#nav [data-page="deliveries"]').click();
      const tripRow=page.getByRole('row').filter({hasText:trip.driver});
      for(const value of ['Đã xong','50.000 đ','35.000 đ']) await tripRow.getByRole('cell',{name:value,exact:true}).waitFor();
      await tripRow.getByRole('button',{name:'Chi tiết'}).click();
      await page.getByText('Hoàn tất lúc',{exact:true}).waitFor();
      await button('Mở hóa đơn của chuyến').click();
      await button('Mở hồ sơ khách hàng').waitFor();
      await page.keyboard.press('Escape');
      await page.keyboard.press('Escape');
      await page.locator('#nav [data-page="payroll"]').click();
      const salaryRow=page.getByRole('row').filter({hasText:salary.name});
      for(const value of [salary.period,'1.500.000 đ','400.000 đ','1.100.000 đ']) await salaryRow.getByRole('cell',{name:value,exact:true}).waitFor();
      await page.locator('#nav [data-page="quotes"]').click();
      const quote=expected.businessEntries.find(row=>row.kind==='quote');
      const display=new Intl.NumberFormat('vi-VN').format(quote.amount)+' đ';
      await page.getByRole('row').filter({hasText:display}).getByRole('button',{name:'Mở báo giá'}).click();
      await page.getByRole('dialog').getByText(`Tổng báo giá · ${display}`,{exact:true}).waitFor();
      await page.getByRole('dialog').getByRole('cell',{name:expected.product.name,exact:true}).waitFor();
      await page.getByRole('dialog').getByText('Phí giao · 25.000 đ',{exact:true}).waitFor();
      console.log(`${store}: Super Admin khớp chuyến giao, hóa đơn gốc, kỳ lương, ứng lương và báo giá`);
      return;
    }
    await button('Nhập xuất kho').click();
    const receiptRow = page.getByRole('row').filter({hasText:vendorName});
    await receiptRow.getByRole('cell',{name:'3',exact:true}).waitFor();
    await button('Nhà cung cấp').click();
    await page.getByText('0 phiếu có ghi công nợ · 1 phiếu chỉ ghi kho', {exact:true}).waitFor();
    await button('Hóa đơn và giao dịch').click();
    const debt = page.getByRole('row').filter({hasText:customerName});
    await debt.getByRole('cell',{name:'191.000 đ',exact:true}).waitFor();
    await debt.getByRole('cell',{name:'147.000 đ',exact:true}).waitFor();
    assert.equal(expected.orders.length, 2);
    await debt.getByRole('button',{name:'Chi tiết'}).click();
    await button('Mở hồ sơ khách hàng').click();
    await button('Xem hóa đơn của khách').click();
    await page.getByRole('heading', {name:'Hóa đơn của khách',exact:true}).waitFor();
    await page.getByRole('dialog').getByRole('button',{name:/338\.000 đ/}).waitFor();
    console.log(`${store}: Super Admin đọc cùng phiếu nhập, nhà cung cấp, số thu ròng và công nợ từ Emulator`);
  } catch(error) {
    console.error((await page.locator('body').ariaSnapshot()).slice(-5000));
    throw error;
  } finally { await context.close(); }
}

const bundle = await (await fetch(`${origin}/main.dart.js`)).text();
assert(bundle.includes(project) && bundle.includes('emulator-only-api-key'), 'Use the PWA build for Firebase Emulator.');
assert(bundle.includes('receive-stock-ncc.v1'), 'Rebuild the PWA with linked receipt support.');
for (const store of Object.keys(fixtures)) {
  await json(`${docs}/stores/${store}/meta/state`, {status:404});
}
const {localId} = await json(`${auth}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=emulator-only-api-key`, {
  method:'POST', body:{email,password,returnSecureToken:true},
});
await write(`users/${localId}`, profile);
await write(`stores/hai-soc/members/${localId}`, profile);
for (const [store,{meta,data}] of Object.entries(fixtures)) {
  const prefix = `stores/${store}`;
  await write(`${prefix}/meta/state`, {revision:meta.revision});
  for (const [collection, records] of Object.entries(data)) {
    if (!Array.isArray(records)) continue;
    for (const value of records) await write(`${prefix}/${collection}/${value.id}`, {value,revision:1});
  }
}

const require = createRequire(import.meta.url);
let adminIdentity;
let adminApp;
if (reverse) {
  const adminEmail = `super-admin-${Date.now()}@example.test`;
  const {localId:uid} = await json(`${auth}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=emulator-only-api-key`, {
    method:'POST', body:{email:adminEmail,password,returnSecureToken:true},
  });
  process.env.FIREBASE_AUTH_EMULATOR_HOST = new URL(auth).host;
  const adminRequire = createRequire(new URL('./vlxd_backup_safe/package.json',import.meta.url));
  const firebaseAdmin = adminRequire('firebase-admin');
  adminApp = firebaseAdmin.initializeApp({projectId:project,credential:{
    getAccessToken:async () => ({access_token:'owner',expires_in:3600}),
  }},'pwa-emulator-admin');
  adminIdentity = {uid,email:adminEmail,authenticate:systemAuthenticator(firebaseAdmin.auth(adminApp),new Set([uid]))};
}
const {chromium} = require(process.env.VLXD_PLAYWRIGHT_PATH || join(process.env.USERPROFILE,
  '.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright'));
const browser = await chromium.launch({channel:'msedge', args:['--disable-background-networking']});
try {
  for (const [store, name, other] of [['bay-hai','Bảy Hải','hai-soc'], ['hai-soc','Hai Sóc','bay-hai']]) {
    const before = await snapshot(store);
    const otherBefore = await snapshot(other);
    const context = await browser.newContext({viewport:{width:1440,height:1040}});
    const page = await context.newPage();
    page.setDefaultTimeout(13000);
    await context.route('**/*', route => {
      const url = new URL(route.request().url());
      return [origin, firestore, auth].includes(url.origin) ||
        (url.origin === 'https://www.gstatic.com' && url.pathname.startsWith('/firebasejs/'))
        ? route.continue() : route.abort();
    });
    const button = label => page.getByRole('button', {name:label, exact:typeof label === 'string'}).last();
    const text = label => page.getByText(label, {exact:typeof label === 'string'}).last();
    const input = label => page.getByRole('textbox', {name:label, exact:typeof label === 'string'}).last();
    const enter = async (label, value) => {
      await input(label).click();
      await delay(100); // Flutter transfers focus from its semantics node to the editor.
      await page.keyboard.press('Control+a');
      await page.keyboard.insertText(value);
      await delay(100);
    };
    try {
      await page.goto(origin, {waitUntil:'load'});
      await page.locator('flt-semantics-placeholder').dispatchEvent('click');
      await button(`Cửa hàng ${name}`).click();
      await enter('Tài khoản / SĐT / Email', email);
      await enter('Mật khẩu', password);
      await button('Đăng nhập').click();
      await button('Bán hàng').click();
      await button('Sổ kinh doanh').waitFor();
      const product = page.getByRole('group', {
        name: new RegExp(before.product.name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')),
      }).last();
      await product.waitFor();
      await page.waitForFunction(() => Boolean(navigator.serviceWorker.controller));
      assert(await page.evaluate(async () => Boolean(await caches.match('main.dart.js'))));
      console.log(`${name}: PWA đã tải, có cache và phiên Emulator`);

      if(operationsOnly){
        // Each form writes through the signed-in PWA and active Emulator Rules.
        const driver=`Tài xế mẫu ${name}`, staff=`Nhân viên mẫu ${name}`;
        await button('Giao hàng').click();
        await button('Tạo chuyến').click();
        await enter('Tài xế',driver);
        await enter('Địa chỉ giao','Kho mẫu Gò Dầu');
        await enter('Phí thu khách đã chốt trên đơn (đ)','50000');
        await enter('Chi phí trả tài xế (đ)','35000');
        await button('Lưu chuyến').click();
        await button('Xác nhận đã xong').click();
        await button('Xác nhận').click();
        await button('Xác nhận đã xong').waitFor({state:'hidden'});

        await button('Công nợ').click();
        await page.getByRole('checkbox',{name:'Nhân viên',exact:true}).click();
        await button('Tạo kỳ lương').click();
        await enter('Tên nhân viên',staff);
        await enter('Lương kỳ này (đ)','1500000');
        await enter('Đã ứng / đã trả (đ)','400000');
        await button('Lưu kỳ lương').click();
        await page.getByRole('row').filter({hasText:staff}).waitFor();

        await button('Bán hàng').click();
        await product.click();
        await button('Thêm vào giỏ hàng').click();
        await enter('Phí giao hàng (đ)','25000');
        await button(/Lập báo giá từ giỏ|Lưu hoặc xuất giá tham khảo/).click();
        await page.getByRole('menuitem',{name:'Lưu báo giá',exact:true}).click();
        let after;
        for (let attempt=0; attempt<30; attempt++) {
          after=await snapshot(store);
          if(after.businessEntries.some(row=>row.kind==='quote'))break;
          await delay(300);
        }
        assert.equal(after.deliveries.length,1);
        const [trip]=after.deliveries;
        assert.equal(trip.orderId,debtId);
        assert.equal(trip.driver,driver);
        assert.equal(trip.status,'Đã xong');
        assert(Number.isFinite(Date.parse(trip.finishedAt)));
        assert.equal(trip.finishedBy,localId);
        assert.equal(trip.cost,35000);
        assert.equal(trip.fee,50000);
        assert.equal(after.payroll.length,1);
        assert.equal(after.payroll[0].name,staff);
        assert.equal(after.payroll[0].salary-after.payroll[0].advance,1100000);
        const quotes=after.businessEntries.filter(row=>row.kind==='quote');
        assert.equal(quotes.length,1);
        assert.equal(quotes[0].amount,before.product.price+25000);
        const document=JSON.parse(quotes[0].note);
        assert.equal(document.lines[0].name,before.product.name);
        assert.equal(document.lines[0].area,10000);
        assert.equal(document.shipping,25000);
        await button('Báo giá đã lưu').click();
        assert.match(await page.locator('body').ariaSnapshot(),new RegExp(quotes[0].label));
        assert.deepEqual(after.orders,before.orders);
        assert.deepEqual(after.product,before.product);
        assert.deepEqual(await snapshot(other),otherBefore);
        console.log(`${store}: PWA đã lưu 1 chuyến và xác nhận hoàn tất, 1 kỳ lương, 1 báo giá, đúng dữ liệu Firestore`);
        if (!reverse) await checkAdmin(browser,store,after);
        if (reverse) {
          await button('Quay lại').click();
          const updated = await editInAdmin(browser,store,after,adminIdentity);
          assert.deepEqual(await snapshot(other),otherBefore);
          await button('Giao hàng').click();
          await text(/Tài xế:.*đã sửa.*Chi tài xế: 45\.000/s).waitFor();
          assert((await page.locator('body').ariaSnapshot()).includes(updated.driver));
          await button('Công nợ').click();
          await page.getByRole('checkbox',{name:'Nhân viên',exact:true}).click();
          const row = page.getByRole('row').filter({hasText:staff});
          await row.getByRole('cell',{name:'1.400.000 đ',exact:true}).waitFor();
          assert.match(await row.ariaSnapshot(), /1\.800\.000/);
          await button('Bán hàng').click();
          await button('Báo giá đã lưu').click();
          await page.getByRole('group',{name:new RegExp(`${updated.quoteLabel}.*${updated.quoteTotal.replaceAll('.', '\\.')}`)}).waitFor();
          console.log(`${store}: Super Admin cập nhật 3 chứng từ; PWA mở các mục và thấy giá trị mới trong cùng phiên`);
        }
        continue;
      }

      await context.setOffline(true);
      assert.equal(await page.evaluate(() => navigator.onLine), false);
      assert.equal(await page.evaluate(async url => {
        try { await fetch(url, {mode:'no-cors',cache:'no-store'}); return true; }
        catch { return false; }
      }, `${firestore}/?pwa-offline-probe`), false);

      await product.click();
      await button('Thêm vào giỏ hàng').click();
      await button('Lưu đơn offline').click();
      await text('Lưu đơn offline trên máy?').waitFor();
      await button('Xác nhận').click();
      await text('Đã lưu đơn offline').waitFor();
      await button('Đóng').click();
      console.log(`${name}: đã xếp đơn bán vào Outbox`);

      await button('Kho').click();
      await button('Nhập hàng').click();
      const clearSupplier=button('Bỏ chọn nhà cung cấp');
      if(await clearSupplier.isVisible())await clearSupplier.click();
      await page.getByRole('checkbox',{name:'Theo tên NCC',exact:true}).click();
      await enter('Nhập tên nhà cung cấp', 'tam minh');
      await button(/Đá Minh Tâm.*NCC-001/).click();
      await button(/^Hình thức thanh toán/).click();
      await page.getByRole('menuitem', {name:'Nhập tồn cũ / chỉ ghi kho', exact:true}).click();
      await enter(/^Giá nhập/, '70000');
      await enter(/^Số lượng \(/, '3');
      await text(/Tổng tiền nhập: 210\.000 đ/).waitFor();
      await button('Nhập hàng').click();
      await text('Nhập hàng theo lô').waitFor({state:'hidden'});
      console.log(`${name}: đã xếp phiếu nhập vào Outbox`);

      await button('Công nợ').click();
      await page.getByRole('cell', {name:new RegExp(customerName)}).click();
      await button('Ghi nhận trả tiền').click();
      await enter('Số tiền khách trả (đ)', '47000');
      await button('Xác nhận đã thu').click();
      await text(`Thu tiền ${debtId}`).waitFor({state:'hidden'});
      assert.deepEqual(await snapshot(store), before, 'Offline must not write to Firestore');
      console.log(`${name}: đã xếp khoản thu vào Outbox, Firestore vẫn giữ nguyên`);

      await context.setOffline(false);
      await page.waitForFunction(() => navigator.onLine);
      const timeout = Date.now() + 95000;
      let after;
      do {
        after = await snapshot(store);
        if (after.meta.revision >= before.meta.revision + 3) break;
        await delay(500);
      } while (Date.now() < timeout);
      assert.equal(after.meta.revision, before.meta.revision + 3);
      const sales = after.orders.filter(row => row.id !== debtId);
      assert.equal(sales.length, 1);
      const [sale] = sales;
      assert(sale.requestId);
      assert.equal(sale.lines[0].area, 10000);
      assert.equal(sale.total, before.product.price);
      assert.equal(after.requests.filter(row => row.id === sale.requestId && row.orderId === sale.id).length, 1);
      assert.equal(after.requests.length, before.requests.length + 1);
      const receipts = after.stockMoves.filter(row => row.type === 'Nhập kho');
      assert.equal(receipts.length, 1);
      assert.equal(receipts[0].cost, 70000);
      assert.equal(receipts[0].area, 30000);
      assert.equal(receipts[0].supplierId, `QA-VENDOR-${store}`);
      assert.equal(receipts[0].supplierName, vendorName);
      assert.deepEqual(after.businessEntries, before.businessEntries);
      const stock = ({lots}) => lots.reduce((total, lot) => total + lot.area, 0);
      assert.equal(stock(after.product), stock(before.product) + 30000 - sale.lines[0].area);
      const debt = after.orders.find(row => row.id === debtId);
      assert.deepEqual(debt.payments.map(row => row.amount), [100000, 47000]);
      assert.equal(debt.total - debt.payments.reduce((total, row) => total + row.amount, 0), 191000);
      const markers = after.audit.filter(row => row.id.startsWith('offline-'));
      for (const operation of ['receive-stock-ncc.v1','collect-payment.v1']) {
        assert.equal(markers.filter(row => row.operationType === operation).length, 1);
      }
      // Reconnect once more and allow another full automatic sync tick.
      await context.setOffline(true);
      await context.setOffline(false);
      await delay(12000);
      assert.deepEqual(await snapshot(store), after);
      assert.deepEqual(await snapshot(other), otherBefore);
      console.log(`${name}: 1 đơn, 1 phiếu nhập, 1 khoản thu; kết nối lại lần hai không ghi trùng`);
      await checkAdmin(browser, store, after);
    } catch (error) {
      console.error(`${name}: ${String(error)}\n${(await page.locator('body').ariaSnapshot()).slice(-7000)}`);
      throw error;
    } finally {
      await context.close();
    }
  }
} finally {
  await browser.close();
  await adminApp?.delete();
}
