import {productUnits,validReason,lotTotals,debtBalance} from './unit-edit.js';
import { createArgsEditor } from './form-ui.js';
import { entityNames, rowTitle, detailsFor, scanRows, formatValue, plainText } from './friendly-ui.js';
export function reviewChanges(plan, stores, money) {
  const rows = [];
  const add = (scope, label, before, after) => {
    if (before !== after) rows.push({scope, label, before, after});
  };
  const stockText = (record, amount) =>
    `${formatValue('area', amount)} ${productUnits(record).unit}`;
  for (const change of plan.changes) {
    const {before, after, collection, store} = change;
    if (!before || !after) continue;
    const scope = `${stores[store] ?? store} · ${rowTitle(after)}`;
    if (collection === 'orders') {
      for (const [field, label] of [
        ['total', 'Tổng hóa đơn'],
        ['ship', 'Phí giao hàng'],
        ['discount', 'Giảm giá'],
      ]) {
        add(scope, label, money(before[field]), money(after[field]));
      }
    }
    if (collection === 'products') {
      const oldStock = lotTotals(before);
      const newStock = lotTotals(after);
      if (oldStock && newStock) {
        add(scope, 'Có thể bán', stockText(before, oldStock.available),
          stockText(after, newStock.available));
      }
      add(scope, 'Giá bán', money(before.price), money(after.price));
    }
  }
  const before = plan.beforeBooks ?? {};
  const after = plan.afterBooks ?? {};
  for (const id of new Set([...Object.keys(before), ...Object.keys(after)])) {
    const oldDebt = debtBalance(before[id]);
    const newDebt = debtBalance(after[id]);
    if (oldDebt === newDebt) continue;
    const name = after[id]?.name ?? before[id]?.name ??
      plan.changes.find(change => change.collection === 'customers' && change.id === id)?.after?.name ??
      plan.changes.find(change => change.collection === 'orders' && change.after?.customerId === id)?.after?.customerName ??
      'Khách hàng liên quan';
    add(name, 'Còn nợ của khách', money(oldDebt), money(newDebt));
  }
  return rows;
}

