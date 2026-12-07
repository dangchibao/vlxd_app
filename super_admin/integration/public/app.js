import {recordDisplayCode} from './quote-files.js';
import {workflowUI} from './workflow-ui.js';
import { adminUI } from './admin-ui.js';
import { entityNames, rowTitle, detailsFor, matchesRow, scanRows, compareCatalog, isRetired, makeCsv, bulkCommands, selectionCommands, formatValue, plainText, invoicePaymentDisplay, stockMoveDisplay, ordersForCustomer, payrollBalance } from './friendly-ui.js';
import { scaledQuantity } from './form-ui.js';
const $ = id => document.getElementById(id);
const state = { config: null, token: '', accessKey: '', page: 'overview', store: 'all', rows: [], next: null, cursors: [], cursor: null, request: 0 };
const labels = { overview: 'Tổng quan hệ thống', products: 'Hàng hóa và đơn vị', inventory: 'Kho và lô hàng', orders: 'Hóa đơn và giao dịch', payments: 'Khoản thu theo đơn', stockMoves: 'Nhập xuất kho', customers: 'Khách hàng', suppliers:'Nhà cung cấp', deliveries: 'Giao hàng', accounts: 'Tài khoản cửa hàng', payroll: 'Lương và ứng lương', copy: 'Sao chép danh mục', inspector: 'Tra cứu dữ liệu kỹ thuật', doctor: 'Kiểm tra dữ liệu', audit: 'Lịch sử nghiệp vụ', backup: 'Sao lưu và khôi phục', sync: 'Thiết bị và đồng bộ', search:'Tìm kiếm toàn hệ thống', trash:'Hàng đã ẩn / xóa', compare:'So sánh hai cửa hàng',transfer:'Chuyển hàng giữa cửa hàng',importPage:'Nhập danh mục Excel',reports:'Báo cáo bán hàng',quotes:'Báo giá' };

