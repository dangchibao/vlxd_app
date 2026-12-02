import {productUnits,validReason} from './unit-edit.js';
import { createArgsEditor } from './form-ui.js';
import { entityNames, rowTitle, detailsFor, scanRows, formatValue, plainText } from './friendly-ui.js';
// The same console runs read-only against live data and writes only in isolated sandboxes.
export function adminUI({ state, $, node, button, card, api, run, selectedStore, showDetail, load, money, openRecord }) {
  let initialCommand = null;
  const writable = () => !state.config.readOnly;
  function input(label, value = '', multiline = false) {
    const wrap = node('label', label), element = document.createElement(multiline ? 'textarea' : 'input');
    element.value = value; element.setAttribute('aria-label', label); wrap.append(element); return { wrap, element };
  }
  const json = (container, value) => container.append(node('pre', JSON.stringify(value, null, 2)));
  function download(value, name) {
    const url = URL.createObjectURL(new Blob([JSON.stringify(value, null, 2)], { type: 'application/json' }));
    const anchor = node('a'); anchor.href = url; anchor.download = name; anchor.click(); setTimeout(() => URL.revokeObjectURL(url), 1000);
  }
  function openCommand(type, id, args, title, store) { if(store){state.store=store;$('store').value=store;} initialCommand = { type, id, args, title }; if ($('detail').open) $('detail').close(); state.page = 'commands'; return load(); }
  function rowActions(container, collection, row, store=selectedStore()) {
    if (!writable()) return;
    const types = { products: 'product.save', orders: 'order.metadata', customers: 'customer.save', deliveries: 'delivery.save', payroll: 'payroll.save' };
    const type = types[collection]; if (!type) return;
    const fields = { products: ['code', 'name', 'size', 'unit', 'secondaryUnit', 'ratio', 'price', 'supplier', 'minimum', 'note', 'images'], orders: ['customerName', 'customerPhone', 'customerAddress', 'note', 'soldAt'], customers: ['name', 'phone', 'address'], deliveries: ['orderId', 'driver', 'vehicle', 'address', 'fee', 'cost', 'note', 'images'], payroll: ['name','period','salary', 'advance'] };
    const panel = node('div', undefined, 'detail-actions');const extra=node('details',undefined,'technical');extra.append(node('summary','Thao tác nâng cao / ít dùng'));const extraActions=node('div',undefined,'detail-actions');extra.append(extraActions);
    const action = (label, command, args = {}, danger = false, advanced=false) => { const el = button(label, () => openCommand(command,row.id,typeof args==='function'?args():args,`${rowTitle(row)} — ${state.config.stores[store]}`,store));if(danger)el.classList.add('danger-outline');(advanced?extraActions:panel).append(el); };
    action('Chỉnh sửa thông tin',type,{...Object.fromEntries(fields[collection].filter(key=>Object.hasOwn(row,key)).map(key=>[key,row[key]])),...(collection==='products'?productUnits(row):{})},false,collection==='products'&&(row.deleted||row.archivedFromLists));
    if (collection === 'products') {
      action('Nhập lô hàng', 'stock.receive', ()=>({lotId: crypto.randomUUID(), date: new Date().toISOString()}),false,!!(row.deleted||row.archivedFromLists||row.active===false));
      action('Đính chính đơn vị', 'product.correctUnit', {...productUnits(row),price:row.price,lotQuantities:Object.fromEntries((row.lots??[]).map(lot=>[lot.id,lot.area]))},false,false);
      if (row.deleted || row.archivedFromLists || row.active===false) action('Khôi phục', 'product.restore');
      else action('Ngừng bán', 'product.archive');
      if (!row.deleted && !row.archivedFromLists) {action('Ẩn hàng hết tồn', 'product.hide',{},false,true);action('Xóa hàng chưa sử dụng', 'product.delete',{},true);}
      action('Xóa vĩnh viễn hàng chưa dùng', 'product.purge',{},true,true);
      for (const [index,lot] of (row.lots ?? []).entries()) {action(`Sửa lô ${lot.lotNumber??index+1} · ${formatValue('area',lot.area)} ${productUnits(row).unit}`, 'lot.correct', {lotId:lot.id,area:lot.area,cost:lot.cost,date:lot.date,...(Number.isSafeInteger(lot.initialArea)?{initialArea:lot.initialArea}:{})});if(lot.area>0&&!lot.adminVoided)action(`Hủy lô ${lot.lotNumber??index+1} nhập nhầm`,'lot.void',{lotId:lot.id},true);}
    }
    if (collection === 'orders' && ['Đã bán','Giữ hàng'].includes(row.status)) {
      action('Sửa hóa đơn gốc', 'order.amend', {lines:(row.lines??[]).map(line=>({productId:line.productId,area:line.area,basePrice:line.price,saleUnit:line.saleUnit??'',saleQuantity:line.saleQuantity??null,note:line.note??''})),ship:row.ship,discount:row.discount??0,customerId:row.customerId,customerName:row.customerName??'',customerPhone:row.customerPhone??'',customerAddress:row.customerAddress??'',soldAt:row.soldAt??row.at,note:row.note??''});
      action('Tạo chứng từ thay thế', 'order.replace', {lines:(row.lines??[]).map(line=>({productId:line.productId,area:line.area,basePrice:line.price,saleUnit:line.saleUnit??'',saleQuantity:line.saleQuantity??null,note:line.note??''})),ship:row.ship,discount:row.discount??0,hold:row.status==='Giữ hàng'},false,true);
      action('Hủy / trả hàng', 'order.cancel', {cashReturned:false,refundMethod:''},true);
      if(row.status==='Giữ hàng')action('Xuất đơn giữ', 'order.fulfil');
      action('Thu tiền', 'payment.receive', {});
      for(const payment of row.payments??[])if(!payment.voided)action(`Đính chính khoản thu ${money(payment.amount)}`, 'payment.correct', {paymentId:payment.id,amount:payment.amount});
    }
    if (collection === 'customers') {panel.append(button('Điều chỉnh công nợ',async()=>{const result=await api(`stores/${store}/overview`);const book=result.books?.[row.id];if(!book||!Number.isSafeInteger(book.receivable)||!Number.isSafeInteger(book.received))throw Error('Chưa xác định được số dư sổ khách từ domain; không tự suy.');return openCommand('debt.adjust',row.id,{receivable:book.receivable,received:book.received},rowTitle(row),store);}));action(row.active===false?'Khôi phục khách':'Ngừng dùng khách',row.active===false?'customer.restore':'customer.archive');action('Xóa khách chưa có chứng từ','customer.purge',{},true,true);}
    if(collection==='payroll'&&!row.adminVoided)action('Hủy bảng lương nhập nhầm','payroll.void',{},true);
    if (collection === 'deliveries' && row.status==='Đang giao') {action('Hoàn tất giao hàng','delivery.finish');action('Hủy giao hàng','delivery.cancel',{},true);}
    if(extraActions.childElementCount)container.append(panel,extra);else container.append(panel);
  }
  function presentPlan(container, plan, onSaved) {
    container.replaceChildren();const panel=card('Kiểm tra trước khi lưu','Chưa thay đổi dữ liệu. Hãy xem rõ số tiền, số lượng và các chứng từ chịu ảnh hưởng.');
    panel.append(node('p',`${Object.keys(plan.expected??{}).map(key=>state.config.stores[key]??key).join(' · ')} · ${plan.changes.length} mục sẽ thay đổi`,'summary-line'));
    for(const warning of plan.warnings??[])panel.append(node('p',plainText(warning),'muted'));
    const metadata=node('details',undefined,'technical');metadata.append(node('summary','Thông tin kế hoạch nâng cao'),node('p',plan.summary,'muted'),node('p',`Mã đối chiếu: ${plan.digest}`,'muted'));panel.append(metadata);
    if(plan.beforeBooks){const details=node('details');details.append(node('summary','Đối chiếu sổ công nợ trước và sau'));const before=plan.beforeBooks??{},after=plan.afterBooks??{};let n=0;const wrap=node('div',undefined,'table-wrap'),t=node('table'),head=node('tr');for(const label of ['Khách hàng','Phải thu trước','Phải thu sau','Đã thu trước','Đã thu sau'])head.append(node('th',label));const th=node('thead');th.append(head);t.append(th);const tb=node('tbody');for(const key of new Set([...Object.keys(before),...Object.keys(after)])){const a=before[key],b=after[key];if(JSON.stringify(a)===JSON.stringify(b))continue;const tr=node('tr');tr.append(node('td',a?.name??b?.name??plan.changes.find(c=>c.collection==='customers'&&c.id===key)?.after?.name??plan.changes.find(c=>c.collection==='orders'&&(c.after?.customerId===key||c.before?.customerId===key))?.after?.customerName??'Khách hàng liên quan'),node('td',money(a?.receivable)),node('td',money(b?.receivable)),node('td',money(a?.received)),node('td',money(b?.received)));tb.append(tr);n++;}t.append(tb);wrap.append(t);details.append(n?wrap:node('p','Không có thay đổi số dư được trả về.'));const raw=node('details',undefined,'technical');raw.append(node('summary','Dữ liệu sổ kỹ thuật'));json(raw,{before,after});details.append(raw);if(n)details.open=true;panel.append(details);}
    for(const change of plan.changes){const detail=node('details');const title=rowTitle(change.after??change.before??{},'Bản ghi liên quan');detail.append(node('summary',`${state.config.stores[change.store]??'Cửa hàng'} · ${entityNames[change.collection]??'Dữ liệu liên quan'} · ${title} · ${change.before===null?'Tạo mới':change.after===null?'Xóa':'Điều chỉnh'}`));detail.open=plan.changes.length<=3;const pair=node('div',undefined,'diff-pair');for(const [label,value,cls] of [['TRƯỚC',change.before,'diff-before'],['SAU',change.after,'diff-after']]){const side=node('div',undefined,cls);side.append(node('strong',label),value===null?node('p','Không có bản ghi'):detailsFor(node,value,change.collection));pair.append(side);}detail.append(pair);const raw=node('details',undefined,'technical');raw.append(node('summary','Thông tin đầy đủ / JSON kỹ thuật'));json(raw,{id:change.id,before:change.before,after:change.after});detail.append(raw);panel.append(detail);}
    const agree=document.createElement('input');agree.type='checkbox';const label=node('label',undefined,'check-confirm');label.append(agree,node('span','Tôi đã kiểm tra nội dung trước/sau và đồng ý lưu thay đổi vào dữ liệu thử.'));panel.append(label);
    const physical=plan.changes.some(change=>change.after===null);
    if(physical)label.querySelector('span').textContent='Tôi đã kiểm tra, hiểu rằng các bản ghi được chọn sẽ bị xóa vật lý trong dữ liệu thử và đồng ý thực hiện.';
    const submit=button('Xác nhận lưu thay đổi',async()=>{if(!agree.checked)throw Error('Hãy tích xác nhận sau khi kiểm tra dữ liệu.');submit.disabled=true;try{const receipt=await api(`admin/plans/${plan.id}/apply`,{digest:plan.digest,accepted:true});const success=card('Đã lưu thay đổi vào dữ liệu thử','Bản sao trước/sau và lịch sử sửa đổi đã được lưu.');const tech=node('details',undefined,'technical');tech.append(node('summary','Mã thao tác kỹ thuật'),node('p',receipt.id));success.append(button('Mở lịch sử sửa đổi',()=>{state.page='journal';return load();}),button('Tải lại trang đang xem',()=>load()),button('Về tổng quan',()=>{state.page='overview';return load();}),tech);container.replaceChildren(success);if(onSaved)onSaved();}finally{submit.disabled=!agree.checked;}});submit.classList.add('primary');submit.disabled=true;agree.addEventListener('change',()=>{submit.disabled=!agree.checked;});panel.append(submit);container.append(panel);
  }
  async function commands() {
    const request=state.request;const store = selectedStore(), panel = card('Chỉnh sửa dữ liệu', `Cửa hàng: ${state.config.stores[store]}. Mọi thay đổi cần xem trước, lý do và xác nhận. Chứng từ gốc được giữ lại khi thay thế.`);
    const type = document.createElement('select'); type.setAttribute('aria-label', 'Thao tác');
    for (const [value, label] of Object.entries(state.config.commands)) { const option = node('option', label); option.value = value; type.append(option); }
    const id = input('Mã dữ liệu nội bộ'), reason = input('Lý do điều chỉnh (bắt buộc)'), preview = node('div'), editorWrap = node('div');
    reason.element.maxLength=1000; const initial = initialCommand; initialCommand = null;
    let editor; let editVersion=0;
    const invalidate=()=>{ editVersion++; preview.replaceChildren(); };
    const choices={};if(['order.create','order.amend','order.replace'].includes(initial?.type)||initial?.type==='delivery.save'){const collection=['order.create','order.amend','order.replace'].includes(initial.type)?'products':'orders';const data=await scanRows(api,store,collection,{alive:()=>request===state.request,max:2000});if(!data)return;choices[['order.create','order.amend','order.replace'].includes(initial.type)?'productId':'orderId']=data.rows.filter(r=>!r.value.deleted&&!r.value.archivedFromLists).map(r=>({id:r.id,label:`${r.value.code??(collection==='orders'?r.id:'')} ${rowTitle(r.value)}`.trim()}));if(['order.create','order.amend','order.replace'].includes(initial.type)){const customers=await scanRows(api,store,'customers',{alive:()=>request===state.request,max:2000});if(!customers)return;choices.customerId=customers.rows.filter(r=>r.value.active!==false).map(r=>({id:r.id,label:rowTitle(r.value)}));}}
    const reset = (args) => { invalidate(); editor=createArgsEditor(type.value,args??{},invalidate,choices,!!initial?.title);editorWrap.replaceChildren(editor.root); };
    type.addEventListener('change',()=>reset({}));id.element.addEventListener('input',invalidate);reason.element.addEventListener('input',invalidate);
    if (initial) {type.value=initial.type;id.element.value=initial.id;reset(initial.args);}else reset({});
    const form = node('form', undefined, 'command-form'), selectLabel = node('label', 'Thao tác'); selectLabel.append(type);
    const submit = node('button', 'Xem trước thay đổi', 'primary'); submit.type = 'submit';
    const columns=node('div',undefined,'field-grid');if(initial?.title){const selected=node('div',undefined,'selected-record');selected.append(node('small','Đang xử lý'),node('strong',initial.title),node('span',state.config.commands[initial.type]??initial.type,'muted'));form.append(selected);const technical=node('details',undefined,'technical');technical.append(node('summary','Thông tin thao tác nâng cao'),selectLabel,id.wrap);type.disabled=id.element.readOnly=true;form.append(technical);columns.append(reason.wrap);}else columns.append(selectLabel,id.wrap,reason.wrap);form.append(columns,editorWrap,submit);
    form.addEventListener('submit', event => { event.preventDefault(); run(async () => { if(!validReason(reason.element.value))throw Error('Nhập lý do ít nhất 4 từ.');const version=++editVersion;preview.replaceChildren(); submit.disabled=true;try { const plan=await api('admin/preview',{store,commands:[{type:type.value,id:id.element.value.trim(),reason:reason.element.value,args:editor.read()}]}); if(version===editVersion&&preview.isConnected)presentPlan(preview,plan); }finally{submit.disabled=false;} }); });
    panel.append(form);if(request===state.request)$('content').append(panel, preview);
  }
  async function journal() {
    const request=state.request; const rows = await api('admin/operations'); if(request!==state.request)return; const panel = card('Nhật ký quản trị và hoàn tác', 'Chỉ hoàn tác nếu dữ liệu liên quan chưa thay đổi. Khoản thu được điều chỉnh bằng chứng từ, không xóa lịch sử.');
    for (const row of rows) {
      const item = card(plainText(row.summary).replace(/(?:backup|bản sao lưu) [0-9a-f-]{36}/gi,'bản sao lưu'), formatValue('at',row.at)), preview = node('div'), reason = input('Lý do hoàn tác');
      if(row.transfer || row.summary?.startsWith('Chuyển kho ')){item.append(node('p','Để chuyển lại hàng, tạo phiếu chuyển ngược từ lô nhận còn có thể chuyển.'),button('Mở chuyển hàng',()=>{state.page='transfer';return load();}),button('Xem bản lưu',async()=>showDetail('Chi tiết phiếu chuyển',{receipt:row,backup:await api(`admin/plans/${row.id}`)})));panel.append(item);continue;}
      if (row.jobId) {
        item.append(node('p', 'Đây là một lần sao chép danh mục. Hoàn tác tại trang tiến độ sao chép để giữ đúng thứ tự.', 'muted'), button('Xem chi tiết bản lưu', async () => showDetail('Chi tiết lần sửa đổi', { receipt: row, backup: await api(`admin/plans/${row.id}`) })), button('Mở tiến độ sao chép', () => { state.page = 'jobs'; return load(); }));
        panel.append(item); continue;
      }
      item.append(button('Xem chi tiết bản lưu', async () => showDetail('Chi tiết lần sửa đổi', { receipt: row, backup: await api(`admin/plans/${row.id}`) })), button('Tải bản trước/sau', async () => download(await api(`admin/plans/${row.id}`), `operation-${row.id}.json`)), reason.wrap,
        button('Xem trước hoàn tác', async () => presentPlan(preview, await api(`admin/undo/${row.id}`, { reason: reason.element.value }))), preview); panel.append(item);
    }
    if (!rows.length) panel.append(node('p', 'Chưa có thao tác quản trị.')); $('content').append(panel);
  }
  async function backups() {
    const request=state.request;const panel=card('Sao lưu và khôi phục dữ liệu thử','Bản sao dữ liệu được kiểm tra tính toàn vẹn. Không gồm tài khoản đăng nhập, quyền cửa hàng, ảnh lưu bên ngoài hoặc dữ liệu chưa đồng bộ trên thiết bị. Không ghi đè bản sao cũ lên giao dịch mới.');
    if(state.config.automaticBackup){const daily=card('Sao lưu tự động trên máy','Mỗi ngày khi server dữ liệu thử đang chạy; giữ tối đa 14 bản, không tự xóa bản cũ. Không sao lưu khi máy tắt.');const data=await api('admin/daily-backups');if(request!==state.request)return;const statuses={saved:'Đã tạo bản sao hôm nay',exists:'Đã có bản sao hôm nay',empty:'Chưa có dữ liệu thử đã lưu',full:'Đã đủ 14 bản — hãy lưu trữ bản cũ ngoài thư mục tự động',error:'Chưa sao lưu được — kiểm tra dung lượng và quyền ghi'};daily.append(node('p',statuses[data.last?.status]??'Đang kiểm tra sao lưu.'));for(const file of data.files)daily.append(button('Tải bản sao ngày '+file.slice(10,20),async()=>download(await api('admin/daily-backups/'+encodeURIComponent(file)),file)));panel.append(daily);}
    const create=async stores=>{const backup=await api('admin/backups',{stores});download(backup,`backup-${backup.id}.json`);await load();};
    panel.append(button('Sao lưu hai cửa hàng',()=>create(Object.keys(state.config.stores))));
    if(state.store!=='all')panel.append(button(`Sao lưu riêng ${state.config.stores[state.store]}`,()=>create([selectedStore()])));
    const file=document.createElement('input');file.type='file';file.accept='.json,application/json';file.setAttribute('aria-label','Nhập backup JSON');
    file.addEventListener('change',()=>run(async()=>{if(!file.files[0])return;if(file.files[0].size>8*1024*1024)throw new Error('Backup quá 8 MiB; cần chia nhỏ.');await api('admin/backups/import',{backup:JSON.parse(await file.files[0].text())});await load();}));const fileLabel=node('label','Nhập bản sao lưu để kiểm tra');fileLabel.append(file);panel.append(fileLabel);
    const rows=await api('admin/backups');if(request!==state.request)return;
    for(const row of rows){
      const item=card('Bản sao lưu',`${formatValue('at',row.at)} · ${(row.stores??[]).map(store=>state.config.stores[store]??store).join(' / ')}`),reason=input('Lý do phục hồi'),preview=node('div'),selection=node('div'),chosen=new Set();let backupData=null,selectionEpoch=0;
      const scope=document.createElement('select');scope.setAttribute('aria-label','Phạm vi phục hồi');for(const [value,text] of [['','Chọn phạm vi'],['all','Toàn bộ cửa hàng'],['selected','Chọn lọc bản ghi']]){const option=node('option',text);option.value=value;scope.append(option);}const scopeLabel=node('label','Phạm vi phục hồi');scopeLabel.append(scope);
      const collection=document.createElement('select');collection.setAttribute('aria-label','Loại dữ liệu phục hồi');for(const [value,text] of [['','Chọn loại dữ liệu'],...Object.entries({...state.config.collections}).filter(([k])=>!['audit','requests'].includes(k))]){const option=node('option',text);option.value=value;collection.append(option);}const collectionLabel=node('label','Loại dữ liệu chọn lọc');collectionLabel.append(collection);
      const store=document.createElement('select');store.setAttribute('aria-label','Cửa hàng đích phục hồi');for(const [value,text] of [['','Chọn cửa hàng đích'],...Object.entries(state.config.stores).filter(([key])=>(row.stores??Object.keys(state.config.stores)).includes(key))]){const option=node('option',text);option.value=value;store.append(option);}if(state.store!=='all'&&(row.stores??[]).includes(state.store))store.value=state.store;const storeLabel=node('label','Cửa hàng đích');storeLabel.append(store);
      let version=0;const invalidate=()=>{version++;preview.replaceChildren();};
      const updateSelection=async()=>{const current=++selectionEpoch;chosen.clear();invalidate();selection.replaceChildren();collectionLabel.hidden=scope.value!=='selected';selection.hidden=scope.value!=='selected';if(scope.value!=='selected'){collection.value='';return;}if(!store.value||!collection.value)return;selection.append(node('p','Đang đọc bản sao lưu…'));backupData??=await api(`admin/backups/${row.id}`);if(current!==selectionEpoch||request!==state.request)return;const list=backupData.stores?.[store.value]?.data?.[collection.value];if(!Array.isArray(list))throw Error('Bản sao không có dữ liệu này.');const search=document.createElement('input');search.type='search';search.placeholder='Tìm tên hoặc mã hàng/hóa đơn';const box=node('div',undefined,'checks restore-list'),counter=node('p','','muted');const render=()=>{box.replaceChildren();const q=search.value.toLocaleLowerCase('vi');const found=list.filter(v=>`${rowTitle(v)} ${v.code??''} ${v.id??''}`.toLocaleLowerCase('vi').includes(q));for(const value of found.slice(0,200)){const label=node('label'),check=document.createElement('input');check.type='checkbox';check.checked=chosen.has(value.id);check.onchange=()=>{if(check.checked&&chosen.size>=180){check.checked=false;return;}check.checked?chosen.add(value.id):chosen.delete(value.id);counter.textContent=`Đã chọn ${chosen.size} / tối đa 180 bản ghi`;invalidate();};label.append(check,node('span',`${rowTitle(value)}${value.code?' · '+value.code:''}`));box.append(label);}counter.textContent=`Đã chọn ${chosen.size} / tối đa 180 · hiển thị ${Math.min(found.length,200)} / ${found.length}`;};search.oninput=render;selection.replaceChildren(search,counter,box);render();};
      scope.addEventListener('change',()=>run(updateSelection));store.addEventListener('change',()=>run(updateSelection));collection.addEventListener('change',()=>run(updateSelection));reason.element.addEventListener('input',invalidate);collectionLabel.hidden=selection.hidden=true;
      const form=node('div',undefined,'field-grid');form.append(storeLabel,scopeLabel,collectionLabel,reason.wrap);const apply=button('Xem trước phục hồi',async()=>{const current=++version;preview.replaceChildren();if(!store.value||!scope.value)throw Error('Chọn rõ cửa hàng đích và phạm vi phục hồi.');const ids=[...chosen];if(scope.value==='selected'&&(!collection.value||!ids.length))throw Error('Chọn ít nhất một bản ghi từ bản sao.');apply.disabled=true;try{const plan=await api('admin/restore',{backupId:row.id,store:store.value,reason:reason.element.value,...(scope.value==='selected'?{collection:collection.value,ids}:{})});if(current===version&&preview.isConnected)presentPlan(preview,plan);}finally{apply.disabled=false;}});apply.classList.add('primary');
      item.append(button('Tải bản sao lưu',async()=>download(await api(`admin/backups/${row.id}`),`backup-${row.id}.json`)),form,selection,apply,preview);const technical=node('details',undefined,'technical');technical.append(node('summary','Mã bản sao và đối chiếu'),node('p',`${row.id} · ${row.sha256??''}`));item.append(technical);panel.append(item);
    }
    if(!rows.length)panel.append(node('p','Chưa có bản sao lưu. Tạo bản sao trước khi điều chỉnh dữ liệu.','muted'));if(request===state.request)$('content').append(panel);
  }
  async function jobs() {
    const request=state.request; const panel = card('Tiến độ sao chép', 'Có thể tiếp tục sau khi tải lại trang. Không chuyển tồn hoặc hóa đơn. Có thể hoàn tác lần lượt từ nhóm cuối nếu cửa hàng nhận chưa có thay đổi mới.');
    for (const row of await api('admin/jobs')) {
      const job = await api(`admin/jobs/${row.id}`), item = card(`${state.config.stores[job.source]} → ${state.config.stores[job.target]}`, `${({ready:'Đang chờ',done:'Hoàn tất',rolledback:'Đã hoàn tác'})[job.status]??job.status} · ${job.cursor}/${job.ids.length} sản phẩm`);
      item.append(button('Chi tiết kỹ thuật của lần sao chép', () => showDetail('Chi tiết lần sao chép', job)));
      const progress=node('progress');progress.max=job.ids.length;progress.value=job.cursor;progress.setAttribute('aria-label','Tiến độ sao chép');const checkpoint=node('p',`${job.cursor} / ${job.ids.length} sản phẩm đã xử lý`,'muted');item.append(progress,checkpoint);
      if (job.status === 'ready') {
        let busy=false;
        const execute=async limit=>{if(busy)return;busy=true;one.disabled=many.disabled=true;let current=job;try{for(let n=0;n<limit&&current.status==='ready'&&request===state.request;n++){const value=await api(`admin/jobs/${current.id}/step`,{cursor:current.cursor});current=value.job;progress.value=current.cursor;checkpoint.textContent=`${current.cursor} / ${current.ids.length} sản phẩm đã xử lý`;}if(request===state.request){if(current.status==='done')messageDone('Đã hoàn tất sao chép hàng hóa.');await load();}}finally{busy=false;one.disabled=many.disabled=false;}};
        const one=button('Sao chép nhóm tiếp theo',()=>execute(1)),many=button('Chạy tiếp (tối đa 10 nhóm)',()=>execute(10));many.classList.add('primary');item.append(one,many);
      }
      if ((job.operationIds?.length ?? 0) > 0 && job.status !== 'rolledback') {
        const reason = input('Lý do hoàn tác lần sao chép'); const check=document.createElement('input');check.type='checkbox';const ack=node('label',undefined,'check-confirm');ack.append(check,node('span','Tôi đồng ý hoàn tác nhóm đã chọn.'));item.append(reason.wrap,ack, button('Hoàn tác nhóm cuối', async () => { if(!check.checked)throw Error('Hãy tích xác nhận.');if (!validReason(reason.element.value)) throw new Error('Cần lý do ít nhất 4 từ.'); await api(`admin/jobs/${job.id}/rollback`, { reason: reason.element.value, index: job.rollbackIndex ?? job.operationIds.length - 1, accepted:true }); await load(); }));
      } panel.append(item);
    } if(request===state.request)$('content').append(panel);
  }
  function messageDone(text) { $('banner').textContent = text + ' Dữ liệu thử; dữ liệu thật không bị thay đổi.'; }
  function copyControl(panel, selection) {
    if (!writable()) return;
    const reason=input('Lý do sao chép');const confirmation=document.createElement('input');confirmation.type='checkbox';const agree=node('label',undefined,'check-confirm');agree.append(confirmation,node('span','Tôi đồng ý với kết quả xem trước và muốn bắt đầu sao chép.'));
    const progress=node('div',undefined,'copy-execution');let job=null,busy=false;const request=state.request;
    const alive=()=>request===state.request&&panel.isConnected;
    const showProgress=(text)=>{progress.replaceChildren(node('p',text,'muted'));if(job){const meter=node('progress');meter.max=job.ids.length;meter.value=job.cursor;meter.setAttribute('aria-label','Tiến độ sao chép');progress.append(meter);}};
    const submit=button('Xác nhận và bắt đầu sao chép',async()=>{
      if(busy||job)return;if(!confirmation.checked)throw new Error('Hãy xác nhận kết quả đã xem.');if(!validReason(reason.element.value))throw Error('Nhập lý do sao chép ít nhất 4 từ.');
      busy=true;submit.disabled=reason.element.disabled=confirmation.disabled=true;
      try{
        showProgress('Đang chuẩn bị lần sao chép…');job=await api('admin/jobs',{...selection,chunkSize:10,reason:reason.element.value,accepted:true});
        for(let step=0;step<10&&job.status==='ready'&&alive();step++){showProgress(`Đang sao chép: ${job.cursor} / ${job.ids.length} hàng đã xử lý`);job=(await api(`admin/jobs/${job.id}/step`,{cursor:job.cursor})).job;}
        if(alive()){showProgress(job.status==='done'?`Đã sao chép xong: ${job.cursor} / ${job.ids.length} hàng đã xử lý.`:`Đã xử lý ${job.cursor} / ${job.ids.length} hàng. Có thể tiếp tục ở trang tiến độ.`);progress.append(button('Mở tiến độ sao chép',()=>{state.page='jobs';return load();}));}
      }catch(error){if(alive()){showProgress(job?'Lần sao chép đã được tạo. Mở tiến độ để kiểm tra và tiếp tục đúng vị trí.':'Chưa xác nhận được lần sao chép. Giữ nguyên nội dung và thử lại hoặc kiểm tra tiến độ.');progress.append(button('Kiểm tra tiến độ sao chép',()=>{state.page='jobs';return load();}));}throw error;}
      finally{busy=false;if(!job){reason.element.disabled=confirmation.disabled=false;submit.disabled=!confirmation.checked;}}
    });submit.classList.add('primary');submit.disabled=true;confirmation.onchange=()=>submit.disabled=busy||!confirmation.checked;panel.append(reason.wrap,agree,submit,progress);
  }
  async function doctor() {
    const request=state.request;const result = await api(`admin/doctor?store=${selectedStore()}`);if(request!==state.request)return;const panel = card('Kiểm tra dữ liệu', result.scope);
    panel.append(node('p', result.issues.length ? `${result.issues.length} vấn đề cần đối chiếu` : 'Không phát hiện lỗi trong phạm vi validation hiện tại.'));
    for(const issue of result.issues){const item=node('div',undefined,'issue-row');item.append(node('p',`${entityNames[issue.collection]??'Hệ thống'}: ${plainText(issue.message)}`,'error'));if(['products','orders','customers','deliveries'].includes(issue.collection))item.append(button('Mở dữ liệu cần sửa',()=>openRecord(selectedStore(),issue.collection,issue.id,request)));const d=node('details',undefined,'technical');d.append(node('summary','Mã bản ghi kỹ thuật'),node('p',issue.id));item.append(d);panel.append(item);}
    panel.append(button('Kiểm tra và sửa số lượng đang giữ theo hóa đơn', () => openCommand('doctor.reservations', selectedStore(), {}))); $('content').append(panel);
  }
  return { rowActions, copyControl, openCommand, presentPlan, render: async page => {
    if (!writable()) return false;
    const renderers = { commands, journal, backup: backups, jobs, doctor };
    if (!renderers[page]) return false; await renderers[page](); return true;
  } };
}