// The same console runs read-only against live data and writes only in isolated sandboxes.
export function adminUI({ state, $, node, button, card, api, run, selectedStore, showDetail, load, money, openRecord, openScreen, saved }) {
  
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
  async function openCommand(type,id,args,title,store=selectedStore()) {
    const target=node('div');const stage=openScreen(state.config.commands[type]??'Chỉnh sửa dữ liệu',target,{step:'Bước 2 · Chỉnh sửa',store:state.config.stores[store]??store});
    await commands(target,{type,id,args,title:title??state.config.commands[type]??'Thao tác quản trị'},store);
  }
  function rowActions(container, collection, row, store=selectedStore()) {
    if (!writable()) return;
    if(collection==='businessEntries'){
      const available=state.config.commands;
      const date=new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Ho_Chi_Minh'}).format(new Date());
      const open=(label,type,args)=>{if(available[type])container.append(button(label,()=>openCommand(type,crypto.randomUUID(),args,row.label??label,store)));};
      if(row.kind==='supplierBill'){
        open('Trả hàng theo phiếu nhập','business.supplierReturn',{billId:row.id,credit:0,refund:0,method:'none',date});
        open('Ghi trả nhà cung cấp','business.supplierPay',{ref:row.id,label:row.label,method:'cash',note:'',date});
        open('Đặt hạn thanh toán','business.supplierDueDate',{ref:row.id,label:row.label,amount:0,method:'none',date});
      }
      if(['fundTransfer','otherIncome','otherExpense','capitalIn','capitalOut'].includes(row.kind)){
        open('Lập chứng từ hủy','business.financeReverse',{ref:row.id,label:'Hủy giao dịch quỹ',amount:row.amount,method:row.method,note:'',date});
      }
      if(['quote','quoteRevision'].includes(row.kind)){
        let snapshot;
        try{snapshot=JSON.parse(row.note);}catch{}
        const rows=snapshot?.lines;
        if(snapshot?.archived!==true&&Array.isArray(rows)&&rows.length&&rows.every(line=>typeof line?.productId==='string'&&Number.isSafeInteger(line.area)&&Number.isSafeInteger(line.price))){
          open('Lập đơn từ báo giá','order.create',{
            lines:rows.map(line=>({productId:line.productId,area:line.area,basePrice:line.price,saleUnit:line.unit??'',saleQuantity:line.quantity??null,note:line.lineNote??''})),
            customerId:snapshot.customerId??'', ship:snapshot.shipping??0, discount:snapshot.discount??0, paid:0, hold:false,allowNegative:false,
            sourceQuoteId:row.kind==='quote'?row.id:row.ref,sourceQuoteEventId:row.id
          });
        }
      }
      return;
    }
    const types = { products: 'product.save', orders: 'order.metadata', customers: 'customer.save', deliveries: 'delivery.save', payroll: 'payroll.save' };
    const type = types[collection]; if (!type) return;
    const fields = { products: ['code', 'name', 'size', 'unit', 'secondaryUnit', 'ratio', 'price', 'supplier', 'minimum', 'note', 'images'], orders: ['customerName', 'customerPhone', 'customerAddress', 'note', 'soldAt'], customers: ['name', 'phone', 'address'], deliveries: ['orderId', 'driver', 'vehicle', 'address', 'fee', 'cost', 'note', 'images', 'status'], payroll: ['name','period','salary', 'advance'] };
    const panel = node('div', undefined, 'detail-actions');const extra=node('details',undefined,'technical');extra.append(node('summary','Thao tác nâng cao / ít dùng'));const extraActions=node('div',undefined,'detail-actions');extra.append(extraActions);
    const action = (label, command, args = {}, danger = false, advanced=false) => { const el = button(label, () => openCommand(command,row.id,typeof args==='function'?args():args,`${rowTitle(row)} — ${state.config.stores[store]}`,store));if(danger)el.classList.add('danger-outline');(advanced?extraActions:panel).append(el);return el; };
    action('Chỉnh sửa thông tin',type,{...Object.fromEntries(fields[collection].filter(key=>Object.hasOwn(row,key)).map(key=>[key,row[key]])),...(collection==='products'?productUnits(row):{})},false,collection==='products'&&(row.deleted||row.archivedFromLists));
    if (collection === 'products') {
      if(state.config.commands['product.save']&&!row.deleted&&!row.archivedFromLists&&row.active!==false){
        const fieldsToCopy=['name','size','price','supplier','minimum','note','images'];
        const args=Object.fromEntries(fieldsToCopy.filter(key=>Object.hasOwn(row,key)).map(key=>[key,row[key]]));
        panel.append(button('Nhân bản hàng hóa',()=>openCommand('product.save',crypto.randomUUID(),
          {...args,...productUnits(row),code:''},`Nhân bản ${rowTitle(row)} · Nhập mã hàng mới`,store)));
      }
      if(state.config.commands['business.productGroup'])panel.append(button('Đổi nhóm hàng',()=>openCommand('business.productGroup',crypto.randomUUID(),{
        ref:row.id,label:'Đổi nhóm hàng',amount:0,method:'none',note:'',date:new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Ho_Chi_Minh'}).format(new Date())
      },rowTitle(row),store)));
      action('Nhập lô hàng', 'stock.receive', ()=>({lotId: crypto.randomUUID(), date: new Date().toISOString()}),false,!!(row.deleted||row.archivedFromLists||row.active===false));
      action('Đính chính đơn vị', 'product.correctUnit', {...productUnits(row),price:row.price,lotQuantities:Object.fromEntries((row.lots??[]).map(lot=>[lot.id,lot.area]))},false,false);
      if (row.deleted || row.archivedFromLists || row.active===false) action('Khôi phục', 'product.restore');
      else action('Ngừng bán', 'product.archive');
      if (!row.deleted) {action('Ẩn hàng', 'product.hide',{},false,true);action('Xóa hàng', 'product.delete',{},true);}
      action('Xóa vĩnh viễn hàng chưa dùng', 'product.purge',{},true,true);
      action('Xóa hàng + toàn bộ hóa đơn có hàng này', 'product.purgeCascade',{},true,true);
      const lotTable=container.querySelector('table[data-collection="lots"]');
      lotTable?.querySelector('thead tr')?.append(node('th','Thao tác'));
      const lotRows=lotTable?.querySelectorAll('tbody tr');
      for(const [index,lot] of (row.lots??[]).entries()){
        const tr=lotRows?.[index],cell=node('td',undefined,'lot-actions'),number=lot.lotNumber??index+1;
        const edit=action(`Sửa lô ${number}`,'lot.correct',{lotId:lot.id,area:lot.area,cost:lot.cost,date:lot.date,...(Number.isSafeInteger(lot.initialArea)?{initialArea:lot.initialArea}:{})});
        const cancel=action(`Hủy lô ${number} nhập nhầm`,'lot.void',{lotId:lot.id},true);
        if(!tr)continue;
        cell.append(edit,action('Đính chính lượng nhập gốc','lot.receiptCorrect',{lotId:lot.id,initialArea:lot.initialArea??lot.area}),
          action('Đính chính giá vốn lịch sử','lot.historicalCost',{lotId:lot.id,cost:lot.cost}),cancel);
        if(state.config.commands['business.stockCount']&&!row.deleted&&!lot.adminVoided&&Number.isSafeInteger(lot.area)&&lot.area>=0){
          const quantityUnit=productUnits(row).unit;
          const count=(label,damage)=>button(label,()=>openCommand('business.stockCount',crypto.randomUUID(),
            {productId:row.id,lotId:lot.id,expected:lot.area,damage},
            `${label} · ${rowTitle(row)} · Lô ${number} (${quantityUnit})`,store));
          cell.append(count('Kiểm kê',false));
          if(Number.isSafeInteger(lot.reserved)&&lot.area>lot.reserved)cell.append(count('Ghi hàng hỏng',true));
        }
        tr.append(cell);
      }
    }
    if (collection === 'orders') {
      action('Sửa hóa đơn gốc', 'order.amend', {lines:(row.lines??[]).map(line=>({productId:line.productId,area:line.area,basePrice:line.price,saleUnit:line.saleUnit??'',saleQuantity:line.saleQuantity??null,note:line.note??''})),ship:row.ship,discount:row.discount??0,status:row.status,customerId:row.customerId,customerName:row.customerName??'',customerPhone:row.customerPhone??'',customerAddress:row.customerAddress??'',soldAt:row.soldAt??row.at,note:row.note??''});
      if(['Đã bán','Giữ hàng'].includes(row.status)) action('Tạo chứng từ thay thế', 'order.replace', {lines:(row.lines??[]).map(line=>({productId:line.productId,area:line.area,basePrice:line.price,saleUnit:line.saleUnit??'',saleQuantity:line.saleQuantity??null,note:line.note??''})),ship:row.ship,discount:row.discount??0,hold:row.status==='Giữ hàng'},false,true);
      action('Xóa hóa đơn', 'order.delete', {}, true);
      action('Xóa vĩnh viễn hóa đơn và chuyến giao', 'order.purge', {}, true);
      action('Lập phiếu chi hoàn tiền','order.refundIssue');
      action('Đính chính tổng tiền hoàn cũ','order.refundCorrect',{refund:row.refund??0,refundMethod:row.refundMethod??''},false,true);
      panel.append(button('Xem phiếu chi', async()=>{
        const {rows,legacyAmount}=await api(`admin/refund-vouchers/${encodeURIComponent(row.id)}?store=${encodeURIComponent(store)}`);
        const list=node('div');
        if(legacyAmount>0)list.append(node('p',`Tiền hoàn lũy kế cũ: ${money(legacyAmount)}. Không có chi tiết từng phiếu.`));
        if(legacyAmount<0)list.append(node('p','Tổng phiếu chi vượt số hoàn trên đơn. Cần đối chiếu dữ liệu.','error'));
        if(!rows.length)list.append(node('p','Chưa có phiếu chi hoàn tiền.'));
        for(const voucher of rows){
          const entry=node('section',undefined,'card');
          entry.append(node('h3',`${voucher.date} · ${money(voucher.amount)}`),
            node('p',`${voucher.id} · ${voucher.beneficiary} · ${voucher.method}`),node('p',voucher.reason));
          if(voucher.voided)entry.append(node('p',`Đã hủy · ${voucher.voidReason}`));
          else entry.append(button('Hủy phiếu ghi nhầm',()=>openCommand('order.refundVoid',row.id,{voucherId:voucher.id},voucher.id,store)));
          list.append(entry);
        }
        openScreen(`Phiếu chi · ${rowTitle(row)}`,list);
      }));
      if(['Đã bán','Giữ hàng'].includes(row.status)) action('Hủy / trả hàng', 'order.cancel', {cashReturned:false,refundMethod:''},true);
      if(row.status==='Giữ hàng')action('Xuất đơn giữ', 'order.fulfil');
      if(['Đã bán','Giữ hàng'].includes(row.status)) action('Ghi khoản tiền thực thu', 'payment.receive', {});
      for(const payment of row.payments??[]){if(!payment.voided)action(`Đính chính / xóa khoản thu ${money(payment.amount)}`, 'payment.correct', {paymentId:payment.id,amount:payment.amount});action(`Sửa khoản thu và tiền hoàn ${money(payment.amount)}`,'payment.reconcile',{paymentId:payment.id,amount:payment.amount,voided:!!payment.voided,refund:row.refund??0,refundMethod:row.refundMethod??''});action(`Xóa vĩnh viễn khoản thu ${money(payment.amount)}`,'payment.purge',{paymentId:payment.id,refund:row.refund??0,refundMethod:row.refundMethod??''},true,true);}
    }
    if (collection === 'customers') {panel.append(button('Điều chỉnh công nợ',async()=>{const result=await api(`stores/${store}/overview`);const book=result.books?.[row.id];if(!book||!Number.isSafeInteger(book.receivable)||!Number.isSafeInteger(book.received))throw Error('Chưa xác định được số dư sổ khách từ domain; không tự suy.');return openCommand('debt.adjust',row.id,{receivable:book.receivable,received:book.received},rowTitle(row),store);}));action(row.active===false?'Khôi phục khách':'Ngừng dùng khách',row.active===false?'customer.restore':'customer.archive');action('Xóa khách','customer.delete',{},true);action('Xóa vật lý khách chưa có chứng từ','customer.purge',{},true,true);action('Xóa vĩnh viễn khách (giữ hóa đơn, bỏ liên kết)','customer.purgeDetach',{},true,true);}
    if(collection==='payroll')action('Xóa vĩnh viễn bảng lương','payroll.purge',{},true,true);
    if(collection==='payroll'&&!row.adminVoided)action('Hủy bảng lương nhập nhầm','payroll.void',{},true);
    if (collection === 'deliveries') {action('Hoàn tất giao hàng','delivery.finish');action('Mở lại chuyến','delivery.reopen');action('Xóa chuyến giao','delivery.delete',{},true);action('Xóa vĩnh viễn chuyến giao','delivery.purge',{},true);}
    if(extraActions.childElementCount)container.append(panel,extra);else container.append(panel);
  }
  function presentPlan(container, plan, onSaved) {
    container.replaceChildren();
    const storeNames = Object.keys(plan.expected ?? {}).map(key => state.config.stores[key] ?? key);
    const scope = plan.transfer
      ? `${state.config.stores[plan.transfer.source] ?? plan.transfer.source} → ${state.config.stores[plan.transfer.target] ?? plan.transfer.target}`
      : storeNames.join(' · ');
    const panel = card('Thay đổi dự kiến', 'Chưa lưu dữ liệu.');
    if (plan.transfer) {
      const {name, quantity, unit} = plan.transfer;
      panel.append(node('p', `${name} · ${formatValue('area', quantity)} ${unit}`, 'summary-line'));
    }
    const values = reviewChanges(plan, state.config.stores, money);
    if (values.length) {
      const list = node('div', undefined, 'review-changes');
      for (const row of values) {
        const item = node('div', undefined, 'review-change');
        item.append(
          node('strong', row.label),
          node('small', row.scope, 'muted'),
          node('span', `${row.before} → ${row.after}`, 'review-values'),
        );
        list.append(item);
      }
      panel.append(list);
    }
    panel.append(node('p', `${plan.changes.length} mục liên quan`, 'summary-line'));
    for(const warning of plan.warnings??[])panel.append(node('p',plainText(warning),'muted'));
    const metadata=node('details',undefined,'technical');metadata.append(node('summary','Thông tin kế hoạch nâng cao'),node('p',plan.summary,'muted'),node('p',`Mã đối chiếu: ${plan.digest}`,'muted'));panel.append(metadata);
    if(plan.beforeBooks){const details=node('details');details.append(node('summary','Đối chiếu sổ công nợ trước và sau'));const before=plan.beforeBooks??{},after=plan.afterBooks??{};let n=0;const wrap=node('div',undefined,'table-wrap'),t=node('table'),head=node('tr');for(const label of ['Khách hàng','Phải thu trước','Phải thu sau','Đã thu trước','Đã thu sau','Còn nợ trước','Còn nợ sau','Chênh lệch nợ'])head.append(node('th',label));const th=node('thead');th.append(head);t.append(th);const tb=node('tbody');for(const key of new Set([...Object.keys(before),...Object.keys(after)])){const a=before[key],b=after[key];if(JSON.stringify(a)===JSON.stringify(b))continue;const tr=node('tr');tr.append(node('td',a?.name??b?.name??plan.changes.find(c=>c.collection==='customers'&&c.id===key)?.after?.name??plan.changes.find(c=>c.collection==='orders'&&(c.after?.customerId===key||c.before?.customerId===key))?.after?.customerName??'Khách hàng liên quan'),node('td',money(a?.receivable)),node('td',money(b?.receivable)),node('td',money(a?.received)),node('td',money(b?.received)),node('td',money(debtBalance(a))),node('td',money(debtBalance(b))),node('td',money(debtBalance(a)!==null&&debtBalance(b)!==null?debtBalance(b)-debtBalance(a):null)));tb.append(tr);n++;}t.append(tb);wrap.append(t);details.append(n?wrap:node('p','Không có thay đổi số dư được trả về.'));const raw=node('details',undefined,'technical');raw.append(node('summary','Dữ liệu sổ kỹ thuật'));json(raw,{before,after});details.append(raw);panel.append(details);}
    const stocks=plan.changes.filter(c=>c.collection==='products'&&lotTotals(c.before)&&lotTotals(c.after)&&lotTotals(c.before).stock!==lotTotals(c.after).stock);if(stocks.length){const wrap=node('div',undefined,'table-wrap'),table=node('table'),head=node('tr'),body=node('tbody');for(const label of ['Hàng hóa','Tồn trước','Tồn sau','Chênh lệch tồn'])head.append(node('th',label));const th=node('thead');th.append(head);table.append(th);for(const c of stocks){const a=lotTotals(c.before),b=lotTotals(c.after),u=productUnits(c.after).unit,tr=node('tr');tr.append(node('td',rowTitle(c.after)),node('td',formatValue('area',a.stock)+' '+productUnits(c.before).unit),node('td',formatValue('area',b.stock)+' '+u),node('td',productUnits(c.before).unit===u?((b.stock>a.stock?'+':'')+new Intl.NumberFormat('vi-VN',{maximumFractionDigits:4}).format((b.stock-a.stock)/10000)+' '+u):'Đổi đơn vị — xem chi tiết'));body.append(tr);}table.append(body);wrap.append(table);panel.append(node('h4','Đối chiếu tồn kho trước và sau'),wrap);}
    for(const change of plan.changes){const detail=node('details');const title=rowTitle(change.after??change.before??{},'Bản ghi liên quan');detail.append(node('summary',`${state.config.stores[change.store]??'Cửa hàng'} · ${entityNames[change.collection]??'Dữ liệu liên quan'} · ${title} · ${change.before===null?'Tạo mới':change.after===null?'Xóa':'Điều chỉnh'}`));const pair=node('div',undefined,'diff-pair');for(const [label,value,cls] of [['TRƯỚC',change.before,'diff-before'],['SAU',change.after,'diff-after']]){const side=node('div',undefined,cls);side.append(node('strong',label),value===null?node('p','Không có bản ghi'):detailsFor(node,value,change.collection));pair.append(side);}detail.append(pair);const raw=node('details',undefined,'technical');raw.append(node('summary','Thông tin đầy đủ / JSON kỹ thuật'));json(raw,{id:change.id,before:change.before,after:change.after});detail.append(raw);panel.append(detail);}
    const agree = document.createElement('input');
    agree.type = 'checkbox';
    const label = node('label', undefined, 'check-confirm');
    const physical = plan.changes.some(change => change.after === null);
    label.append(agree, node('span', physical ? 'Tôi xác nhận xóa vĩnh viễn.' : 'Tôi đã kiểm tra thay đổi.'));
    let outdated = false;
    const submit = button(scope ? `Xác nhận lưu · ${scope}` : 'Xác nhận lưu', async () => {
      if (!agree.checked || submit.disabled) return;
      submit.disabled = agree.disabled = true;
      stage.lock(true);
      try {
        await api(`admin/plans/${plan.id}/apply`, {digest:plan.digest, accepted:true});
        onSaved?.();
        await saved();
      } catch (error) {
        if (!['STALE_PLAN', 'ROW_CONFLICT', 'PLAN_EXPIRED'].includes(error.code)) throw error;
        outdated = true;
        stage.error.textContent = 'Bản xem trước đã cũ. Tải lại dữ liệu để xem số mới.';
        stage.error.hidden = false;
        stage.error.scrollIntoView({block:'nearest'});
        footer.append(button('Tải lại dữ liệu', async () => {
          await load(false);
          const invoice = plan.changes.find(change =>
            change.collection === 'orders' && change.before && change.after);
          if (invoice) await openRecord(invoice.store, 'orders', invoice.id);
        }));
      } finally {
        stage.lock(false);
        agree.disabled = outdated;
        submit.disabled = outdated || !agree.checked;
      }
    });
    submit.classList.add('primary');
    submit.disabled = true;
    agree.addEventListener('change', () => { submit.disabled = outdated || !agree.checked; });
    const footer = node('div', undefined, 'stage-confirm');
    footer.append(label, submit);
    panel.append(footer);
    const stage = openScreen('Xác nhận thay đổi', panel, {step:'Bước 3 · Xác nhận', store:scope});
  }
  async function commands(target=$('content'),initial=null,store=selectedStore()) {
    const request=state.request;const panel = card('Chỉnh sửa dữ liệu', `Cửa hàng: ${state.config.stores[store]}. Mọi thay đổi cần xem trước, lý do và xác nhận. Chứng từ gốc được giữ lại khi thay thế.`);
    const type = document.createElement('select'); type.setAttribute('aria-label', 'Thao tác');
    for (const [value, label] of Object.entries(state.config.commands)) { const option = node('option', label); option.value = value; type.append(option); }
    const id = input('Mã dữ liệu nội bộ'), reason = input('Lý do điều chỉnh (bắt buộc)'), preview = node('div'), editorWrap = node('div');
    reason.element.maxLength=1000;reason.element.placeholder='Ví dụ: Điều chỉnh số lượng bán';reason.wrap.append(node('small','Tối thiểu 4 từ, ghi rõ nguyên nhân.','muted'));
    let editor; let editVersion=0;
    const estimateResult=node('p',undefined,'muted');
    const invalidate=()=>{ editVersion++; preview.replaceChildren(); estimateResult.textContent=''; };
    const choices={};if(['order.create','order.amend','order.replace','business.quoteSave'].includes(initial?.type)||initial?.type==='delivery.save'){const collection=['order.create','order.amend','order.replace','business.quoteSave'].includes(initial.type)?'products':'orders';const data=await scanRows(api,store,collection,{alive:()=>request===state.request,max:2000});if(!data)return;choices[['order.create','order.amend','order.replace','business.quoteSave'].includes(initial.type)?'productId':'orderId']=data.rows.filter(r=>initial.type==='order.amend'||(!r.value.deleted&&!r.value.archivedFromLists)).map(r=>({id:r.id,label:`${r.value.code??(collection==='orders'?r.id:'')} ${rowTitle(r.value)}`.trim(),...(collection==='products'?{...productUnits(r.value),price:r.value.price}:{})}));if(['order.create','order.amend','order.replace','business.quoteSave'].includes(initial.type)){const customers=await scanRows(api,store,'customers',{alive:()=>request===state.request,max:2000});if(!customers)return;choices.customerId=customers.rows.filter(r=>initial.type==='order.amend'||r.value.active!==false).map(r=>({id:r.id,label:rowTitle(r.value)}));}}
    if (initial?.type === 'stock.receive') {
      const ledger = await scanRows(api, store, 'businessEntries', {alive:()=>request===state.request,max:2000});
      if (!ledger) return;
      const profiles = ledger.rows.map(row=>row.value).filter(row=>row.kind==='supplierProfile');
      const superseded = new Set(profiles.map(row=>row.details?.previousEventId));
      choices.supplierId = profiles.filter(row=>!superseded.has(row.id)&&row.details?.active!==false)
        .map(row=>({id:row.ref,label:`${row.details?.code} · ${row.label}`}));
    }
    const reset = (args) => { invalidate(); editor=createArgsEditor(type.value,args??{},invalidate,choices,!!initial?.title);editorWrap.replaceChildren(editor.root); };
    type.addEventListener('change',()=>reset({}));id.element.addEventListener('input',invalidate);reason.element.addEventListener('input',invalidate);
    if (initial) {type.value=initial.type;id.element.value=initial.id;reset(initial.args);}else reset({});
    const form = node('form', undefined, 'command-form'), selectLabel = node('label', 'Thao tác'); selectLabel.append(type);
    const submit = node('button', 'Xem trước thay đổi', 'primary'); submit.type = 'submit';
    const columns=node('div',undefined,'field-grid');if(initial?.title){const selected=node('div',undefined,'selected-record');selected.append(node('small','Đang xử lý'),node('strong',initial.title),node('span',state.config.commands[initial.type]??initial.type,'muted'));form.append(selected);const technical=node('details',undefined,'technical');technical.append(node('summary','Thông tin thao tác nâng cao'),selectLabel,id.wrap);type.disabled=id.element.readOnly=true;form.append(technical);columns.append(reason.wrap);}else columns.append(selectLabel,id.wrap,reason.wrap);form.append(columns,editorWrap,submit);
    if(initial?.type==='business.supplierReturn'){
      const estimate=button('Tính giá trị hàng trả',async()=>{
        const args=editor.read();
        const stamp=editVersion;
        const q=new URLSearchParams({store,bill:args.billId??'',quantity:String(args.quantity??0)});
        const result=await api('admin/supplier-return-estimate?'+q);
        if(stamp!==editVersion||!estimateResult.isConnected)return;
        if(!editor.setNumber('expectedValue',result.value))throw Error('Quay lại biểu mẫu trước khi tính giá trị.');
        estimateResult.textContent=`Giá trị hàng trả ${money(result.value)} · Phải trả còn ${money(result.outstanding)} · Tối đa tiền hoàn ${money(result.refundable)}`;
      });
      estimate.type='button';
      form.insertBefore(estimate,submit);
      form.insertBefore(estimateResult,submit);
    }
    form.addEventListener('submit', event => { event.preventDefault(); run(async () => { if(!validReason(reason.element.value))throw Error('Nhập lý do ít nhất 4 từ.');const version=++editVersion;preview.replaceChildren(); submit.disabled=true;try { const plan=await api('admin/preview',{store,commands:[{type:type.value,id:id.element.value.trim(),reason:reason.element.value,args:editor.read()}]}); if(version===editVersion&&preview.isConnected)presentPlan(preview,plan); }finally{submit.disabled=false;} }); });
    panel.append(form);if(request===state.request&&target.isConnected)target.append(panel, preview);
  }
  async function listCards(panel, path, render, empty, request=state.request) {
    const rows=node('div'), more=button('Xem thêm',()=>loadMore());panel.append(rows,more);
    let after=null, count=0;
    async function loadMore(){
      more.disabled=true;
      try{
        const query=new URLSearchParams({limit:'20'});if(after)query.set('after',after);
        const page=await api(path+(path.includes('?')?'&':'?')+query);
        if(request!==state.request)return;
        for(const row of page.rows){rows.append(render(row));count++;}
        if(!count)rows.append(node('p',empty,'muted'));
        after=page.next;more.hidden=!after;
        return page;
      }finally{more.disabled=false;}
    }
    return loadMore();
  }
  async function journal() {
    const request=state.request; const panel = card('Nhật ký quản trị và hoàn tác', 'Chỉ hoàn tác nếu dữ liệu liên quan chưa thay đổi. Khoản thu được điều chỉnh bằng chứng từ, không xóa lịch sử.');
    await listCards(panel,'admin/operations',row=>{
      const item = card(plainText(row.summary).replace(/(?:backup|bản sao lưu) [0-9a-f-]{36}/gi,'bản sao lưu'), formatValue('at',row.at)), preview = node('div'), reason = input('Lý do hoàn tác');
      if(row.transfer || row.summary?.startsWith('Chuyển kho ')){item.append(node('p','Để chuyển lại hàng, tạo phiếu chuyển ngược từ lô nhận còn có thể chuyển.'),button('Mở chuyển hàng',()=>{state.page='transfer';return load();}),button('Xem bản lưu',async()=>showDetail('Chi tiết phiếu chuyển',{receipt:row,backup:await api(`admin/plans/${row.id}`)})));return item;}
      if (row.jobId) {
        item.append(node('p', 'Đây là một lần sao chép danh mục. Hoàn tác tại trang tiến độ sao chép để giữ đúng thứ tự.', 'muted'), button('Xem chi tiết bản lưu', async () => showDetail('Chi tiết lần sửa đổi', { receipt: row, backup: await api(`admin/plans/${row.id}`) })), button('Mở tiến độ sao chép', () => { state.page = 'jobs'; return load(); }));
        return item;
      }
      item.append(button('Xem chi tiết bản lưu', async () => showDetail('Chi tiết lần sửa đổi', { receipt: row, backup: await api(`admin/plans/${row.id}`) })), button('Tải bản trước/sau', async () => download(await api(`admin/plans/${row.id}`), `operation-${row.id}.json`)), reason.wrap,
        button('Xem trước hoàn tác', async () => presentPlan(preview, await api(`admin/undo/${row.id}`, { reason: reason.element.value }))), preview); return item;
    },'Chưa có thao tác quản trị.',request);
    if(request===state.request)$('content').append(panel);
  }
  async function backups() {
    const request=state.request;const panel=card('Sao lưu và khôi phục','Bản sao dữ liệu được kiểm tra tính toàn vẹn. Không gồm tài khoản đăng nhập, quyền cửa hàng, ảnh lưu bên ngoài hoặc dữ liệu chưa đồng bộ trên thiết bị. Không ghi đè bản sao cũ lên giao dịch mới.');
    if(state.config.automaticBackup){const daily=card('Sao lưu tự động trên máy','Mỗi ngày khi server dữ liệu thử đang chạy; giữ tối đa 14 bản, không tự xóa bản cũ. Không sao lưu khi máy tắt.');const data=await api('admin/daily-backups');if(request!==state.request)return;const statuses={saved:'Đã tạo bản sao hôm nay',exists:'Đã có bản sao hôm nay',empty:'Chưa có dữ liệu thử đã lưu',full:'Đã đủ 14 bản — hãy lưu trữ bản cũ ngoài thư mục tự động',error:'Chưa sao lưu được — kiểm tra dung lượng và quyền ghi'};daily.append(node('p',statuses[data.last?.status]??'Đang kiểm tra sao lưu.'));for(const file of data.files)daily.append(button('Tải bản sao ngày '+file.slice(10,20),async()=>download(await api('admin/daily-backups/'+encodeURIComponent(file)),file)));panel.append(daily);}
    const create=async stores=>{const backup=await api('admin/backups',{stores});download(backup,`backup-${backup.id}.json`);await load();};
    panel.append(button('Sao lưu hai cửa hàng',()=>create(Object.keys(state.config.stores))));
    if(state.store!=='all')panel.append(button(`Sao lưu riêng ${state.config.stores[state.store]}`,()=>create([selectedStore()])));
    const file=document.createElement('input');file.type='file';file.accept='.json,application/json';file.setAttribute('aria-label','Nhập backup JSON');
    file.addEventListener('change',()=>run(async()=>{if(!file.files[0])return;if(file.files[0].size>8*1024*1024)throw new Error('Backup quá 8 MiB; cần chia nhỏ.');await api('admin/backups/import',{backup:JSON.parse(await file.files[0].text())});await load();}));const fileLabel=node('label','Nhập bản sao lưu để kiểm tra');fileLabel.append(file);panel.append(fileLabel);
    await listCards(panel,'admin/backups',row=>{
      const item=card('Bản sao lưu',`${formatValue('at',row.at)} · ${(row.stores??[]).map(store=>state.config.stores[store]??store).join(' / ')}`),reason=input('Lý do phục hồi'),preview=node('div'),selection=node('div'),chosen=new Set();let backupData=null,selectionEpoch=0;
      const scope=document.createElement('select');scope.setAttribute('aria-label','Phạm vi phục hồi');for(const [value,text] of [['','Chọn phạm vi'],['all','Toàn bộ cửa hàng'],['selected','Chọn lọc bản ghi']]){const option=node('option',text);option.value=value;scope.append(option);}const scopeLabel=node('label','Phạm vi phục hồi');scopeLabel.append(scope);
      const collection=document.createElement('select');collection.setAttribute('aria-label','Loại dữ liệu phục hồi');for(const [value,text] of [['','Chọn loại dữ liệu'],...Object.entries({...state.config.collections}).filter(([k])=>!['audit','requests'].includes(k))]){const option=node('option',text);option.value=value;collection.append(option);}const collectionLabel=node('label','Loại dữ liệu chọn lọc');collectionLabel.append(collection);
      const store=document.createElement('select');store.setAttribute('aria-label','Cửa hàng đích phục hồi');for(const [value,text] of [['','Chọn cửa hàng đích'],...Object.entries(state.config.stores).filter(([key])=>(row.stores??Object.keys(state.config.stores)).includes(key))]){const option=node('option',text);option.value=value;store.append(option);}if(state.store!=='all'&&(row.stores??[]).includes(state.store))store.value=state.store;const storeLabel=node('label','Cửa hàng đích');storeLabel.append(store);
      let version=0;const invalidate=()=>{version++;preview.replaceChildren();};
      const updateSelection=async()=>{const current=++selectionEpoch;chosen.clear();invalidate();selection.replaceChildren();collectionLabel.hidden=scope.value!=='selected';selection.hidden=scope.value!=='selected';if(scope.value!=='selected'){collection.value='';return;}if(!store.value||!collection.value)return;selection.append(node('p','Đang đọc bản sao lưu…'));backupData??=await api(`admin/backups/${row.id}`);if(current!==selectionEpoch||request!==state.request)return;const list=backupData.stores?.[store.value]?.data?.[collection.value];if(!Array.isArray(list))throw Error('Bản sao không có dữ liệu này.');const search=document.createElement('input');search.type='search';search.placeholder='Tìm tên hoặc mã hàng/hóa đơn';const box=node('div',undefined,'checks restore-list'),counter=node('p','','muted');const render=()=>{box.replaceChildren();const q=search.value.toLocaleLowerCase('vi');const found=list.filter(v=>`${rowTitle(v)} ${v.code??''} ${v.id??''}`.toLocaleLowerCase('vi').includes(q));for(const value of found.slice(0,200)){const label=node('label'),check=document.createElement('input');check.type='checkbox';check.checked=chosen.has(value.id);check.onchange=()=>{if(check.checked&&chosen.size>=180){check.checked=false;return;}check.checked?chosen.add(value.id):chosen.delete(value.id);counter.textContent=`Đã chọn ${chosen.size} / tối đa 180 bản ghi`;invalidate();};label.append(check,node('span',`${rowTitle(value)}${value.code?' · '+value.code:''}`));box.append(label);}counter.textContent=`Đã chọn ${chosen.size} / tối đa 180 · hiển thị ${Math.min(found.length,200)} / ${found.length}`;};search.oninput=render;selection.replaceChildren(search,counter,box);render();};
      scope.addEventListener('change',()=>run(updateSelection));store.addEventListener('change',()=>run(updateSelection));collection.addEventListener('change',()=>run(updateSelection));reason.element.addEventListener('input',invalidate);collectionLabel.hidden=selection.hidden=true;
      const form=node('div',undefined,'field-grid');form.append(storeLabel,scopeLabel,collectionLabel,reason.wrap);const apply=button('Xem trước phục hồi',async()=>{const current=++version;preview.replaceChildren();if(!store.value||!scope.value)throw Error('Chọn rõ cửa hàng đích và phạm vi phục hồi.');const ids=[...chosen];if(scope.value==='selected'&&(!collection.value||!ids.length))throw Error('Chọn ít nhất một bản ghi từ bản sao.');apply.disabled=true;try{const plan=await api('admin/restore',{backupId:row.id,store:store.value,reason:reason.element.value,...(scope.value==='selected'?{collection:collection.value,ids}:{})});if(current===version&&preview.isConnected)presentPlan(preview,plan);}finally{apply.disabled=false;}});apply.classList.add('primary');
      item.append(button('Tải bản sao lưu',async()=>download(await api(`admin/backups/${row.id}`),`backup-${row.id}.json`)),form,selection,apply,preview);const technical=node('details',undefined,'technical');technical.append(node('summary','Mã bản sao và đối chiếu'),node('p',`${row.id} · ${row.sha256??''}`));item.append(technical);return item;
    },'Chưa có bản sao lưu.',request);
    if(request===state.request)$('content').append(panel);
  }
  async function jobs() {
    const request=state.request; const panel = card('Tiến độ sao chép', 'Có thể tiếp tục sau khi tải lại trang. Không chuyển tồn hoặc hóa đơn. Có thể hoàn tác lần lượt từ nhóm cuối nếu cửa hàng nhận chưa có thay đổi mới.');
    await listCards(panel,'admin/jobs',row=>{
      const entry=card('Lần sao chép',formatValue('at',row.at));
      const open=button('Mở lần sao chép',async()=>{
       open.disabled=true;
       try{const job=await api(`admin/jobs/${row.id}`);if(request===state.request&&entry.isConnected)entry.replaceChildren(renderJob(job));}
       finally{open.disabled=false;}
      });
      entry.append(open);return entry;
    },'Chưa có lần sao chép nào.',request);
    if(request===state.request)$('content').append(panel);
    function renderJob(job){
      const item = card(`${state.config.stores[job.source]} → ${state.config.stores[job.target]}`, `${({ready:'Đang chờ',done:'Hoàn tất',rolledback:'Đã hoàn tác'})[job.status]??job.status} · ${job.cursor}/${job.ids.length} sản phẩm`);
      item.append(button('Chi tiết kỹ thuật của lần sao chép', () => showDetail('Chi tiết lần sao chép', job)));
      const progress=node('progress');progress.max=job.ids.length;progress.value=job.cursor;progress.setAttribute('aria-label','Tiến độ sao chép');const checkpoint=node('p',`${job.cursor} / ${job.ids.length} sản phẩm đã xử lý`,'muted');item.append(progress,checkpoint);
      if (job.status === 'ready') {
        let busy=false;
        const execute=async limit=>{if(busy)return;busy=true;one.disabled=many.disabled=true;let current=job;try{for(let n=0;n<limit&&current.status==='ready'&&request===state.request;n++){const value=await api(`admin/jobs/${current.id}/step`,{cursor:current.cursor});current=value.job;progress.value=current.cursor;checkpoint.textContent=`${current.cursor} / ${current.ids.length} sản phẩm đã xử lý`;}if(request===state.request){if(current.status==='done')messageDone('Đã hoàn tất sao chép hàng hóa.');await load();}}finally{busy=false;one.disabled=many.disabled=false;}};
        const one=button('Sao chép nhóm tiếp theo',()=>execute(1)),many=button('Chạy tiếp (tối đa 10 nhóm)',()=>execute(10));many.classList.add('primary');item.append(one,many);
      }
      if ((job.operationIds?.length ?? 0) > 0 && job.status !== 'rolledback') {
        const reason = input('Lý do hoàn tác lần sao chép'); const check=document.createElement('input');check.type='checkbox';const ack=node('label',undefined,'check-confirm');ack.append(check,node('span','Tôi đồng ý hoàn tác nhóm đã chọn.'));item.append(reason.wrap,ack, button('Hoàn tác nhóm cuối', async () => { if(!check.checked)throw Error('Hãy tích xác nhận.');if (!validReason(reason.element.value)) throw new Error('Cần lý do ít nhất 4 từ.'); await api(`admin/jobs/${job.id}/rollback`, { reason: reason.element.value, index: job.rollbackIndex ?? job.operationIds.length - 1, accepted:true }); await load(); }));
      } return item;
    }
  }
  function messageDone(text) { $('banner').textContent = text; }
  function copyControl(panel, selection, confirmationStage) {
    if (!writable()) return;
    const reason=input('Lý do sao chép');const confirmation=document.createElement('input');confirmation.type='checkbox';const agree=node('label',undefined,'check-confirm');agree.append(confirmation,node('span','Tôi đồng ý với kết quả xem trước và muốn bắt đầu sao chép.'));
    const progress=node('div',undefined,'copy-execution');let job=null,busy=false;const request=state.request;
    const alive=()=>request===state.request&&panel.isConnected;
    const showProgress=(text)=>{progress.replaceChildren(node('p',text,'muted'));if(job){const meter=node('progress');meter.max=job.ids.length;meter.value=job.cursor;meter.setAttribute('aria-label','Tiến độ sao chép');progress.append(meter);}};
    const submit=button('Xác nhận và bắt đầu sao chép',async()=>{
      if(busy||job)return;if(!confirmation.checked)throw new Error('Hãy xác nhận kết quả đã xem.');if(!validReason(reason.element.value))throw Error('Nhập lý do sao chép ít nhất 4 từ.');
      busy=true;confirmationStage?.lock(true);submit.disabled=reason.element.disabled=confirmation.disabled=true;
      try{
        showProgress('Đang chuẩn bị lần sao chép…');job=await api('admin/jobs',{...selection,chunkSize:10,reason:reason.element.value,accepted:true});
        for(let step=0;step<10&&job.status==='ready'&&alive();step++){showProgress(`Đang sao chép: ${job.cursor} / ${job.ids.length} hàng đã xử lý`);job=(await api(`admin/jobs/${job.id}/step`,{cursor:job.cursor})).job;}
        if(alive()&&job.status==='done'){await saved('Đã sao chép danh mục thành công.');return;}if(alive()){showProgress(job.status==='done'?`Đã sao chép xong: ${job.cursor} / ${job.ids.length} hàng đã xử lý.`:`Đã xử lý ${job.cursor} / ${job.ids.length} hàng. Có thể tiếp tục ở trang tiến độ.`);progress.append(button('Mở tiến độ sao chép',()=>{state.page='jobs';return load();}));}
      }catch(error){if(alive()){showProgress(job?'Lần sao chép đã được tạo. Mở tiến độ để kiểm tra và tiếp tục đúng vị trí.':'Chưa xác nhận được lần sao chép. Giữ nguyên nội dung và thử lại hoặc kiểm tra tiến độ.');progress.append(button('Kiểm tra tiến độ sao chép',()=>{state.page='jobs';return load();}));}throw error;}
      finally{busy=false;confirmationStage?.lock(false);if(!job){reason.element.disabled=confirmation.disabled=false;submit.disabled=!confirmation.checked;}}
    });submit.classList.add('primary');submit.disabled=true;confirmation.onchange=()=>submit.disabled=busy||!confirmation.checked;panel.append(reason.wrap,agree,submit,progress);
  }
  async function businessHistory(){
    const request=state.request,store=selectedStore();
    const panel=card('Lịch sử nghiệp vụ',state.config.stores[store]), controls=node('div',undefined,'actions'), content=node('div');
    panel.append(controls,content);
    async function show(archived){
      const current=node('div');
      const initial=await listCards(current,`admin/business-history?store=${encodeURIComponent(store)}&archived=${Number(archived)}`,row=>{
        const item=card(plainText(row.action),formatValue('at',row.at));
        if(row.detail)item.append(node('p',plainText(row.detail)));
        return item;
      },archived?'Chưa có hoạt động lưu trữ.':'Chưa có hoạt động nào',request);
      if(request!==state.request||!initial)return;
      content.replaceChildren(current);
      const action=button(initial.archivedAt?(archived?'Xem hoạt động mới':'Xem lịch sử đã lưu trữ'):'Làm mới lịch sử hai cửa hàng',async()=>{
        action.disabled=true;
        try{
          if(initial.archivedAt)await show(!archived);
          else if(confirm('Cất lịch sử hiện có của Bảy Hải và Hai Sóc vào mục lưu trữ?')){
            await api('admin/business-history/archive',{accepted:true});
            if(request===state.request)await show(false);
          }
        }finally{action.disabled=false;}
      });
      controls.replaceChildren(action);
    }
    await show(false);if(request===state.request)$('content').append(panel);
  }
  async function doctor() {
    const request=state.request;const result = await api(`admin/doctor?store=${selectedStore()}`);if(request!==state.request)return;const panel = card('Kiểm tra dữ liệu', result.scope);
    if(!Array.isArray(result.issues))throw new Error('Kết quả kiểm tra chưa hợp lệ. Không thể xác nhận dữ liệu.');
    panel.append(node('p',result.issues.length?`${result.issues.length} vấn đề cần đối chiếu`:result.empty?'Chưa có dữ liệu nghiệp vụ.':'Không phát hiện vấn đề trong phạm vi đã kiểm tra.',result.issues.length?'error':'muted'));
    const groups=new Map();for(const issue of result.issues){if(!groups.has(issue.collection))groups.set(issue.collection,[]);groups.get(issue.collection).push(issue);}
    const store=selectedStore();for(const [collection,issues] of groups){const group=node('details',undefined,'technical');group.open=true;group.append(node('summary',`${entityNames[collection]??'Hệ thống'} · ${issues.length} vấn đề`));for(const issue of issues){const item=node('div',undefined,'issue-row');item.append(node('p',plainText(issue.message)));if(['products','orders','customers','deliveries'].includes(collection))item.append(button('Xem bản ghi',()=>openRecord(store,collection,issue.id,request)));const d=node('details',undefined,'technical');d.append(node('summary','Mã bản ghi kỹ thuật'),node('p',issue.id));item.append(d);group.append(item);}panel.append(group);}
    if(state.config.commands?.['doctor.reservations'])panel.append(button('Xem trước điều chỉnh số lượng đang giữ', () => openCommand('doctor.reservations', store, {}))); $('content').append(panel);
  }
  return { rowActions, copyControl, openCommand, presentPlan, render: async page => {
    if (!writable()) return false;
    const renderers = { commands, journal, backup: backups, jobs, doctor, audit: businessHistory };
    if (!renderers[page]) return false; await renderers[page](); return true;
  } };
}