const navIcons={overview:'M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z',products:'M12 3 3 7.5v9L12 21l9-4.5v-9L12 3z M3 7.5l9 4.5 9-4.5 M12 12v9',inventory:'M3 10 12 3l9 7v11H3z M7 21v-8h10v8 M7 17h10',orders:'M6 3h12v18l-3-2-3 2-3-2-3 2z M9 8h6 M9 12h6 M9 16h4',payments:'M3 6h18v13H3z M3 9h18 M15 14h3',stockMoves:'M3 7h16 M15 3l4 4-4 4 M21 17H5 M9 13l-4 4 4 4',customers:'M16 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2 M10 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8z M20 21v-2a4 4 0 0 0-3-4',deliveries:'M3 5h12v12H3z M15 9h4l3 4v4h-7 M7 20a2 2 0 1 0 0-4 2 2 0 0 0 0 4z M18 20a2 2 0 1 0 0-4 2 2 0 0 0 0 4z',accounts:'M12 22s8-4 8-11V5l-8-3-8 3v6c0 7 8 11 8 11z M9 12l2 2 4-5',payroll:'M4 5h16v15H4z M8 9h8 M8 13h5 M8 17h8',copy:'M9 9h12v12H9z M15 5V3H3v12h2',inspector:'M8 5 2 12l6 7 M16 5l6 7-6 7 M14 4l-4 16',doctor:'M4 4h16v16H4z M8 12h8 M12 8v8',audit:'M12 3a9 9 0 1 0 9 9 M12 7v5l4 2 M17 3h4v4',backup:'M4 6a8 3 0 1 0 16 0 8 3 0 1 0-16 0 M4 6v12a8 3 0 0 0 16 0V6 M4 12a8 3 0 0 0 16 0',sync:'M20 7a9 9 0 0 0-16 4 M20 3v4h-4 M4 17a9 9 0 0 0 16-4 M4 21v-4h4',commands:'M5 19 19 5 M5 5l4 4 M15 15l4 4 M3 21l3-1 M21 3l-1 3',jobs:'M4 4h16v16H4z M8 8h8 M8 12h8 M8 16h5',journal:'M4 3h16v18H4z M8 7h8 M8 12h8 M8 17h5'};
function navIcon(page){const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');svg.setAttribute('viewBox','0 0 24 24');svg.setAttribute('aria-hidden','true');svg.classList.add('nav-icon');const path=document.createElementNS(svg.namespaceURI,'path');path.setAttribute('d',navIcons[page]??(page === 'quotes' ? navIcons.orders : navIcons.overview));path.setAttribute('fill','none');path.setAttribute('stroke','currentColor');path.setAttribute('stroke-width','1.65');path.setAttribute('stroke-linecap','round');path.setAttribute('stroke-linejoin','round');svg.append(path);return svg;}
const storeLabel=store=>state.config.stores[store]??store;
const fieldLabels = { code: 'Mã hàng', name: 'Tên hàng', size: 'Quy cách', images: 'Ảnh', unit: 'Đơn vị chính', secondaryUnit: 'Đơn vị phụ', ratio: 'Quy đổi', price: 'Giá bán', supplier: 'Nhà cung cấp', minimum: 'Ngưỡng tồn', note: 'Ghi chú' };
const integer = value => Number.isSafeInteger(value) ? new Intl.NumberFormat('vi-VN').format(value) : 'Chưa xác định';
const money = value => Number.isSafeInteger(value) ? `${integer(value)} đ` : 'Chưa xác định';
function node(tag, text, className) { const element = document.createElement(tag); if (text !== undefined) element.textContent = String(text); if (className) element.className = className; return element; }
function button(text, action) { const element = node('button', text); element.type = 'button'; element.addEventListener('click', () => run(action)); const icons={'Sửa':'M4 16l12-12 4 4L8 20H4z','Chỉnh sửa':'M4 16l12-12 4 4L8 20H4z','Sao chép':'M9 9h12v12H9z M15 5V3H3v12h2','Xóa':'M4 7h16 M9 7V4h6v3 M6 7l1 13h10l1-13 M10 10v7 M14 10v7','Ngừng bán':'M4 5h16v4H4z M6 9v11h12V9 M10 13h4','Bỏ chọn':'M6 6l12 12 M18 6L6 18','Khôi phục':'M4 12a8 8 0 1 1 2 6 M4 4v8h8','Tải lại':'M20 8a8 8 0 0 0-14-3L4 8 M4 3v5h5 M4 16a8 8 0 0 0 14 3l2-3 M20 21v-5h-5'}; if(icons[text]){const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');svg.setAttribute('viewBox','0 0 24 24');svg.setAttribute('aria-hidden','true');svg.setAttribute('class','action-icon');const path=document.createElementNS('http://www.w3.org/2000/svg','path');path.setAttribute('d',icons[text]);path.setAttribute('fill','none');path.setAttribute('stroke','currentColor');path.setAttribute('stroke-width','1.8');path.setAttribute('stroke-linejoin','round');path.setAttribute('stroke-linecap','round');svg.append(path);element.prepend(svg);element.title=text;element.setAttribute('aria-label',text);}return element; }
// Separate screens preserve the original list, detail and form DOM while reviewing.
const screens=[];let toastTimer;const detailHistory=[];
function openScreen(title,body,{onClose,step='',store=''}={}){
  const dialog=node('dialog',undefined,'stage-dialog');const head=node('div',undefined,'stage-header');
  const back=button('← Quay lại',()=>dialog.close());back.classList.add('stage-back');
  const heading=node('div');if(step)heading.append(node('small',step,'stage-step'));const h=node('h2',title);h.id='stage-title-'+crypto.randomUUID();heading.append(h);if(store)heading.append(node('span',store,'stage-store'));head.append(back,heading);dialog.setAttribute('aria-labelledby',h.id);
  const error=node('p',undefined,'error stage-error');error.hidden=true;error.setAttribute('role','alert');const area=node('div',undefined,'stage-body');area.append(error,body);dialog.append(head,area);
  let busy=false,closed=false,edited=false;const originalClose=dialog.close.bind(dialog);dialog.close=()=>{if(busy||(edited&&!confirm('Bỏ dữ liệu đang nhập và quay lại?')))return;originalClose();};
  // Only the editing step holds typed data. Escape is taken at keydown because browsers may skip a second cancel event.
  if(step.startsWith('Bước 2'))for(const type of ['input','change'])dialog.addEventListener(type,()=>{edited=true;});
  dialog.addEventListener('keydown',e=>{if(e.key==='Escape'){e.preventDefault();dialog.close();}});
  const finish=()=>{if(closed)return;closed=true;const i=screens.indexOf(handle);if(i>=0)screens.splice(i,1);dialog.remove();onClose?.();};
  dialog.addEventListener('close',finish);dialog.addEventListener('cancel',e=>{e.preventDefault();dialog.close();});
  const handle={dialog,error,body,lock(value){busy=!!value;back.disabled=busy;},close(){dialog.close();},dispose(){busy=false;originalClose();finish();}};
  screens.push(handle);document.body.append(dialog);dialog.showModal();return handle;
}
function closeScreens(){for(const screen of [...screens].reverse())screen.dispose();detailHistory.length=0;if($('detail').open)$('detail').close();}
function notify(text){const el=$('toast');el.textContent=text;el.hidden=false;clearTimeout(toastTimer);toastTimer=setTimeout(()=>{el.hidden=true;},6500);}
async function saved(text='Đã lưu thay đổi thành công.'){closeScreens();notify(text);await load(false);}
function backDetail(){const old=detailHistory.pop();if(old){$('detail-title').textContent=old.title;$('detail-summary').replaceChildren(...old.children);$('json').textContent=old.json;$('detail').querySelector('.raw-json').open=old.raw;$('detail').scrollTop=old.scroll;$('detail-error').hidden=true;}else $('detail').close();}
$('detail-back').addEventListener('click',backDetail);$('detail').addEventListener('cancel',e=>{e.preventDefault();backDetail();});
function message(text) { $('error').textContent=plainText(text);$('error').hidden=!text;const d=$('detail-error');d.textContent=plainText(text);d.hidden=!text||!$('detail').open;for(const screen of screens){screen.error.hidden=true;}const active=screens.at(-1);if(active){active.error.textContent=plainText(text);active.error.hidden=!text;if(text)active.error.scrollIntoView({block:'nearest'});} }
// Keep ID token in RAM. Refresh token is encrypted in a server-issued HttpOnly cookie.
const logoutMarker='vlxd.superadmin.signedOut.v2';
let tabExpiryTimer,refreshPending,sessionEpoch=0;
function tokenExpiry(token){try{const parts=token.split('.');if(parts.length!==3||token.length>8192)return 0;const b=parts[1].replace(/-/g,'+').replace(/_/g,'/');const exp=JSON.parse(atob(b.padEnd(Math.ceil(b.length/4)*4,'='))).exp;return Number.isSafeInteger(exp)&&exp>0?exp*1000:0;}catch{return 0;}}
function forgetTabSession(){sessionEpoch++;clearTimeout(tabExpiryTimer);try{sessionStorage.removeItem('vlxd.superadmin.tabSession.v1');localStorage.setItem(logoutMarker,'1');}catch{}}
function signedOut(){try{return localStorage.getItem(logoutMarker)==='1';}catch{return false;}}
function keepTabSession(){
  clearTimeout(tabExpiryTimer);
  if(state.config.demo||!state.config.trustedDevices||state.accessKey||!state.token)return;
  const remaining=tokenExpiry(state.token)-Date.now();
  if(remaining<=0||remaining>3600*1000+60000)return;
  try{localStorage.removeItem(logoutMarker);}catch{}
  tabExpiryTimer=setTimeout(renewInBackground,Math.max(1000,remaining-120000));
}
async function renewInBackground(){
  try{await refreshSession();}catch(error){if(state.token&&!signedOut()){tabExpiryTimer=setTimeout(renewInBackground,30000);message('Chưa thể gia hạn phiên. Kiểm tra kết nối mạng.');}}
}
async function refreshSession(){
  if(refreshPending)return refreshPending;
  if(signedOut())throw new Error('Bạn đã đăng xuất.');
  const epoch=sessionEpoch;
  const task=(async()=>{
    const response=await fetch('/api/session/resume',{credentials:'same-origin',cache:'no-store'});
    if(epoch!==sessionEpoch||signedOut())throw new Error('Phiên đã thay đổi.');
    if(!response.ok){if(response.status===401||response.status===403){clearSession();throw new Error('Phiên đã hết hiệu lực. Vui lòng đăng nhập lại.');}throw new Error('Chưa thể gia hạn phiên.');}
    const {idToken}=await response.json(),remaining=tokenExpiry(idToken)-Date.now();
    if(epoch!==sessionEpoch||signedOut()||remaining<=0||remaining>3600000+60000)throw new Error('Phiên không hợp lệ.');
    const old=tokenExpiry(state.token);state.token=idToken;state.accessKey='';
    // Legacy cookies only return an existing token, not a renewed one. Avoid a tight retry loop.
    if(old&&tokenExpiry(idToken)<=old&&remaining<120000){clearTimeout(tabExpiryTimer);tabExpiryTimer=setTimeout(()=>{clearSession();message('Phiên cũ đã hết hạn. Đăng nhập một lần để bật duy trì đăng nhập.');},remaining);}else keepTabSession();
  })();refreshPending=task;try{return await task;}finally{if(refreshPending===task)refreshPending=null;}
}
async function restoreTabSession(){
  if(state.config.demo||!state.config.trustedDevices||signedOut())return;
  try{await refreshSession();await enter();}catch(error){if(state.token)clearSession();message(error.message);}
}
window.addEventListener('storage',event=>{if(event.key===logoutMarker&&event.newValue==='1'&&state.token)clearSession();});
async function signOut(){clearSession();try{const r=await fetch('/api/session/end',{method:'POST',credentials:'same-origin',cache:'no-store',headers:{'Content-Type':'application/json'},body:'{}'});if(!r.ok)throw Error();}catch{message('Đã thoát trên tab này. Không kết nối được máy chủ để xóa cookie phiên; vui lòng đăng xuất lại khi có mạng.');}}
function clearSession() { forgetTabSession(); state.token = ''; state.accessKey=''; $('access-key').value=''; $('password').value=''; state.request++; state.rows = []; state.copySelection=null; $('json').textContent = ''; $('detail-summary').replaceChildren(); closeScreens();$('toast').hidden=true; $('login').hidden = false; $('trusted-manage').hidden=true; $('content').replaceChildren(); $('content').hidden = true; }
async function run(action) { try { message(''); await action(); } catch (error) { message(error.message); } }
async function api(path, body) {
  if(!state.config.demo&&!state.accessKey&&state.token&&path!=='session/persist'&&tokenExpiry(state.token)<=Date.now()+15000)await refreshSession();
  const headers = { Authorization: `Bearer ${state.token}` };
  if(state.config.accessKeyRequired&&state.accessKey)headers['X-VLXD-Access-Key']=state.accessKey;
  if (body) headers['Content-Type'] = 'application/json';
  const writing=body!==undefined, fallback=writing?'Chưa xác nhận kết quả lưu. Kiểm tra lịch sử trước khi thử lại.':'Không tải được dữ liệu. Kiểm tra kết nối và tải lại trang.';
  const makeError=(message,code,status)=>Object.assign(new Error(`${message} (${code}${status?' / HTTP '+status:''})`),{code,status});
  let response;try{response=await fetch(`/api/${path}`, { method: writing ? 'POST' : 'GET', headers, body: writing ? JSON.stringify(body) : undefined, cache: 'no-store' });}catch{throw makeError(fallback,'NETWORK_ERROR');}
  let result;try{result=await response.json();}catch{if(response.status===401)clearSession();throw makeError(fallback,'INVALID_RESPONSE',response.status);}
  if (!response.ok) {
    const code=typeof result?.code==='string'&&/^[A-Z0-9_]{1,64}$/.test(result.code)?result.code:'HTTP_ERROR';
    if (response.status===401 || ['ACCESS_DENIED','LOGIN_REQUIRED','REAUTH_REQUIRED','ACCESS_KEY_REQUIRED','ACCESS_KEY_CONFIG'].includes(code)) clearSession();
    const generic=['REQUEST_FAILED','READ_FAILED','HTTP_ERROR'].includes(code);
    throw makeError(generic?fallback:(typeof result?.message==='string'?result.message:fallback),code,response.status);
  }
  if(!result||typeof result!=='object')throw makeError(fallback,'INVALID_RESPONSE',response.status);
  return result;
}
function card(title, description) { const element = node('section', undefined, 'card'); element.append(node('h3', title)); if (description) element.append(node('p', description, 'muted')); return element; }
function showDetail(title, value, inspection, collection, store) { if($('detail').open)detailHistory.push({title:$('detail-title').textContent,children:[...$('detail-summary').childNodes],json:$('json').textContent,raw:$('detail').querySelector('.raw-json').open,scroll:$('detail').scrollTop}); $('detail-title').textContent = title; $('json').textContent = JSON.stringify(value, null, 2); $('detail').querySelector('.raw-json').open=false;$('detail-error').hidden=true; $('detail-summary').replaceChildren(detailsFor(node,value,collection,store)); for (const issue of inspection?.issues ?? []) $('detail-summary').append(node('p', plainText(issue.message), 'error')); if(!$('detail').open)$('detail').showModal();$('detail').scrollTop=0; }
function selectedStore() { if (state.store === 'all') throw new Error('Chọn một cửa hàng cụ thể để đọc chứng từ và giữ đúng phạm vi dữ liệu.'); return state.store; }
function metric(container, label, value) { const item = node('div', undefined, 'metric'); item.append(node('small', label), node('strong', integer(value))); container.append(item); }
const admin = adminUI({ state, $, node, button, card, api, run, selectedStore, showDetail, load, money, openRecord, openScreen, saved });
const workflow=workflowUI({state,$,node,button,card,api,run,load,admin,openRecord,money,openScreen,saved});
async function openRecord(store,collection,id,request=state.request){
 const detail=await api(`stores/${store}/${collection}/${encodeURIComponent(id)}`);
 if(request!==state.request)return;
 const value=detail.value, summary=$('detail-summary');
 showDetail(`${entityNames[collection]??collection} · ${rowTitle(value)} — ${storeLabel(store)}`,value,detail.inspection,collection,store);
 admin.rowActions(summary,collection,value,store);
 if(collection==='products'&&!state.config.readOnly){const section=node('div');summary.append(button('Xem hóa đơn và lịch sử liên quan',()=>workflow.related(store,id,section,request)),section);}
 if(collection==='orders'&&typeof value.customerId==='string'&&value.customerId){
   summary.append(button('Mở hồ sơ khách hàng',()=>openRecord(store,'customers',value.customerId,request)));
 }
 if(collection==='deliveries'&&typeof value.orderId==='string'&&value.orderId){
   summary.append(button('Mở hóa đơn của chuyến',()=>openRecord(store,'orders',value.orderId,request)));
 }
 if(collection==='customers'){
   const history=node('section');
   const show=button('Xem hóa đơn của khách',async()=>{
     show.disabled=true;
     try{
       const result=await scanRows(api,store,'orders',{alive:()=>request===state.request&&history.isConnected&&$('detail').open});
       if(!result)return;
       const orders=ordersForCustomer(result.rows,id);
       history.replaceChildren(node('h4','Hóa đơn của khách'));
       if(result.truncated)history.append(node('p','Chỉ hiện kết quả trong phạm vi đã tải.','muted'));
       if(!orders.length)history.append(node('p','Không tìm thấy hóa đơn trong phạm vi đã tải.','muted'));
       for(const row of orders){
         const date=formatValue('soldAt',row.value.soldAt??row.value.at);
         history.append(button(`${recordDisplayCode(store,'orders',row)} · ${date} · ${money(row.value.total)}`,()=>openRecord(store,'orders',row.id,request)));
       }
     }finally{show.disabled=false;}
   });
   summary.append(show,history);
 }
}
function tech(label,text){const details=node('details',undefined,'technical');details.append(node('summary',label),node('p',text,'muted'));return details;}
async function overview(request) {
  const stores = state.store === 'all' ? Object.keys(state.config.stores) : [state.store];
  const results=await Promise.all(stores.map(async store=>({store,result:await api(`stores/${store}/overview`)})));
  if(request!==state.request)return;
  const hero=card('Tổng quan '+(state.store==='all'?'hai cửa hàng':storeLabel(state.store)), 'Số liệu tại thời điểm tải trang. Khoản chưa xác định sẽ không được cộng.');
  hero.classList.add('overview-hero');
  const metrics=node('div',undefined,'metrics hero-metrics');
  const sumCount=key=>results.reduce((sum,entry)=>sum+(entry.result.counts[key]??0),0);
  const sumMoney=key=>results.every(e=>Number.isSafeInteger(e.result.financials?.[key]))&&Number.isSafeInteger(results.reduce((sum,e)=>sum+e.result.financials[key],0))?results.reduce((sum,e)=>sum+e.result.financials[key],0):null;
  for(const [label,value,icon] of [['Tổng hàng hóa',integer(sumCount('products')),'products'],['Hóa đơn / chứng từ',integer(sumCount('orders')),'orders'],['Giá trị tồn theo lô',money(sumMoney('inventoryValue')),'inventory'],['Công nợ khách',money(sumMoney('debt')),'payments']]){const item=node('div',undefined,'metric');const mark=node('div',undefined,'metric-icon');mark.append(navIcon(icon));item.append(mark,node('small',label),node('strong',value));metrics.append(item);}
  hero.append(metrics);$('content').append(hero);
  const panels=node('div',undefined,'store-panels');
  for (const {store,result} of results) {
    const panel = card(storeLabel(store), 'Dữ liệu tại lần tải gần nhất');
    const title=panel.querySelector('h3');title.classList.add('store-title');
    const counts=node('div',undefined,'mini-counts');for(const [key,label] of [['products','Sản phẩm'],['orders','Chứng từ'],['customers','Khách hàng'],['stockMoves','Nhập xuất']]){const m=node('div');m.append(node('small',label),node('strong',integer(result.counts[key])));counts.append(m);}panel.append(counts);
    if(result.financials){const list=node('div',undefined,'financial-list');for(const [key,label] of [['revenue','Tiền bán hàng (gồm phí giao)'],['purchases','Tiền nhập kho theo phiếu'],['collected','Tiền đã thu sau hoàn tiền'],['debt','Công nợ khách'],['inventoryValue','Giá trị tồn theo lô']]){const line=node('div');line.append(node('span',label),node('strong',money(result.financials[key])));list.append(line);}panel.append(list);}else panel.append(node('p',result.financialsUnavailable??'Chưa tổng hợp toàn kho. Không hiển thị số tiền giả.','muted'));
    const actions=node('div',undefined,'actions');for(const [page,label] of [['products','Hàng hóa'],['orders','Hóa đơn'],['inventory','Kho']])actions.append(button(label,()=>{state.store=store;$('store').value=store;state.page=page;return load();}));panel.append(actions,tech('Thông tin đồng bộ nâng cao',`Revision ${result.meta.revision} · Generation ${result.meta.generation??'chưa có'}`));panels.append(panel);
  }
  $('content').append(panels);
  const quick = card('Truy cập nhanh');
  const links = node('div', undefined, 'quick-grid');
  for (const [page, label, description, kind] of [
    ['search', 'Tìm hóa đơn', 'Tìm theo mã đơn hoặc tên khách', 'orders'],
    ['products', 'Hàng hóa', 'Tên, giá bán và đơn vị'],
    ['inventory', 'Kho', 'Tồn khả dụng và từng lô'],
    ['customers', 'Công nợ', 'Tra cứu theo khách hàng'],
  ]) {
    const shortcut = button('', () => {
      state.searchDefault = kind ?? null;
      state.page = page;
      return load();
    });
    shortcut.className = 'quick-link';
    shortcut.append(navIcon(page), node('strong', label), node('small', description));
    links.append(shortcut);
  }
  quick.append(links);
  $('content').prepend(quick);
}
function rowDescription(collection, value) {
  if (collection === 'products') {
    if (!Array.isArray(value.lots)) return 'Tồn chưa xác định';
    if (!value.lots.every(lot => Number.isSafeInteger(lot.area) && Number.isSafeInteger(lot.reserved))) return 'Lô không hợp lệ • Cần đối chiếu';
    const stock = value.lots.reduce((sum, lot) => sum + lot.area, 0), reserved = value.lots.reduce((sum, lot) => sum + lot.reserved, 0);
    if (![stock, reserved, stock - reserved].every(Number.isSafeInteger)) return 'Số lượng vượt giới hạn • Cần đối chiếu';
    return `Tồn ${stock / 10000} · Giữ ${reserved / 10000} · Có thể bán ${(stock - reserved) / 10000} ${value.unit ?? ''}`;
  }
  if (collection === 'orders') return `${value.status ?? ''} · ${formatValue('at',value.soldAt ?? value.at)}`;
  return value.status ?? (value.role?formatValue('role',value.role):undefined) ?? value.action ?? value.type ?? '';
}
function table(rows, collection, onOpen, selectable = false) {
  const wrap=node('div',undefined,'table-wrap'), result=node('table'), head=node('tr');
  const product=collection==='products', order=collection==='orders', stockMove=collection==='stockMoves';
  const columns=product?[selectable?'Chọn':'#','Mã hàng','Tên hàng','ĐVT / Quy đổi','Tồn thực tế / Đã giữ / Có thể bán','Giá bán','Trạng thái','Thao tác']
    :order?['#','Mã hóa đơn','Khách hàng','Trạng thái','Tổng đơn','Thu ròng','Còn nợ theo đơn','Thao tác']
    :stockMove?['#','Mã chứng từ','Loại giao dịch','Mã hàng','Nhà cung cấp trên phiếu','Ngày chứng từ','Số lượng','Thao tác']
    :collection==='deliveries'?['#','Mã chuyến','Tài xế','Trạng thái','Phí thu khách','Chi tài xế','Thao tác']
    :collection==='payroll'?['#','Mã kỳ lương','Nhân viên','Kỳ lương','Lương','Đã ứng / trả','Còn phải trả','Thao tác']
    :['#',collection==='customers'?'Mã khách':collection==='accounts'?'Mã nhân viên':'Mã chứng từ','Tên / nội dung','Trạng thái / số lượng','Giá trị','Thao tác'];
  for(const [index,title] of columns.entries()){const cell=node('th',title);if(selectable&&index===0){cell.textContent='';const check=document.createElement('input');check.type='checkbox';check.name='select-page';check.setAttribute('aria-label','Chọn tất cả hàng đang hiển thị');cell.append(check);}head.append(cell);}const thead=node('thead');thead.append(head);result.append(thead);const body=node('tbody');
  const status=(text,cls='')=>{const td=node('td');td.append(node('span',text,`status ${cls}`));return td;};
  rows.forEach((row,index)=>{const value=row.value??{},tr=node('tr'),first=node('td');
    if(selectable){const check=document.createElement('input');check.type='checkbox';check.value=row.id;check.name='copy-id';check.setAttribute('aria-label',`Chọn ${value.name??row.id}`);first.append(check);}else first.textContent=String(index+1);
    tr.append(first,node('td',recordDisplayCode(state.store,collection,row),'mono-cell'));
    if(!stockMove)tr.append(node('td',rowTitle(value,'Chưa có tên'),'name-cell'));
    if(product){tr.append(node('td',`${value.unit??'Chưa rõ'}${value.ratio>0&&value.secondaryUnit?` · 1 ${value.secondaryUnit} = ${value.ratio/10000} ${value.unit??''}`:''}`),node('td',rowDescription(collection,value)),node('td',money(value.price),'number'),status(value.deleted?'Đã xóa':value.archivedFromLists?'Đã ẩn':value.active===false?'Ngừng bán':'Đang bán',value.deleted||value.active===false?'conflict':'create'));}
    else if(order){const {net,due}=invoicePaymentDisplay(value);tr.append(status(value.status??'Chưa rõ',value.status==='Đã bán'?'create':'conflict'),node('td',money(value.total),'number'),node('td',money(net),'number'),node('td',money(due),'number'));}
    else if(stockMove)tr.append(...stockMoveDisplay(value).map(value=>node('td',value??'—')));
    else if(collection==='deliveries')tr.append(node('td',value.status??'—'),node('td',money(value.fee)),node('td',money(value.cost)));
    else if(collection==='payroll')tr.append(node('td',value.period??'—'),node('td',money(value.salary)),node('td',money(value.advance)),node('td',money(payrollBalance(value))));
    else tr.append(node('td',rowDescription(collection,value)),node('td',money(value.total??value.salary??value.amount),'number'));
    const action=node('td');const open=button('Chi tiết',()=>onOpen(row));open.classList.add('table-action');action.append(open);tr.append(action);body.append(tr);
  });result.append(body);wrap.append(result);if(!rows.length)wrap.append(node('p','Không có dữ liệu trong trang này.','empty'));return wrap;
}
function exportPage(data) {
  const blob = new Blob([JSON.stringify({ scope: 'export-page-only-not-full-backup', store: state.store, collection: state.page, ...data }, null, 2)], { type: 'application/json' });
  const url = URL.createObjectURL(blob), anchor = node('a'); anchor.href = url; anchor.download = 'vlxd-trang-dang-xem.json'; anchor.click(); setTimeout(() => URL.revokeObjectURL(url), 1000);
}
function downloadCsv(rows,collection){
 if(collection==='deliveries'||collection==='payroll'){
   const delivery=collection==='deliveries';
   const headers=delivery?['Mã chuyến','Mã hóa đơn','Tài xế','Xe','Địa chỉ giao','Trạng thái','Phí thu khách','Chi tài xế','Hoàn tất lúc']
     :['Mã kỳ lương','Nhân viên','Kỳ lương','Lương','Đã ứng / trả','Còn phải trả'];
   const cells=rows.map(row=>{
     const v=row.value, code=recordDisplayCode(state.store,collection,row);
     return delivery ? [code,recordDisplayCode(state.store,'orders',{id:v.orderId}),v.driver,v.vehicle,v.address,v.status,v.fee,v.cost,formatValue('finishedAt',v.finishedAt)]
       : [code,v.name,v.period,v.salary,v.advance,payrollBalance(v)];
   });
   return downloadPageCsv(headers,cells,collection);
 }
 if(collection==='stockMoves'||collection==='orders'){
   const orders=collection==='orders';
   const headers=orders?['Mã hóa đơn','Khách hàng','Trạng thái','Ngày bán','Tổng đơn (đ)','Thu ròng (đ)','Còn nợ theo đơn (đ)']
     :['Mã chứng từ','Loại giao dịch','Mã hàng','Nhà cung cấp trên phiếu','Ngày chứng từ','Số lượng'];
   const cells=rows.map(row=>{
     const v=row.value, code=recordDisplayCode(state.store,collection,row);
     if(!orders)return [code,...stockMoveDisplay(v)];
     const {net,due}=invoicePaymentDisplay(v);
     return [code,v.customerName,v.status,formatValue('soldAt',v.soldAt??v.at),v.total,net,due];
   });
   return downloadPageCsv(headers,cells,collection);
 }
 const fields=collection==='products'?['code','name','size','unit','secondaryUnit','ratio','price','supplier','minimum']:collection==='orders'?['id','customerName','status','at','total','subtotal','ship']:collection==='customers'?['name','phone','address','active']:['name','displayName','status','at','amount','salary','type','action'];
 const headers=fields.map(k=>({id:'Mã hóa đơn',code:'Mã hàng',name:'Tên',size:'Quy cách',unit:'ĐVT',secondaryUnit:'ĐVT phụ',ratio:'Quy đổi',price:'Giá bán (đ)',supplier:'Nhà cung cấp',minimum:'Ngưỡng tồn',customerName:'Khách hàng',status:'Trạng thái',at:'Ngày',total:'Tổng tiền (đ)',subtotal:'Tiền hàng (đ)',ship:'Phí giao (đ)',phone:'Điện thoại',address:'Địa chỉ',active:'Hoạt động',displayName:'Tên tài khoản',amount:'Số tiền',salary:'Lương',type:'Loại',action:'Hoạt động'})[k]??k);
 return downloadPageCsv(headers,rows.map(row=>fields.map(k=>['ratio','minimum'].includes(k)&&Number.isSafeInteger(row.value[k])?row.value[k]/10000:row.value[k]??'')),collection);
}
function downloadPageCsv(headers,rows,collection){const url=URL.createObjectURL(new Blob([makeCsv(headers,rows)],{type:'text/csv;charset=utf-8'}));const a=node('a');a.href=url;a.download=`vlxd-${collection}-trang-hien-tai.csv`;a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);}
async function records(request, collection = state.page) {
  const store=selectedStore(),query=new URLSearchParams({limit:'25'});if(state.cursor)query.set('after',state.cursor);
  const result=await api(`stores/${store}/${collection}?${query}`);if(request!==state.request)return;
  state.rows=result.rows;state.next=result.next;const panel=card(labels[state.page]??labels[collection]??collection,storeLabel(store));
  const controls=node('div',undefined,'actions'),search=document.createElement('input');search.type='search';search.placeholder='Tìm trong trang hiện tại';search.setAttribute('aria-label','Tìm trong trang hiện tại');const listing=node('div'),preview=node('div');
  const bulk=collection==='products'&&state.page==='products'&&!state.config.readOnly, selected=new Map();let visible=[],version=0,mode='';
  const bar=node('div',undefined,'selection-bar'),count=node('strong','','selection-count'),tools=node('div',undefined,'selection-actions'),section=node('section',undefined,'bulk-editor');
  const heading=node('h4'),hint=node('p','','muted'),form=node('div',undefined,'field-grid');
  const editableFields=[['price','Giá bán'],['supplier','Nhà cung cấp'],['minimum','Ngưỡng cảnh báo tồn']];
  if(state.config.commands?.['business.productGroup'])editableFields.push(['category','Nhóm hàng']);
  const field=document.createElement('select');for(const [v,t] of editableFields){const o=node('option',t);o.value=v;field.append(o);}
  const value=document.createElement('input'),reason=document.createElement('input');value.placeholder='Giá trị mới';reason.placeholder='Ví dụ: Cập nhật giá tháng này';
  const labelFor=(text,input)=>{const label=node('label',text);label.append(input);return label;};
  const fieldLabel=labelFor('Thông tin cần sửa',field),valueLabel=labelFor('Giá trị mới',value),reasonLabel=labelFor('Lý do điều chỉnh',reason);form.append(fieldLabel,valueLabel,reasonLabel);
  const review=button('Xem trước thay đổi',async()=>{
    const current=++version;preview.replaceChildren();review.disabled=true;
    try{
      const rows=[...selected.values()],why=reason.value.trim();
      let commands;
      if(mode==='edit'){
        const raw=value.value.trim();
        let parsed=raw;
        if(field.value==='minimum')parsed=scaledQuantity(raw);
        if(field.value==='price')parsed=/^\d+$/.test(raw)?Number(raw):NaN;
        commands=bulkCommands(rows,field.value,parsed,why);
      }else commands=selectionCommands(rows,mode,why);
      const plan=await api('admin/preview',{store,commands,selectionMeta:result.meta});
      if(current===version&&request===state.request)admin.presentPlan(preview,plan,()=>{selected.clear();mode='';bar.hidden=section.hidden=true;for(const check of listing.querySelectorAll('input[type=checkbox]'))check.disabled=true;listing.prepend(node('p','Đã lưu. Tải lại danh sách để xem dữ liệu mới.','muted'));});
    }finally{review.disabled=false;}
  });review.classList.add('primary');
  function syncSelection(){const eligible=visible.filter(r=>!isRetired(r.value));const header=listing.querySelector('[name=select-page]');if(header){header.disabled=!eligible.length;const n=eligible.filter(r=>selected.has(r.id)).length;header.checked=eligible.length>0&&n===eligible.length;header.indeterminate=n>0&&n<eligible.length;}count.textContent=`Đã chọn ${selected.size} hàng hóa`;bar.hidden=!selected.size;section.hidden=!selected.size||!mode;for(const check of listing.querySelectorAll('[name=copy-id]')){check.checked=selected.has(check.value);check.closest('tr').classList.toggle('selected-row',check.checked);}}
  function invalidate(){version++;preview.replaceChildren();syncSelection();}
  function setMode(next){mode=next;heading.textContent=({edit:'Chỉnh sửa hàng hóa đã chọn',archive:'Ngừng bán hàng hóa đã chọn',delete:'Xóa hàng hóa đã chọn',purge:'Xóa vĩnh viễn hàng chưa dùng'})[mode];hint.textContent=({edit:'Áp dụng cùng một giá trị cho tất cả hàng đã chọn.',archive:'Giữ tồn kho, lượng giữ và lịch sử; ngừng bán hàng đã chọn.',delete:'Xóa mềm hàng đã chọn khỏi danh sách; giữ tồn kho, lượng giữ và chứng từ gốc để không mất liên kết.',purge:'Xóa vật lý tối đa 25 hàng chưa có lô, tồn hoặc chứng từ. Nếu một hàng không hợp lệ, cả nhóm bị từ chối. Bản lưu trước/sau vẫn được giữ.'})[mode];fieldLabel.hidden=valueLabel.hidden=mode!=='edit';reason.value='';value.value='';invalidate();openScreen(heading.textContent,section,{step:'Bước 2 · Chỉnh sửa',onClose:()=>{mode='';invalidate();}});reason.focus();}
  function render(){visible=result.rows.filter(row=>matchesRow(row,search.value,store,collection));const visibleIds=new Set(visible.map(row=>row.id));for(const id of selected.keys())if(!visibleIds.has(id))selected.delete(id);
    const previous = listing.querySelector('.table-wrap');
    const left = previous?.scrollLeft ?? 0, top = previous?.scrollTop ?? 0;
    const next = table(visible,collection,row=>openRecord(store,collection,row.id,request),bulk);
    listing.replaceChildren(next);
    next.scrollTo(left,top);
    if(bulk){const header=listing.querySelector('[name=select-page]');header.onchange=()=>{for(const row of visible)if(!isRetired(row.value)){if(header.checked)selected.set(row.id,row);else selected.delete(row.id);}invalidate();};for(const check of listing.querySelectorAll('[name=copy-id]')){const row=visible.find(r=>r.id===check.value);check.disabled=isRetired(row.value);check.onchange=()=>{check.checked?selected.set(row.id,row):selected.delete(row.id);invalidate();};}}invalidate();}
  search.addEventListener('input',render);controls.append(search,button('Tìm mọi trang',()=>{state.page='search';state.searchDefault=collection;return load();}),button('Xuất file Excel (CSV)',()=>downloadCsv(visible,collection)));
  if(!state.config.readOnly&&['products','customers','orders','deliveries','payroll'].includes(collection)&&state.page!=='inventory'){const options={products:['+ Thêm hàng hóa','product.save',{unit:'m²',ratio:0,minimum:0,images:[]}],customers:['+ Thêm khách hàng','customer.save',{}],orders:['+ Tạo hóa đơn','order.create',{lines:[{}],ship:0,discount:0,paid:0,hold:false,allowNegative:false}],deliveries:['+ Tạo chuyến giao','delivery.save',{fee:0,cost:0,images:[]}],payroll:['+ Tạo bảng lương','payroll.save',{period:`${new Date().getMonth()+1}/${new Date().getFullYear()}`,salary:0,advance:0}]};const [label,command,args]=options[collection];const add=button(label,()=>admin.openCommand(command,crypto.randomUUID(),args,'Tạo bản ghi mới',store));add.classList.add('primary');controls.append(add);}
  panel.append(controls);
  if(bulk){const edit=button('Chỉnh sửa',()=>setMode('edit'));edit.classList.add('primary');const remove=button('Xóa',()=>setMode('delete'));remove.classList.add('danger');tools.append(edit,button('Sao chép sang cửa hàng kia',()=>{state.copySelection={source:store,ids:[...selected.keys()]};state.page='copy';return load();}),button('Ngừng bán',()=>setMode('archive')),remove,button('Xóa vĩnh viễn',()=>setMode('purge')),button('Bỏ chọn',()=>{selected.clear();mode='';invalidate();}));bar.append(count,tools);bar.hidden=true;section.append(heading,hint,form,review,button('Hủy thao tác',()=>screens.at(-1)?.close()));section.hidden=true;for(const input of [field,value,reason]){input.addEventListener('input',invalidate);input.addEventListener('change',invalidate);}panel.append(node('p','Tích chọn hàng hóa để chỉnh sửa, sao chép, ngừng bán hoặc xóa nhiều hàng cùng lúc.','selection-help'),bar,section);}
  panel.append(listing,preview);render();for(const issue of result.inspection.issues)panel.append(node('p',plainText(issue.message),'error'));
  const paging=node('div',undefined,'paging'),back=button('Trang trước',()=>{state.cursor=state.cursors.pop()??null;return load(false);}),next=button('Trang sau',()=>{state.cursors.push(state.cursor);state.cursor=state.next;return load(false);});back.disabled=!state.cursors.length;next.disabled=!result.next;paging.append(back,node('small',`Trang ${state.cursors.length+1} · ${result.rows.length} bản ghi`),next);panel.append(paging);
  const advanced=node('details',undefined,'technical');advanced.append(node('summary','Thông tin và xuất dữ liệu kỹ thuật'),node('p',`Revision ${result.meta.revision} · ${result.inspection.scope}`,'muted'),button('Xuất trang JSON',()=>exportPage({...result,collection})));panel.append(advanced);$('content').append(panel);
}
async function searchPage(request){const panel=card('Tìm kiếm','Nhập tên, mã hàng, mã hóa đơn hoặc số điện thoại.');const form=node('form',undefined,'actions'),text=document.createElement('input'),kind=document.createElement('select'),out=node('div');text.type='search';text.setAttribute('aria-label','Từ khóa tìm kiếm');kind.setAttribute('aria-label','Loại dữ liệu tìm kiếm');text.placeholder='Ví dụ: gạch, 090…, DH-…';text.required=true;for(const [v,t] of [['all','Hàng hóa, hóa đơn, khách hàng'],['products','Hàng hóa'],['orders','Hóa đơn'],['customers','Khách hàng'],['deliveries','Chuyến giao hàng'],['businessEntries','Chứng từ quản trị']]){const o=node('option',t);o.value=v;kind.append(o);}kind.value=state.searchDefault??'all';if(!kind.value)kind.value='all';state.searchDefault=null;const submit=node('button','Tìm kiếm','primary');submit.type='submit';form.append(text,kind,submit);panel.append(form,out);$('content').append(panel);let epoch=0;form.addEventListener('submit',event=>{event.preventDefault();run(async()=>{const q=text.value.trim();if(!q)return;const token=++epoch;const alive=()=>request===state.request&&token===epoch;submit.disabled=true;out.replaceChildren(node('p','Đang tìm dữ liệu…','muted'));try{const stores=state.store==='all'?Object.keys(state.config.stores):[state.store],kinds=kind.value==='all'?['products','orders','customers']:[kind.value];let hits=[],truncated=false;for(const store of stores)for(const collection of kinds){const data=await scanRows(api,store,collection,{alive,max:1500});if(!data)return;truncated||=data.truncated;hits.push(...data.rows.filter(r=>matchesRow(r,q,store,collection)).map(row=>({store,collection,row})));}if(!alive())return;out.replaceChildren(node('p',(hits.length?`${hits.length} kết quả`:'Không tìm thấy kết quả')+(truncated?' · Chưa quét hết dữ liệu.':'.')));const list=node('div',undefined,'search-results');for(const {store,collection,row} of hits.slice(0,200)){const item=node('div',undefined,'search-result'),desc=node('div');desc.append(node('strong',rowTitle(row.value)),node('small',`${storeLabel(store)} · ${entityNames[collection]} · ${recordDisplayCode(store,collection,row)}`));item.append(desc,button('Chi tiết',()=>openRecord(store,collection,row.id,request)));list.append(item);}out.append(list);if(hits.length>200)out.append(node('p','Hiển thị 200 kết quả đầu; nhập từ khóa cụ thể hơn.','muted'));}finally{submit.disabled=false;}});});}
async function trashPage(request){
 const store=selectedStore(),panel=card('Hàng đã ẩn / xóa','Khôi phục hàng ngừng bán, đã ẩn hoặc xóa mềm. Xóa vật lý chỉ với hàng chưa sử dụng. Mỗi lần tối đa 25 hàng, giữ nhật ký và bản lưu.'),out=node('div'),preview=node('div');panel.append(out);$('content').append(panel);out.append(node('p','Đang tải…'));
 const data=await scanRows(api,store,'products',{alive:()=>request===state.request});if(!data)return;const rows=data.rows.filter(r=>isRetired(r.value));out.replaceChildren(node('p',`${rows.length} hàng trong phạm vi ${data.rows.length} bản ghi${data.truncated?' (chưa quét hết)':''}.`));
 const tbl=table(rows,'products',r=>openRecord(store,'products',r.id,request),!state.config.readOnly);out.append(tbl);if(state.config.readOnly||!rows.length)return;
 const selected=new Map(),summary=node('p','Đã chọn 0 hàng'),reason=node('input');reason.placeholder='Lý do tối thiểu 4 từ';reason.setAttribute('aria-label','Lý do điều chỉnh');let version=0;
 const checks=[...tbl.querySelectorAll('[name=copy-id]')],head=tbl.querySelector('[name=select-page]');const update=()=>{version++;preview.replaceChildren();summary.textContent=`Đã chọn ${selected.size} / tối đa 25 hàng`;if(head){head.checked=selected.size===rows.length;head.indeterminate=selected.size>0&&!head.checked;}for(const check of checks)check.checked=selected.has(check.value);};
 for(const check of checks){check.disabled=false;check.onchange=()=>{if(check.checked&&selected.size>=25){check.checked=false;return message('Chọn tối đa 25 hàng mỗi lần.');}check.checked?selected.set(check.value,rows.find(r=>r.id===check.value)):selected.delete(check.value);update();};}if(head)head.onchange=()=>{selected.clear();if(head.checked)for(const row of rows.slice(0,25))selected.set(row.id,row);update();};reason.oninput=update;
 const act=mode=>async()=>{const v=++version;preview.replaceChildren();const commands=selectionCommands([...selected.values()],mode,reason.value);const plan=await api('admin/preview',{store,commands,...(data.meta?{selectionMeta:data.meta}:{})});if(v===version&&request===state.request)admin.presentPlan(preview,plan,()=>{selected.clear();for(const check of checks)check.disabled=true;if(head)head.disabled=true;summary.textContent='Đã lưu. Tải lại danh sách để tiếp tục.';});};
 const tools=node('div',undefined,'actions');tools.append(reason,button('Khôi phục đã chọn',act('restore')),button('Xóa vĩnh viễn hàng chưa dùng',act('purge')),button('Bỏ chọn',()=>{selected.clear();update();}));out.prepend(summary,tools);out.append(preview);update();
}
async function comparePage(request){const panel=card('So sánh danh mục hai cửa hàng','So sánh theo mã hàng, tên, quy cách, đơn vị, giá bán và trạng thái. Không so sánh/sao chép tồn kho.'),out=node('div');$('content').append(panel);const runCompare=button('Đối chiếu danh mục',async()=>{runCompare.disabled=true;out.replaceChildren(node('p','Đang tải hai danh mục…'));try{const alive=()=>request===state.request,left=await scanRows(api,'bay-hai','products',{alive}),right=await scanRows(api,'hai-soc','products',{alive});if(!left||!right||!alive())return;if(left.truncated||right.truncated){out.replaceChildren(node('p','Danh mục vượt 2.000 hàng/cửa hàng. Không kết luận hàng thiếu từ danh sách chưa đủ.','error'));return;}const rows=compareCatalog(left.rows,right.rows),filter=document.createElement('select');for(const v of ['Tất cả','Chỉ Bảy Hải','Chỉ Hai Sóc','Khác thông tin','Trùng mã','Giống thông tin chính']){const o=node('option',v);o.value=v;filter.append(o);}const tableWrap=node('div',undefined,'table-wrap');const draw=()=>{const table=node('table'),thead=node('thead'),h=node('tr');for(const t of ['Mã hàng','Bảy Hải','Hai Sóc','Kết quả'])h.append(node('th',t));thead.append(h);table.append(thead);const body=node('tbody');const list=rows.filter(r=>filter.value==='Tất cả'||r.status===filter.value);for(const r of list.slice(0,300)){const tr=node('tr');tr.append(node('td',r.code));for(const [store,item] of [['bay-hai',r.left],['hai-soc',r.right]]){const td=node('td');if(item){td.append(node('strong',rowTitle(item.value)),node('p',`${money(item.value.price)} / ${item.value.unit??''}`,'muted'));if(r.status!=='Trùng mã')td.append(button('Chi tiết',()=>openRecord(store,'products',item.id,request)));}else td.textContent='Chưa có';tr.append(td);}tr.append(node('td',r.status));body.append(tr);}table.append(body);tableWrap.replaceChildren(table,node('p',`${list.length} mã · hiển thị tối đa 300 dòng theo bộ lọc.`,'muted'));};filter.onchange=draw;out.replaceChildren(filter,tableWrap,button('Mở sao chép danh mục',()=>{state.page='copy';return load();}));draw();}finally{runCompare.disabled=false;}});runCompare.classList.add('primary');panel.append(runCompare,out);}
async function copyPage(request) {
  const source=state.store==='all'?'bay-hai':state.store,target=source==='bay-hai'?'hai-soc':'bay-hai';
  const writable=!state.config.readOnly;
  const panel=card('Sao chép danh mục', 'Chỉ sao chép thông tin hàng hóa, không chuyển tồn kho, lô, hóa đơn, giá vốn từng lô hoặc công nợ.');
  const route=node('div',undefined,'copy-route');for(const [label,store] of [['Nguồn',source],['Đích',target]]){const item=node('div',undefined,'copy-store');item.append(node('small',label),node('strong',storeLabel(store)));route.append(item);if(label==='Nguồn'){const swap=button('Đảo chiều ⇄',()=>{state.store=target;$('store').value=target;return load();});route.append(swap);}}panel.append(route);
  const strategy=document.createElement('select');strategy.setAttribute('aria-label','Xử lý mã hàng đã tồn tại');for(const [value,text] of [['skip','Bỏ qua mã hàng đã có (chỉ thêm hàng thiếu)'],['update','Cập nhật các trường được chọn']]){const option=node('option',text);option.value=value;strategy.append(option);}
  const scope=document.createElement('select');scope.setAttribute('aria-label','Phạm vi sao chép');for(const [value,text] of (writable?[['selected','Sản phẩm được chọn (nhiều trang)'],['all','Toàn bộ danh mục hợp lệ (tối đa 2.000)']]:[['selected','Sản phẩm được chọn (tối đa 100)']])){const option=node('option',text);option.value=value;scope.append(option);}
  const form=node('div',undefined,'field-grid');for(const [text,element] of [['Phạm vi',scope],['Mã hàng trùng',strategy]]){const label=node('label',text);label.append(element);form.append(label);}panel.append(form);
  panel.append(node('h4','Chọn trường thông tin'));const checks=node('div',undefined,'checks');for(const field of state.config.copyFields){const label=node('label'),check=document.createElement('input');check.type='checkbox';check.name='copy-field';check.value=field;check.checked=true;label.append(check,node('span',fieldLabels[field]??field));checks.append(label);}panel.append(checks);
  const initial=state.copySelection;state.copySelection=null;const selected=new Set(initial?.source===source?initial.ids:[]), cursors=[];let cursor=null,next=null,epoch=0,pageRows=[],version=0,loading=false;
  const listing=node('div'),preview=node('div'),selectionPanel=node('div'),toolbar=node('div',undefined,'actions'),count=node('span','','selection-count');
  const search=document.createElement('input');search.type='search';search.placeholder='Tìm trong trang nguồn';search.setAttribute('aria-label','Tìm trong trang nguồn');
  function invalidate(){version++;preview.replaceChildren();count.textContent=scope.value==='all'?'Toàn bộ danh mục':`Đã chọn ${selected.size} sản phẩm`;}
  function render(){const q=search.value.toLocaleLowerCase('vi');const visible=pageRows.filter(row=>matchesRow(row,q));listing.replaceChildren(table(visible,'products',row=>showDetail(rowTitle(row.value),row.value),true));for(const check of listing.querySelectorAll('[name=copy-id]')){check.disabled=isRetired(visible.find(row=>row.id===check.value).value);if(check.disabled)selected.delete(check.value);check.checked=selected.has(check.value);check.addEventListener('change',()=>{check.checked?selected.add(check.value):selected.delete(check.value);invalidate();syncHeader();});}const header=listing.querySelector('[name=select-page]');const eligible=[...listing.querySelectorAll('[name=copy-id]:not(:disabled)')];function syncHeader(){const n=eligible.filter(c=>selected.has(c.value)).length;header.disabled=!eligible.length;header.checked=eligible.length>0&&n===eligible.length;header.indeterminate=n>0&&n<eligible.length;}header.onchange=()=>{for(const check of eligible){if(header.checked)selected.add(check.value);else selected.delete(check.value);check.checked=header.checked;}invalidate();syncHeader();};syncHeader();count.textContent=`Đã chọn ${selected.size} sản phẩm`;}
  const back=button('Trang trước',async()=>{if(loading)return;cursor=cursors.pop()??null;await fetchPage();});const forward=button('Trang sau',async()=>{if(loading||!next)return;cursors.push(cursor);cursor=next;await fetchPage();});
  async function fetchPage(){loading=true;back.disabled=forward.disabled=true;try{const current=++epoch;const data=await api(`stores/${source}/products?limit=100${cursor?'&after='+encodeURIComponent(cursor):''}`);if(request!==state.request||current!==epoch)return;pageRows=data.rows;next=data.next;render();}finally{loading=false;back.disabled=!cursors.length;forward.disabled=!next;}}
  toolbar.append(search,button('Chọn hàng trên trang',()=>{for(const check of listing.querySelectorAll('[name=copy-id]:not(:disabled)'))selected.add(check.value);render();invalidate();}),button('Bỏ chọn tất cả',()=>{selected.clear();render();invalidate();}),count);selectionPanel.append(toolbar,listing);const paging=node('div',undefined,'paging');paging.append(back,node('small','Có thể giữ lựa chọn khi chuyển trang.'),forward);selectionPanel.append(paging);panel.append(selectionPanel);
  search.addEventListener('input',render);strategy.addEventListener('change',invalidate);checks.addEventListener('change',invalidate);scope.addEventListener('change',()=>{selectionPanel.hidden=scope.value==='all';invalidate();});
  const analyze=button('Xem trước sao chép',async()=>{const current=++version;preview.replaceChildren();const ids=[...selected],fields=[...checks.querySelectorAll('input:checked')].map(check=>check.value);const payload={source,target,fields,strategy:strategy.value,...(scope.value==='all'?{scope:'all'}:{scope:'selected',ids})};analyze.disabled=true;try{
    const plan=await api(writable?'admin/copy/preview':'copy/preview',writable?payload:{source,target,fields,strategy:strategy.value,ids});if(request!==state.request||version!==current)return;
    const result=card('Kết quả xem trước','Chưa ghi dữ liệu. Nếu nguồn/đích thay đổi phải xem trước lại.');const counts=node('div',undefined,'mini-counts');for(const [key,label] of [['create','Tạo mới'],['update','Cập nhật'],['skip','Bỏ qua'],['conflict','Xung đột']]){const m=node('div');m.append(node('small',label),node('strong',integer(plan.rows.filter(row=>row.status===key).length)));counts.append(m);}result.append(counts,tech('Mã đối chiếu kỹ thuật',plan.digest));
    for(const warning of plan.warnings??[])result.append(node('p',plainText(warning),'muted'));const wrap=node('div',undefined,'table-wrap');const tableNode=node('table'),thead=node('thead'),head=node('tr');for(const label of ['Nguồn','Đích','Kết quả','Chi tiết'])head.append(node('th',label));thead.append(head);tableNode.append(thead);const body=node('tbody');for(const row of plan.rows){const tr=node('tr'),status=node('td'),action=node('td');status.append(node('span',({create:'Tạo mới',update:'Cập nhật',skip:'Bỏ qua',conflict:'Xung đột'})[row.status]??row.status,`status ${row.status}`));action.append(row.reason?node('span',row.reason):button('So sánh',()=>{showDetail(rowTitle(row.after??row.before??{},'Hàng hóa'),{before:row.before,after:row.after,patch:row.patch});$('detail-summary').replaceChildren(node('h4','Trước'),detailsFor(node,row.before),node('h4','Sau'),detailsFor(node,row.after));}));const src=row.sourceInfo??pageRows.find(p=>p.id===row.sourceId)?.value;tr.append(node('td',`${row.after?.code??src?.code??row.before?.code??'Hàng hóa'} · ${row.after?.name??src?.name??row.before?.name??'Xem thông tin kỹ thuật'}`),node('td',row.before?rowTitle(row.before):row.status==='create'?'Tạo hàng mới':row.targetId?'Đã có':'—'),status,action);const technical=node('details',undefined,'technical');technical.append(node('summary','Mã kỹ thuật'),node('p',`Nguồn: ${row.sourceId} · Đích: ${row.targetId??'—'}`));action.append(technical);body.append(tr);}tableNode.append(body);wrap.append(tableNode);result.append(wrap);
    const confirmationStage=openScreen('Xác nhận sao chép danh mục',result,{step:'Bước 3 · Xác nhận',store:`${storeLabel(source)} → ${storeLabel(target)}`});if(plan.rows.some(row=>row.status==='conflict'))result.append(node('p','Có xung đột. Hãy xử lý hoặc bỏ chọn hàng bị trùng trước khi sao chép.','error'));else if(writable)admin.copyControl(result,{...payload,previewDigest:plan.digest},confirmationStage);
  }finally{analyze.disabled=false;}});analyze.classList.add('primary');panel.append(analyze,preview);$('content').append(panel);await fetchPage();
}
async function load(reset = true) {
  if (!state.token) return;
  closeScreens();
  const request = ++state.request;
  try {
  if (reset) { state.cursor = null; state.cursors = []; }
  $('content').replaceChildren(); $('content').hidden = false; $('title').textContent = labels[state.page];
  for (const entry of $('nav').querySelectorAll('[data-page]')) {entry.setAttribute('aria-current', entry.dataset.page===state.page?'page':'false');if(entry.dataset.page===state.page&&entry.closest('details'))entry.closest('details').open=true;}
  if(state.store==='all'&&!['overview','copy','jobs','journal','backup','sync','search','compare','transfer','importPage','reports'].includes(state.page)){const panel=card('Chọn cửa hàng','Dữ liệu nghiệp vụ của hai cửa hàng độc lập. Chọn một cửa hàng để tránh sửa nhầm.');const choices=node('div',undefined,'store-panels');for(const [store,name] of Object.entries(state.config.stores)){const choose=button(name,()=>{state.store=store;$('store').value=store;return load();});choose.classList.add('store-choice');choices.append(choose);}panel.append(choices);$('content').append(panel);return;}
  if (state.page === 'overview') return await overview(request);
  if(state.page==='search')return await searchPage(request);if(state.page==='trash')return await trashPage(request);if(state.page==='compare')return await comparePage(request);
  if(await workflow.render(state.page,request))return;
  if(request!==state.request)return;
  if (await admin.render(state.page)) return;
  if(request!==state.request)return;
  if (state.page === 'copy') return await copyPage(request);
  if (state.page === 'inventory') return await records(request, 'products');
  if (state.page === 'payments') { $('content').append(card('Khoản thu theo từng chứng từ', 'Xem các khoản thu trên từng đơn; bấm Chi tiết để điều chỉnh. Đây không phải tổng tiền thu toàn cửa hàng.')); return await records(request, 'orders'); }
  if (state.page === 'inspector') {
    const store = selectedStore(), panel = card('Tra cứu JSON bằng ID chính xác', 'Tìm trực tiếp document trong cửa hàng đã chọn, không giới hạn vào trang đang xem. Chỉ đọc; không có JSON Editor ghi đè dữ liệu.'), form = node('form', undefined, 'actions');
    const collection = document.createElement('select'); collection.setAttribute('aria-label', 'Loại dữ liệu JSON');
    for (const [key, text] of Object.entries({ ...state.config.collections, accounts: 'Profile tài khoản' })) { const option = node('option', text); option.value = key; collection.append(option); }
    const id = document.createElement('input'); id.placeholder = 'Document ID'; id.setAttribute('aria-label', 'Document ID'); id.required = true; id.maxLength = 128;
    const submit = node('button', 'Mở JSON'); submit.type = 'submit';
    form.addEventListener('submit', event => { event.preventDefault(); run(async () => { const row = await api(`stores/${store}/${collection.value}/${encodeURIComponent(id.value.trim())}`); if (request === state.request) { showDetail(row.id, row.value, row.inspection); admin.rowActions($('detail-summary'), collection.value, row.value); } }); });
    form.append(collection, id, submit); panel.append(form); $('content').append(panel); return;
  }
  if (state.page === 'doctor') { $('content').append(card('Đối soát có giới hạn', 'Chọn một cửa hàng. Kiểm tra một trang hóa đơn; mở JSON để kiểm tra đủ dòng hàng. Chưa kết luận tồn theo toàn bộ lịch sử hoặc quan hệ mồ côi.')); return await records(request, 'orders'); }
  if (state.page === 'sync') { $('content').append(card('Không suy đoán Outbox từ xa', 'Đơn chờ nằm trong SQLite trên từng thiết bị. Website chưa có heartbeat/telemetry nên không biết hàng đợi ở máy offline. Không có nút xóa Outbox hoặc tăng generation.')); return; }
  if (state.page === 'backup') { const section = card('Backup và phục hồi', 'Tận dụng tools/vlxd_backup_safe. Bản này không chạy lệnh hệ thống hoặc restore từ trình duyệt.'); section.append(node('pre', 'node tools/vlxd_backup_safe/vlxd-backup.cjs backup --project vlxd-bay-hai --store bay-hai --out <đường-dẫn-tuyệt-đối>\nnode tools/vlxd_backup_safe/vlxd-backup.cjs verify --file <file-backup>')); section.append(node('p', 'Backup JSON nghiệp vụ không chứa mật khẩu/Auth hoặc Outbox cục bộ. Restore phải qua staging, kiểm tra revision và duyệt riêng.', 'muted')); $('content').append(section); return; }
  return await records(request);
  } catch(error) {
    if(request!==state.request||!state.token)return;
    const panel=card('Chưa tải được '+(labels[state.page]??'dữ liệu'),'Không có thay đổi dữ liệu từ việc tải trang.');
    panel.append(node('p',error.message,'error'),button('Tải lại trang này',()=>load(false)));$('content').append(panel);
  }
}
async function enter() { await api('session'); keepTabSession(); $('login').hidden = true; $('trusted-manage').hidden=!state.config.trustedDevices; await load(); }
$('login-form').addEventListener('submit', event => { event.preventDefault(); run(async () => {
  if (!state.config.apiKey) throw new Error('Server chưa cấu hình Firebase Web API key công khai. Xem README; không dán service-account/token vào website.');
  try {
    forgetTabSession();
    const code=$('access-key').value.trim();
    if(state.config.accessKeyRequired&&(!state.config.trustedDevices||code)&&!/^[a-f0-9]{64}$/.test(code))throw new Error('Nhập mã truy cập quản trị riêng (64 ký tự).');
    const email=$('email').value.trim();
    const response = await fetch(`${state.config.authBase}/v1/accounts:signInWithPassword?key=${encodeURIComponent(state.config.apiKey)}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ email: state.config.accessKeyRequired&&email==='admin'?'admin@accounts.bayhai.invalid':email, password: $('password').value, returnSecureToken: true }) });
    const value = await response.json(); if (!response.ok) throw new Error('Không đăng nhập được. Kiểm tra tài khoản và kết nối.');
    state.token=value.idToken; state.accessKey=state.config.accessKeyRequired?code:'';
    if(state.config.trustedDevices&&code&&$('trust-device').checked){await api('trusted-devices/enroll',{});state.accessKey='';}
    if(state.config.persistentLogin&&!state.accessKey){const renewed=await api('session/persist',{refreshToken:value.refreshToken});state.token=renewed.idToken;}
    await enter();
  } catch(error){clearSession();throw error;} finally { $('password').value = ''; $('access-key').value=''; }
}); });
$('demo-login').addEventListener('click', () => run(async () => { state.token = 'demo'; await enter(); }));
$('logout').addEventListener('click', signOut);
$('trusted-manage').addEventListener('click',()=>run(async()=>{
  const panel=node('div');const render=async()=>{
    const result=await api('trusted-devices');panel.replaceChildren(node('p','Thiết bị tin cậy của tài khoản đang đăng nhập. Đăng nhập lại nếu cần xác nhận trong 5 phút.','muted'));
    for(const d of result.devices){const row=node('div',undefined,'trusted-device-row');const desc=node('div');desc.append(node('strong',d.current?'Thiết bị hiện tại':'Thiết bị '+d.id.slice(0,8)),node('p','Ghi nhớ: '+new Date(d.createdAt).toLocaleString('vi-VN'),'muted'));row.append(desc,button('Thu hồi',async()=>{if(!confirm('Thu hồi thiết bị này?'))return;const r=await api('trusted-devices/revoke',{id:d.id});if(r.currentRevoked){clearSession();message('Đã thu hồi thiết bị. Đăng nhập lại bằng mã truy cập.');}else await render();}));panel.append(row);}
    if(!result.devices.length)panel.append(node('p','Chưa có thiết bị tin cậy.'));
    if(result.devices.length)panel.append(button('Thu hồi tất cả',async()=>{if(!confirm('Thu hồi tất cả thiết bị của tài khoản này?'))return;await api('trusted-devices/revoke',{all:true});clearSession();message('Đã thu hồi toàn bộ thiết bị. Đăng nhập lại bằng mã truy cập.');}));
    panel.append(node('p','Quên mã truy cập: dùng công cụ Copy-AccessCode.ps1 trên máy Windows đã lưu mã. Không gửi mã cho người khác.','muted'));
  };await render();openScreen('Thiết bị tin cậy',panel);
}));
$('reload').addEventListener('click', () => run(() => load()));
$('store').addEventListener('change', () => { state.store = $('store').value; run(() => load()); });
await run(async () => {
  const response = await fetch('/api/config', { cache: 'no-store' }); if (!response.ok) throw new Error('Không kết nối được máy chủ quản trị.');
  state.config = await response.json();
  $('email').type=state.config.accessKeyRequired?'text':'email'; $('access-label').hidden=!state.config.accessKeyRequired; $('access-key').required=!!state.config.accessKeyRequired&&!state.config.trustedDevices; $('trust-option').hidden=!state.config.trustedDevices; if(state.config.trustedDevices)$('access-key').placeholder='Chỉ nhập trên thiết bị mới';
  if(state.config.accessKeyRequired){$('email').type='text';$('email').placeholder='admin hoặc email quản trị';}
  $('mode').textContent = state.config.demo ? 'DỮ LIỆU THỬ — TRÊN MÁY NÀY' : state.config.readOnly ? 'DỮ LIỆU THẬT — CHỈ XEM' : state.config.accessKeyRequired?'DỮ LIỆU THẬT — QUẢN TRỊ':'MÔI TRƯỜNG KIỂM THỬ';
  $('aside-mode').textContent = state.config.readOnly ? 'Bảy Hải · Hai Sóc · Chỉ xem dữ liệu thật' : state.config.accessKeyRequired?'Bảy Hải · Hai Sóc · Quản trị dữ liệu thật':'Bảy Hải · Hai Sóc · Dữ liệu thử có thể chỉnh sửa';
  if(state.config.readOnly){$('banner').textContent='Đang xem dữ liệu kinh doanh thật. Chức năng thay đổi dữ liệu chưa được mở.';}
  if (!state.config.readOnly) { labels.commands = 'Thao tác quản trị'; labels.jobs = 'Lịch sử sao chép'; labels.journal = 'Lịch sử sửa đổi / Hoàn tác'; $('banner').textContent = state.config.accessKeyRequired?'DỮ LIỆU KINH DOANH THẬT. Kiểm tra và xác nhận trước khi lưu.':'MÔI TRƯỜNG THỬ. Có thể sửa dữ liệu thử, không ảnh hưởng dữ liệu thật. Kiểm tra và xác nhận trước khi lưu.'; }
  $('banner').classList.toggle('demo', state.config.demo); if (state.config.demo) $('banner').textContent = 'DỮ LIỆU THỬ — có thể chỉnh sửa và hoàn tác. Không ảnh hưởng cửa hàng thật.';
  $('login-form').hidden = state.config.demo; $('demo-login').hidden = !state.config.demo;
  $('login-help').textContent = state.config.demo ? 'Dữ liệu mẫu riêng, không đọc hoặc thay đổi dữ liệu kinh doanh thật.' : state.config.trustedDevices?'Thiết bị đã ghi nhớ: tự duy trì đăng nhập và gia hạn phiên. Chỉ đăng nhập lại khi chủ động đăng xuất, thiết bị bị thu hồi hoặc cần xác thực lại trước khi lưu. Thiết bị mới: nhập mã truy cập và chọn ghi nhớ nếu là máy cá nhân.':'Đăng nhập bằng tài khoản được cấp quyền quản trị hệ thống. Tải lại trang sẽ yêu cầu đăng nhập lại.';
  for(const [group,pages,advanced] of [['TỔNG QUAN',['overview','search','reports']],['NGHIỆP VỤ',['products','inventory','orders','quotes','payments','stockMoves','customers','suppliers','deliveries','payroll','accounts']],['CÔNG CỤ QUẢN TRỊ',['copy','transfer','compare','importPage','jobs','trash','doctor','audit','journal','backup']],['Công cụ nâng cao',['commands','inspector','audit','sync'],true]]){const section=node(advanced?'details':'div',undefined,advanced?'nav-group advanced-nav':'nav-group');section.append(node(advanced?'summary':'small',group,advanced?'advanced-label':'nav-label'));for(const page of pages){if(!labels[page]||(state.config.readOnly&&['copy','transfer','importPage','jobs','journal','backup','commands'].includes(page)))continue;const item=button('',()=>{state.page=page;return load();});item.dataset.page=page;item.append(navIcon(page),node('span',labels[page]));section.append(item);}$('nav').append(section);}
  initMobilePresentation();
  await restoreTabSession();
});


// Mobile presentation only. Existing navigation, data, selection and confirmation handlers are reused.
function initMobilePresentation(){
  const mobile=window.matchMedia('(max-width: 767px)');
  const shortcuts=[['overview','Tổng quan'],['products','Hàng'],['inventory','Kho'],['orders','Hóa đơn']];
  const extraIcons={search:'M10 3a7 7 0 1 0 0 14 7 7 0 0 0 0-14 M15 15l6 6',reports:'M3 21h18 M6 17V9 M12 17V3 M18 17v-6',suppliers:'M3 7h18v14H3z M3 7l3-4h12l3 4 M9 21v-7h6v7',transfer:'M3 7h18 M17 3l4 4-4 4 M21 17H3 M7 13l-4 4 4 4',compare:'M3 6h8v14H3z M13 3h8v14h-8z',importPage:'M12 3v12 M7 10l5 5 5-5 M4 16v5h16v-5',trash:'M4 7h16 M9 7V4h6v3 M6 7l1 13h10l1-13 M10 10v7 M14 10v7',more:'M4 12h1 M11 12h1 M18 12h1',reload:'M20 8a8 8 0 0 0-14-3L4 8 M4 3v5h5 M4 16a8 8 0 0 0 14 3l2-3 M20 21v-5h-5',logout:'M10 3H4v18h6 M9 12h12 M17 8l4 4-4 4',install:'M12 3v12 M7 10l5 5 5-5 M4 16v5h16v-5',trusted:'M12 22s8-4 8-11V5l-8-3-8 3v6c0 7 8 11 8 11z M9 12l2 2 4-5',close:'M6 6l12 12 M18 6L6 18',detail:'M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12z M12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6z'};
  Object.assign(navIcons,extraIcons);
  const source=$('nav'), bar=node('nav',undefined,'mobile-bottom-nav');bar.setAttribute('aria-label','Điều hướng nhanh điện thoại');
  const menu=node('dialog',undefined,'mobile-menu');menu.setAttribute('aria-labelledby','mobile-menu-title');
  const head=node('div',undefined,'mobile-menu-head'), title=node('h2','Chức năng quản trị');title.id='mobile-menu-title';
  const close=node('button');close.type='button';close.setAttribute('aria-label','Đóng menu');close.append(navIcon('close'));close.addEventListener('click',()=>menu.close());head.append(title,close);menu.append(head);
  const groups=node('div',undefined,'mobile-menu-groups');menu.append(groups);document.body.append(bar,menu);
  function link(page,label,action){const b=node('button');b.type='button';b.dataset.mobilePage=page;b.append(navIcon(page),node('span',label));b.addEventListener('click',action);return b;}
  const originals=new Map([...source.querySelectorAll('[data-page]')].map(b=>[b.dataset.page,b]));
  for(const [page,label] of shortcuts){if(originals.has(page))bar.append(link(page,label,()=>originals.get(page).click()));}
  const more=link('more','Thêm',()=>{if(!menu.open)menu.showModal();});more.setAttribute('aria-haspopup','dialog');bar.append(more);
  for(const section of source.children){const entries=[...section.querySelectorAll('[data-page]')];if(!entries.length)continue;const group=node('section',undefined,'mobile-menu-group');group.append(node('h3',section.firstElementChild.textContent));const grid=node('div',undefined,'mobile-menu-grid');for(const item of entries){const page=item.dataset.page;grid.append(link(page,labels[page],()=>{menu.close();item.click();}));}group.append(grid);groups.append(group);}
  for(const [id,icon] of [['install-app','install'],['reload','reload'],['trusted-manage','trusted'],['logout','logout']]){const b=$(id),text=b.textContent;b.setAttribute('aria-label',text);b.title=text;b.replaceChildren(navIcon(icon),node('span',text,'toolbar-caption'));b.classList.add('mobile-toolbar-action');}
  function sync(){const logged=$('login').hidden;document.body.classList.toggle('mobile-authenticated',logged);if(!logged&&menu.open)menu.close();const active=[...originals.values()].find(b=>b.getAttribute('aria-current')==='page')?.dataset.page;for(const b of document.querySelectorAll('[data-mobile-page]'))b.setAttribute('aria-current',b.dataset.mobilePage===active||(b===more&&active&&!shortcuts.some(([p])=>p===active))?'page':'false');}
  new MutationObserver(sync).observe($('login'),{attributes:true,attributeFilter:['hidden']});new MutationObserver(sync).observe(source,{subtree:true,attributes:true,attributeFilter:['aria-current']});mobile.addEventListener('change',()=>{if(!mobile.matches&&menu.open)menu.close();});sync();
  // Keep the original table DOM and all checkbox/action handlers. Only rectangular tables become cards.
  function decorate(t){const hs=t.tHead?.rows;if(!hs||hs.length!==1)return;const headers=[...hs[0].cells];const rows=[...t.tBodies].flatMap(b=>[...b.rows]);if(!headers.length||headers.some(c=>c.colSpan!==1||c.rowSpan!==1)||rows.some(r=>r.cells.length!==headers.length||[...r.cells].some(c=>c.colSpan!==1||c.rowSpan!==1))){t.classList.remove('mobile-record-table');return;}
    // Columns that stay in view while a wide table scrolls sideways.
    const nameAt=rows.length?[...rows[0].cells].findIndex(c=>c.classList.contains('name-cell')):-1;if(nameAt>=0)headers[nameAt].classList.add('pin-name');
    const last=headers.length-1;if(['Thao tác','Chi tiết'].includes(headers[last].textContent.trim()))for(const cell of [headers[last],...rows.map(r=>r.cells[last])])cell.classList.add('pin-end');
    const select=headers[0].querySelector('input[type=checkbox]');t.classList.add('mobile-record-table');t.classList.toggle('mobile-select-table',!!select);if(select)headers[0].classList.add('mobile-select-header');
    const short={'Tồn thực tế / Đã giữ / Có thể bán':'Tồn / Giữ / Có thể bán','Tiền đã thu trước hoàn tiền':'Đã thu (trước hoàn tiền)','Mã hàng (nếu có)':'Mã hàng','Tên / nội dung':'Nội dung'};
    for(const row of rows)for(const [i,cell] of [...row.cells].entries()){const label=headers[i].textContent.trim();cell.dataset.mobileLabel=short[label]??label;cell.classList.toggle('mobile-card-full',cell.classList.contains('name-cell')||label==='Thao tác'||label==='Chi tiết'||!!cell.querySelector('button'));if(i===0&&select){cell.dataset.mobileLabel='Chọn';cell.classList.add('mobile-row-select');}for(const b of cell.querySelectorAll('button.table-action')){if(!b.querySelector('.nav-icon')){const text=b.textContent;b.prepend(navIcon('detail'));b.setAttribute('aria-label',text);}}}
  }
  const pending=new Set();let queued=false;
  const addTables=n=>{if(n.nodeType!==1)return;const t=n.closest('table');if(t)pending.add(t);for(const table of n.querySelectorAll('table'))pending.add(table);};
  new MutationObserver(records=>{for(const r of records){addTables(r.target);for(const n of r.addedNodes)addTables(n);}if(!queued&&pending.size){queued=true;queueMicrotask(()=>{queued=false;const work=[...pending];pending.clear();for(const t of work)if(t.isConnected)decorate(t);});}}).observe(document.body,{childList:true,subtree:true});
  for(const t of document.querySelectorAll('table'))decorate(t);
}
