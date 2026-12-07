import {photoSource} from './unit-edit.js';
import {scanRows,rowTitle,formatValue,isRetired,makeCsv,normalizeSearch} from './friendly-ui.js';
import {scaledQuantity} from './form-ui.js';
import {importColumns,importRows,salesReport,managementReport,ledgerLabels,supplierBillBalances,supplierReceiptGroups} from './business-ui.js';
import {quoteDocument,quoteWorkbook,quoteHistory,readableDocumentCode} from './quote-files.js';
export function workflowUI({state,$,node,button,card,api,run,load,admin,openRecord,money,openScreen,saved}){
 const storeName=s=>state.config.stores[s]??s;
 const choose=(label,items)=>{const select=node('select'),wrap=node('label',label);select.setAttribute('aria-label',label);for(const [v,t] of items){const o=node('option',t);o.value=v;select.append(o);}wrap.append(select);return {select,wrap};};
 const input=(label,type='text')=>{const e=node('input'),wrap=node('label',label);e.type=type;e.setAttribute('aria-label',label);wrap.append(e);return {e,wrap};};
 const download=(name,text)=>{const url=URL.createObjectURL(new Blob([text],{type:'text/csv;charset=utf-8'}));const a=node('a');a.href=url;a.download=name;a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);};
 const table=(headers,rows)=>{const wrap=node('div',undefined,'table-wrap'),t=node('table'),head=node('thead'),tr=node('tr');for(const h of headers)tr.append(node('th',h));head.append(tr);t.append(head);const body=node('tbody');for(const row of rows){const tr=node('tr');for(const cell of row){const td=node('td');if(cell instanceof Node)td.append(cell);else td.textContent=String(cell??'—');tr.append(td);}body.append(tr);}t.append(body);wrap.append(t);return wrap;};
 const valid=()=>!state.config.readOnly;
 async function quotes(request){
   const store=state.store, panel=card('Báo giá', 'Tìm, tạo và quản lý báo giá theo cửa hàng.');
   $('content').append(panel);
   if(store==='all'){panel.append(node('p','Chọn Bảy Hải hoặc Hai Sóc ở bộ chọn cửa hàng.'));return;}
   const canEdit=valid()&&state.config.commands?.['business.quoteSave'];
   const edit=(args,title)=>admin.openCommand('business.quoteSave',crypto.randomUUID(),args,title,store);
   if(canEdit)panel.append(button('+ Tạo báo giá',()=>edit({lines:[{}],ship:0,discount:0},'Báo giá mới')));
   const search=input('Tìm mã, khách hàng hoặc ngày','search'), list=node('div');
   panel.append(search.wrap,list);
   list.append(node('p','Đang tải báo giá…'));
   const ledger=await scanRows(api,store,'businessEntries',{alive:()=>request===state.request});
   if(!ledger||request!==state.request)return;
   const entries=ledger.rows.map(row=>row.value);
   const number=new Intl.NumberFormat('vi-VN',{maximumFractionDigits:10});
   const documentView=(doc,print=false)=>{
     const section=node(print?'article':'div',undefined,print?'quote-print':'quote-preview');
     section.append(node('p',storeName(store)),node('h1','BÁO GIÁ'),node('p',doc.code+' · '+String(doc.date??'').split('-').reverse().join('/')),
       node('p','Khách hàng: '+(doc.customerName??'Khách lẻ')));
     section.append(table(['Mã hàng','Hàng hóa','SL','ĐVT','Đơn giá','Thành tiền'],doc.lines.map(row=>[
       row.code,row.name,number.format(row.quantity),row.unit,number.format(row.price)+' đ',money(row.amount)
     ])));
     for(const [label,amount] of [['Tiền hàng',doc.subtotal],['Giảm giá',doc.discount],['Phí giao',doc.shipping],['Tổng báo giá',doc.total]]){
       if(amount||label==='Tổng báo giá')section.append(node(label==='Tổng báo giá'?'strong':'p',label+' · '+money(amount)));
     }
     section.append(node('p','Báo giá tham khảo. Chưa giữ hàng hoặc thu tiền.','muted'));
     return section;
   };
   function printQuote(doc){
     const section=documentView(doc,true);
     document.body.append(section);
     document.body.classList.add('printing-quote');
     const close=()=>{section.remove();document.body.classList.remove('printing-quote');};
     window.addEventListener('afterprint',close,{once:true});
     try{window.print();}catch(error){close();throw error;}
   }
   function show({original,row,doc,archived}){
     const body=documentView(doc), actions=node('div',undefined,'actions');
     if(archived)body.prepend(node('p','Đã xóa · Chỉ xem lại nội dung trước khi xóa.','muted'));
     if(archived&&!ledger.truncated&&valid()&&state.config.commands?.['business.quoteRestore'])actions.append(button('Khôi phục báo giá',()=>admin.openCommand('business.quoteRestore',crypto.randomUUID(),{quoteId:original.id,expectedEventId:row.id},doc.code,store)));
     if(canEdit&&!archived&&!ledger.truncated)actions.append(button('Sửa báo giá',()=>edit({
       quoteId:original.id,expectedEventId:row.id,customerId:doc.customerId??'',ship:doc.shipping,discount:doc.discount,
       lines:doc.sourceLines.map(line=>({productId:line.productId,area:line.area,basePrice:line.price,
         saleUnit:line.unit??line.baseUnit??'',saleQuantity:line.quantity??null,note:line.lineNote??''}))
     },doc.code)));
     if(!archived&&!ledger.truncated)actions.append(button('In A4',()=>printQuote(doc)),button('Xuất Excel',()=>{
       const url=URL.createObjectURL(quoteWorkbook(doc,storeName(store)));
       const a=node('a');a.href=url;a.download=doc.code+'.xlsx';a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);
     }));
     body.append(actions);if(!archived&&!ledger.truncated)admin.rowActions(body,'businessEntries',row,store);
     openScreen(doc.code,body);
   }
   const rows=quoteHistory(entries).map(item=>{
     let doc;try{if(item.source)doc=quoteDocument(store,item.original,item.source);}catch{}
     return {...item,doc};
   }).sort((a,b)=>String(b.row.at).localeCompare(String(a.row.at)));
   const render=()=>{
     const query=search.e.value.trim().toLocaleLowerCase('vi'), visible=rows.filter(({original,row,doc,archived})=>
       [doc?.code??readableDocumentCode(store,'BG',original.id),original.id,row.id,row.label,(store==='hai-soc'?'HS':'BH')+'-BG-'+original.id.replaceAll('-','').slice(0,10).toUpperCase(),doc?.customerName,row.date,archived?'Đã xóa':'Đã lưu'].join(' ').toLocaleLowerCase('vi').includes(query));
     list.replaceChildren();
     if(ledger.truncated)list.append(node('p','Đã tải 2.000 chứng từ đầu tiên. Kết quả có thể chưa đầy đủ.','muted'));
     if(!visible.length){list.append(node('p','Không có báo giá phù hợp.'));return;}
     list.append(table(['Báo giá','Khách hàng','Ngày','Tổng tiền','Trạng thái','Thao tác'],visible.map(item=>[
       item.doc?.code??readableDocumentCode(store,'BG',item.original.id),item.doc?.customerName??'—',String(item.row.date??'').split('-').reverse().join('/'),item.doc?money(item.doc.total):'—',item.archived?'Đã xóa':'Đã lưu',
       item.doc?button(item.archived?'Xem lịch sử':'Mở báo giá',()=>show(item)):'Cần đối chiếu dữ liệu gốc'
     ])));
   };
   search.e.addEventListener('input',render);
   render();
 }
 async function suppliers(request){
  const store=state.store,panel=card('Tên nhà cung cấp trên hàng hóa','Đổi tên hiển thị theo nhóm hàng.');$('content').append(panel);
  if(store==='all'){panel.replaceChildren(node('p','Chọn một cửa hàng để xem nhà cung cấp và phiếu nhập.'));return;}
  const canEdit=valid() && state.config.commands?.['business.supplierProfile'];
  {
    const profiles=card('Danh mục nhà cung cấp','Hồ sơ, công nợ phiếu nhập và chứng từ liên quan.');
    const add=(args={},title='Nhà cung cấp mới')=>admin.openCommand('business.supplierProfile',crypto.randomUUID(),{active:true,...args},title,store);
    if(canEdit) profiles.append(button('+ Thêm nhà cung cấp',()=>add()));
    $('content').insertBefore(profiles,panel);
    const alive=()=>request===state.request;
    const [ledger,stock]=await Promise.all([scanRows(api,store,'businessEntries',{alive}),scanRows(api,store,'stockMoves',{alive})]);
    if(!ledger||!stock||!alive())return;
    if(!ledger.meta || !stock.meta || ['revision','generation','adminEpoch'].some(key=>ledger.meta[key]!==stock.meta[key])) throw Error('Dữ liệu vừa thay đổi. Tải lại để đối chiếu phiếu nhập.');
    if(ledger.truncated){profiles.append(node('p','Dữ liệu vượt giới hạn tải. Hãy tra cứu từng chứng từ trong Báo cáo.','error'));}
    else {
      const entries=ledger.rows.map(row=>row.value), allProfiles=entries.filter(row=>row.kind==='supplierProfile');
      const superseded=new Set(allProfiles.map(row=>row.details?.previousEventId).filter(Boolean));
      const current=allProfiles.filter(row=>!superseded.has(row.id));
      const {bills,assignedSupplier,stockOnly}=supplierReceiptGroups(entries,stock.rows.map(row=>row.value));
      if(stock.truncated) profiles.append(node('p','Chỉ hiện các phiếu nhập đã tải. Tra cứu thêm ở mục Nhập xuất kho.','muted'));
      const balances = supplierBillBalances(entries);
      const activity = new Set(entries.filter(row => ['supplierPay', 'supplierReturn'].includes(row.kind)).map(row => row.ref));
      const filter=input('Tìm mã hoặc tên NCC');
      profiles.append(filter.wrap);
      const profileCards=[];
      for(const row of current){
        const d=row.details??{};
        const supplier=card(row.label,`Mã ${d.code??'—'} · ${d.active===false?'Ngừng sử dụng':'Đang sử dụng'}`);
        if(canEdit) supplier.append(button('Sửa hồ sơ',()=>add({supplierId:row.ref,expectedEventId:row.id,code:d.code,name:row.label,contact:d.contact,phone:d.phone,address:d.address,active:d.active},row.label)));
        const linked=bills.filter(b=>assignedSupplier(b)===row.ref);
        const receipts=stockOnly.filter(move=>move.supplierId===row.ref);
        const count=node('p',`${linked.length} phiếu có ghi công nợ · ${receipts.length} phiếu chỉ ghi kho`,'muted');
        supplier.append(count);
        for(const bill of linked){
          const balance = balances.get(bill.id);
          supplier.append(button(`${formatValue('at',bill.date)} · Còn phải trả ${balance === null ? 'chưa rõ' : money(balance)}`,()=>openRecord(store,'businessEntries',bill.id,request)));
        }
        for(const move of receipts){
          supplier.append(button(`${move.product} · ${formatValue('date',move.date??move.at)} · Chỉ ghi kho`,()=>openRecord(store,'stockMoves',move.id,request)));
        }
        const candidates = bills.filter(bill => !assignedSupplier(bill) ||
          (assignedSupplier(bill) !== row.ref && !activity.has(bill.id)));
        if(canEdit&&!stock.truncated&&d.active!==false&&candidates.length){
          const choice=choose('Phiếu có thể liên kết hoặc đổi NCC',[['','Chọn phiếu'],...candidates.map(b=>[b.id,`${b.label} · ${formatValue('at',b.date)} · ${money(b.amount)}`])]);
          supplier.append(choice.wrap,button('Liên kết phiếu',()=>{
            const bill=candidates.find(b=>b.id===choice.select.value);
            if(!bill)throw Error('Chọn phiếu nhập trước.');
            const date=new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Ho_Chi_Minh'}).format(new Date());
            return admin.openCommand('business.supplierLink',crypto.randomUUID(),{ref:bill.id,supplierId:row.ref,label:row.label,amount:0,method:'none',note:'',date},row.label,store);
          }));
        }
        profiles.append(supplier);
        profileCards.push({element:supplier,text:normalizeSearch(`${d.code??''} ${row.label??''} ${d.phone??''}`)});
      }
      filter.e.addEventListener('input',()=>{
        const words=normalizeSearch(filter.e.value).split(/\s+/);
        for(const item of profileCards)item.element.style.display=words.every(word=>item.text.includes(word))?'':'none';
      });
    }
  }
  if(!valid()){panel.remove();return;}
  const data=await api('admin/suppliers?store='+encodeURIComponent(store));if(request!==state.request)return;
  const search=input('Tìm tên nhà cung cấp'),list=node('div');panel.append(search.wrap,list);
  const edit=group=>{
   const body=node('div'),form=node('div',undefined,'field-grid'),name=input('Tên nhà cung cấp mới'),reason=input('Lý do thay đổi'),selection=node('div'),out=node('div'),ids=new Set();
   name.e.maxLength=500;name.e.value=group.name;reason.e.maxLength=1000;form.append(name.wrap,reason.wrap);body.append(node('p',`Tên hiện tại: ${group.name||'Chưa gán nhà cung cấp'}`),node('p','Để trống tên mới nếu muốn bỏ liên kết tên. Mỗi lần chọn tối đa 25 hàng.'),form);
   const count=node('p','Đã chọn 0 hàng','summary-line');const boxes=[];const update=()=>{count.textContent=`Đã chọn ${ids.size} / ${group.rows.length} hàng`;for(const [id,c] of boxes)c.checked=ids.has(id);};
   for(const row of group.rows){const c=node('input');c.type='checkbox';c.setAttribute('aria-label','Chọn '+row.code);boxes.push([row.id,c]);c.addEventListener('change',()=>{if(c.checked&&ids.size<25)ids.add(row.id);else if(!c.checked)ids.delete(row.id);update();});const label=node('label',undefined,'check-confirm');label.append(c,node('span',`${row.code} — ${row.name}${row.active?'':' (ngừng bán)'}`));selection.append(label);}
   body.append(count,button('Chọn 25 hàng đầu',()=>{ids.clear();group.rows.slice(0,25).forEach(row=>ids.add(row.id));update();}),button('Bỏ chọn',()=>{ids.clear();update();}),selection);
   const review=button('Xem trước thay đổi',async()=>{if(!ids.size)throw Error('Chọn hàng cần sửa.');if(name.e.value.trim()===group.name)throw Error('Tên mới phải khác tên cũ.');review.disabled=true;stage.lock(true);try{const plan=await api('admin/suppliers/preview',{store,from:group.name,to:name.e.value,ids:[...ids],reason:reason.e.value,selectionMeta:data.meta});if(request===state.request&&body.isConnected)admin.presentPlan(out,plan);}finally{stage.lock(false);review.disabled=false;}});review.classList.add('primary');body.append(review,out);const stage=openScreen('Chỉnh nhà cung cấp',body,{step:'Bước 2 · Chỉnh sửa'});
  };
  const render=()=>{const q=search.e.value.trim().toLocaleLowerCase('vi');const groups=data.groups.filter(g=>(g.name||'Chưa gán nhà cung cấp').toLocaleLowerCase('vi').includes(q));list.replaceChildren(table(['Nhà cung cấp','Số hàng','Thao tác'],groups.map(g=>[g.name||'Chưa gán nhà cung cấp',g.rows.length,button('Chi tiết / chỉnh sửa',()=>edit(g))])));if(!groups.length)list.append(node('p','Không tìm thấy nhà cung cấp.'));};search.e.addEventListener('input',render);render();
 }
 async function transfer(request) {
  const panel=card('Chuyển hàng giữa hai cửa hàng');
  $('content').append(panel);
  if(!valid()){panel.append(node('p','Chức năng đang khóa.','muted'));return;}
  const stores=Object.entries(state.config.stores);
  const source=choose('Cửa hàng gửi',stores);
  source.select.value=state.store==='all'?'bay-hai':state.store;
  const other=()=>source.select.value==='bay-hai'?'hai-soc':'bay-hai';
  const target=node('p'), product=choose('Hàng gửi',[['','Chọn hàng']]), lot=choose('Lô xuất',[['','Chọn lô']]);
  const search=input('Tìm theo tên hoặc mã'), qty=input('Số lượng gửi'), reason=input('Lý do chuyển hàng');
  qty.e.inputMode='decimal';
  const newCode=input('Mã sản phẩm mới'), picked=node('p'), results=node('div'), out=node('div');
  const lotInfo=node('p'), quantityInfo=node('p'), codeInfo=node('p'), photoPreview=node('div');
  for(const status of [lotInfo,quantityInfo,codeInfo,picked])status.setAttribute('aria-live','polite');
  const checkbox=label=>{const el=document.createElement('input'),wrap=node('label',undefined,'check-confirm');el.type='checkbox';wrap.append(el,node('span',label));return {el,wrap};};
  const conversion=checkbox('Xác nhận dùng quy đổi đã khai báo'), remember=checkbox('Ghi nhớ cặp hàng trên trình duyệt này');
  const form=node('div',undefined,'field-grid');
  form.append(source.wrap,product.wrap,lot.wrap,qty.wrap);
  const full=button('Chuyển hết',()=>{qty.e.value=String(maximum()/10000);quantityChanged();});
  const choices=node('fieldset'), existing=node('div'), copy=node('div');
  choices.append(node('legend','Sản phẩm tại cửa hàng nhận'));
  function radio(label,value){const el=document.createElement('input'),wrap=node('label',undefined,'check-confirm');el.type='radio';el.name='transfer-destination';el.value=value;wrap.append(el,node('span',label));choices.append(wrap);return el;}
  const existingMode=radio('Chọn sản phẩm đã có','existing'), copyMode=radio('Sao chép thành sản phẩm mới','copy');
  existingMode.checked=true;
  existing.append(search.wrap,results,picked,photoPreview,conversion.wrap,remember.wrap);
  copy.append(newCode.wrap,codeInfo);
  choices.append(existing,copy);
  panel.append(form,lotInfo,full,quantityInfo,target,choices,reason.wrap);
  let sources=[], destinations=[], selected='', version=0, epoch=0, lots=[];
  const invalidate=()=>{version++;out.replaceChildren();};
  const option=(value,label)=>{const o=node('option',label);o.value=value;return o;};
  const from=()=>sources.find(row=>row.id===product.select.value)?.value;
  const terms=text=>normalizeSearch(text).split(/[^\p{L}\p{N}]+/u).filter(Boolean);
  const descriptor=p=>[p.code,p.name,p.brand,p.size,p.unit,p.secondaryUnit,p.supplier,p.note].join(' ');
  const available=p=>(p?.lots??[]).reduce((sum,l)=>sum+((l.area??0)-(l.reserved??0)),0);
  const linkKey='vlxd.transfer.links.v1:'+location.origin;
  function links(){try{return JSON.parse(localStorage.getItem(linkKey))??[];}catch{return [];}}
  function saveLink(left,right,remove=false,store=source.select.value){
   const [bay,hai]=store==='bay-hai'?[left,right]:[right,left];
   const list=links().filter(([b,h])=>store==='bay-hai' ? b!==bay && (remove||h!==hai) : h!==hai && (remove||b!==bay));
   if(!remove)list.push([bay,hai]);
   try{localStorage.setItem(linkKey,JSON.stringify(list));}catch{picked.textContent='Không lưu được gợi ý trên trình duyệt.';}
  }
  function codeProblem(value){
   const code=value.trim();
   if(!code||code.length>40||!/^[\p{L}\p{N} ._-]+$/u.test(code))return 'Nhập mã hợp lệ, tối đa 40 ký tự.';
   if(destinations.some(r=>r.value.code?.trim().toLowerCase()===code.toLowerCase()))return 'Mã này đã có tại cửa hàng nhận.';
   return '';
  }
  function quantity(){
   const amount=scaledQuantity(qty.e.value);
   if(amount<=0)throw Error('Số lượng gửi phải lớn hơn 0.');
   if(amount>maximum())throw Error('Số lượng gửi vượt tồn khả dụng.');
   return amount;
  }
  const selectedLot=()=>lots.find(l=>l.id===lot.select.value);
  const maximum=()=>Math.max(0,Math.min(1e10,available(from()),(selectedLot()?.area??0)-(selectedLot()?.reserved??0)));
  function quantityChanged(){
   invalidate();quantityInfo.textContent='';
   qty.e.removeAttribute('aria-invalid');
   const l=selectedLot();if(!l)return;
   const unit=from().unit, display=n=>formatValue('area',n)+' '+unit;
   lotInfo.textContent='Trong lô '+display(l.area)+' · Khả dụng '+display(l.area-l.reserved)+(maximum()<l.area-l.reserved?' · Được chuyển tối đa '+display(maximum()):'');
   if(!qty.e.value.trim())return;
   try{quantityInfo.textContent='Còn trong lô sau chuyển '+display(l.area-quantity());}
   catch(error){quantityInfo.textContent=error.message;qty.e.setAttribute('aria-invalid','true');}
  }
  function imageOf(value){
   const src=photoSource(value?.images?.[0]);
   if(!src)return null;
   const img=document.createElement('img');img.src=src;img.alt='';img.width=36;img.height=36;return img;
  }
  function pick(id){
   selected=id;conversion.el.checked=false;invalidate();
   const row=destinations.find(r=>r.id===id)?.value;
   conversion.wrap.hidden=!row||row.unit===from()?.unit;
   remember.wrap.hidden=!row;
   remember.el.checked=false;
   photoPreview.replaceChildren();
   picked.textContent=row?'Hàng nhận đã chọn · '+row.code+' · '+row.name:'Chưa chọn sản phẩm nhận.';
   if(row&&!row.images){
    const store=other();
    api('stores/'+store+'/products/'+encodeURIComponent(id)).then(detail=>{
     if(selected===id&&other()===store&&existingMode.checked&&request===state.request){
      const image=imageOf(detail.value);if(image)photoPreview.replaceChildren(image);
     }
    }).catch(()=>{});
   }
   suggest();
  }
  function modeChanged(){
   existing.hidden=copyMode.checked;copy.hidden=existingMode.checked;
   const proposed=from()?.code??'';
   newCode.e.value=codeProblem(proposed)?'':proposed;
   codeInfo.textContent=copyMode.checked&&proposed&&!newCode.e.value?codeProblem(proposed):'';
   pick('');
  }
  function suggest(){
   results.replaceChildren();
   const p=from();if(!p)return;
   const remembered=links().find(entry=>entry[source.select.value==='bay-hai'?0:1]===p.id);
   const linked=remembered?.[source.select.value==='bay-hai'?1:0];
   const query=terms(search.e.value), words=new Set(terms([p.name,p.brand,p.size,p.unit,p.secondaryUnit].join(' ')));
   const matches=destinations.filter(({value})=>!isRetired(value)&&query.every(word=>normalizeSearch(descriptor(value)).includes(word)));
   const ranked=matches.map(row=>({row,score:(row.id===linked?10000:0)+terms(descriptor(row.value)).filter(word=>words.has(word)).length}));
   ranked.sort((a,b)=>b.score-a.score);
   for(const {row:{id,value}} of ranked.slice(0,10)){
    const action=button(`${id===linked?'Đã liên kết · ':''}${value.code} · ${value.name}`,()=>pick(id));
    action.setAttribute('aria-pressed',String(id===selected));
    const image=imageOf(value);if(image)action.prepend(image);
    const item=node('div');item.append(action,node('small',` ${value.size??''} · ${value.unit??'—'} · ${money(value.price)} · khả dụng ${formatValue('area',available(value))}`));results.append(item);
   }
   if(!ranked.length)results.append(node('p','Không tìm thấy sản phẩm phù hợp.','muted'));
   if(ranked.length>10)results.append(node('p','Nhập thêm từ khóa để thu hẹp kết quả.','muted'));
   if(linked)results.append(button('Hủy liên kết đã nhớ',()=>{saveLink(p.id,linked,true);pick('');}));
  }
  function sourceProductChanged(){
   const p=from(), batches=p?.lots;
   const valid=l=>l&&typeof l.id==='string'&&l.id.trim()&&batches.filter(row=>row?.id===l.id).length===1&&Number.isSafeInteger(l.area)&&Number.isSafeInteger(l.reserved)&&l.reserved>=0&&Number.isSafeInteger(l.cost)&&l.cost>=0&&l.cost<=1e9;
   const invalid=Array.isArray(batches)&&batches.some(l=>!valid(l));
   lots=p&&Array.isArray(batches)&&!invalid&&available(p)>0?batches.filter(l=>l.area>l.reserved):[];
   lot.select.replaceChildren(option('','Chọn lô'),...lots.map((l,i)=>option(l.id,'Lô '+(l.lotNumber??(i+1))+' · Khả dụng '+formatValue('area',l.area-l.reserved)+' '+p.unit)));
   if(lots.length===1)lot.select.value=lots[0].id;
   lot.select.disabled=!lots.length;
   qty.e.value='';qty.e.disabled=!lot.select.value;full.disabled=!lot.select.value;
   lotInfo.textContent=!p?'':!Array.isArray(batches)||(!batches.length&&p.stock>0)?'Thiếu dữ liệu lô hàng. Kiểm tra lại tồn kho.':!batches.length?'Sản phẩm chưa có lô nhập kho.':invalid?'Dữ liệu lô không hợp lệ. Kiểm tra lại tồn kho.':!lots.length?'Hết tồn khả dụng hoặc hàng đang được giữ.':lots.length>1?'Chọn lô cần xuất.':'';
   search.e.value='';choices.hidden=!p;existingMode.checked=true;modeChanged();quantityChanged();
  }
  async function refresh(){
   const n=++epoch, alive=()=>n===epoch&&request===state.request;
   sources=[];destinations=[];product.select.replaceChildren(option('','Đang tải…'));sourceProductChanged();
   target.textContent='Cửa hàng nhận · '+storeName(other());
   const [a,b]=await Promise.all([source.select.value,other()].map(store=>scanRows(api,store,'products',{alive,max:2000})));
   if(!alive()||!a||!b)return;
   if(a.truncated||b.truncated)throw Error('Danh mục chưa tải đầy đủ.');
   sources=a.rows.filter(r=>!isRetired(r.value));destinations=b.rows;
   product.select.replaceChildren(option('',sources.length?'Chọn hàng':'Cửa hàng gửi chưa có sản phẩm'),...sources.map(r=>option(r.id,`${r.value.code} · ${r.value.name}`)));
  }
  source.select.onchange=()=>run(refresh);product.select.onchange=sourceProductChanged;search.e.oninput=suggest;
  lot.select.onchange=()=>{qty.e.value='';qty.e.disabled=full.disabled=!lot.select.value;lotInfo.textContent='Chọn lô cần xuất.';quantityChanged();};
  qty.e.oninput=quantityChanged;existingMode.onchange=copyMode.onchange=modeChanged;
  newCode.e.oninput=()=>{invalidate();codeInfo.textContent=codeProblem(newCode.e.value);newCode.e.setAttribute('aria-invalid',String(Boolean(codeInfo.textContent)));};
  for(const e of [reason.e,conversion.el,remember.el])e.addEventListener('input',invalidate);
  const review=button('Xem trước phiếu chuyển',async()=>{
   if(!selectedLot())throw Error('Chọn lô xuất hợp lệ.');
   const amount=quantity();
   if(copyMode.checked){const problem=codeProblem(newCode.e.value);if(problem)throw Error(problem);}
   else if(!selected)throw Error('Chọn sản phẩm nhận để xác nhận.');
   invalidate();const v=version;review.disabled=true;
   const save=existingMode.checked&&remember.el.checked;
   try {
    const plan=await api('admin/transfer/preview',{source:source.select.value,target:other(),productId:from().id,
     ...(copyMode.checked?{newCode:newCode.e.value.trim()}:{destinationProductId:selected}),confirmConversion:conversion.el.checked,
     lotId:lot.select.value,quantity:amount,reason:reason.e.value});
    if(v!==version||request!==state.request)return;
    const t=plan.transfer, summary=card('Dự kiến chuyển hàng',`${storeName(t.source)} → ${storeName(t.target)}`);
    for(const [store,id,code,amount,unit] of [[t.source,t.productId,t.code,t.quantity,t.unit],[t.target,t.destinationProductId,t.destinationCode,t.receivedQuantity,t.destinationUnit]]){
     const change=plan.changes.find(c=>c.store===store&&c.collection==='products'&&c.id===id);
     const stock=p=>(p?.lots??[]).reduce((sum,l)=>sum+l.area,0);
     summary.append(node('p',`${storeName(store)} · ${code} · ${formatValue('area',amount)} ${unit} · tồn ${formatValue('area',stock(change.before))} → ${formatValue('area',stock(change.after))}`));
    }
    if(t.unit!==t.destinationUnit)summary.append(node('p',`Giá vốn quy đổi · ${money(t.receivedCost)} / ${t.destinationUnit}`));
    const details=node('div');out.append(summary,details);
    admin.presentPlan(details,plan,()=>{if(save)saveLink(t.productId,t.destinationProductId,false,t.source);});
   }finally{review.disabled=false;}
  });
  review.classList.add('primary');panel.append(review,out);await refresh();
 }
 async function importPage(request){const panel=card('Nhập danh mục từ Excel','Tải mẫu CSV, mở bằng Excel và lưu lại dưới dạng CSV UTF-8. Mỗi lần tối đa 25 hàng; chỉ nhập thông tin danh mục, không nhập tồn kho hoặc giá vốn.');$('content').append(panel);if(!valid()){panel.append(node('p','Chỉ dùng trên dữ liệu thử.'));return;}const store=choose('Cửa hàng cần nhập',Object.entries(state.config.stores)),mode=choose('Cách nhập',[['create','Chỉ thêm hàng mới'],['update','Chỉ sửa hàng đã có'],['both','Thêm mới và sửa hàng đã có']]),reason=input('Lý do nhập danh mục'),file=input('Chọn tệp CSV','file'),out=node('div'),preview=node('div');store.select.value=state.store==='all'?'bay-hai':state.store;file.e.accept='.csv,text/csv';let rows=null,epoch=0,version=0;const invalidate=()=>{version++;preview.replaceChildren();};panel.append(button('Tải mẫu Excel (CSV)',()=>download('mau-nhap-hang.csv',makeCsv(importColumns.map(x=>x[1]),[['MA-HANG-MOI','Tên hàng','60×60','m²','thùng','1,44','120000','Nhà cung cấp','10','Ghi chú']]))));const form=node('div',undefined,'field-grid');form.append(store.wrap,mode.wrap,reason.wrap,file.wrap);panel.append(form,out);for(const e of [store.select,mode.select,reason.e])e.addEventListener('input',invalidate);file.e.onchange=()=>run(async()=>{const current=++epoch;rows=null;invalidate();out.replaceChildren();const f=file.e.files[0];if(!f)return;if(f.size>500000)throw Error('Tệp vượt giới hạn 500 KB.');const result=importRows(await f.text());if(current!==epoch||request!==state.request)return;rows=result;out.append(node('p',`Đã đọc ${rows.length} hàng. Chưa thay đổi dữ liệu.`),table(['Mã hàng','Tên hàng','Đơn vị','Giá bán'],rows.map(r=>[r.code,r.name,r.unit,money(r.price)])));});const review=button('Xem trước nhập hàng',async()=>{if(!rows)throw Error('Chọn tệp CSV hợp lệ trước.');const v=++version;preview.replaceChildren();review.disabled=true;try{const plan=await api('admin/catalog-import/preview',{store:store.select.value,mode:mode.select.value,reason:reason.e.value,rows});if(v===version&&request===state.request)admin.presentPlan(preview,plan);}finally{review.disabled=false;}});review.classList.add('primary');panel.append(review,preview);}
 async function reports(request){const panel=card('Báo cáo bán hàng theo ngày','Tổng giá trị đơn hiện có trạng thái Đã bán, theo ngày bán (giờ Việt Nam). Không phải doanh thu thuế hoặc tổng thu tiền trong kỳ; đơn đã hủy/thay thế không cộng vào.');$('content').append(panel);const from=input('Từ ngày','date'),to=input('Đến ngày','date'),out=node('div');const today=new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Ho_Chi_Minh'}).format(new Date());from.e.value=today.slice(0,7)+'-01';to.e.value=today;const form=node('div',undefined,'field-grid');form.append(from.wrap,to.wrap);let version=0;for(const e of [from.e,to.e])e.onchange=()=>{version++;out.replaceChildren();};const review=button('Xem báo cáo',async()=>{const v=++version;out.replaceChildren(node('p','Đang tải chứng từ…'));review.disabled=true;try{const stores=state.store==='all'?Object.keys(state.config.stores):[state.store],results=[];for(const store of stores){const data=await scanRows(api,store,'orders',{alive:()=>request===state.request&&v===version,max:2000});if(!data)return;const report=salesReport(data.rows,from.e.value,to.e.value);results.push({store,report,truncated:data.truncated});}if(v!==version||request!==state.request)return;out.replaceChildren();for(const {store,report:r,truncated} of results){const section=card(storeName(store),`${r.sold} đơn đã bán · ${r.held} đơn giữ hàng · ${r.other} chứng từ khác`);section.append(node('strong',truncated||r.total===null?'Tổng chưa xác định đầy đủ':money(r.total),'report-total'));if(truncated||r.unknownDates||r.unknownAmounts)section.append(node('p','Có chứng từ ngoài giới hạn hoặc thiếu ngày/số tiền. Không dùng tổng này để quyết toán.','error'));section.append(button('Xuất danh sách chứng từ CSV',()=>download(`bao-cao-${store}.csv`,makeCsv(['Ngày','Khách','Trạng thái','Tổng đơn'],r.rows.map(row=>[row.day,row.value.customerName,row.value.status,row.value.total])))),table(['Ngày','Khách hàng','Trạng thái','Tổng đơn','Thao tác'],r.rows.slice(0,200).map(row=>[row.day,row.value.customerName,row.value.status,money(row.value.total),button('Mở hóa đơn',()=>openRecord(store,'orders',row.id,request))])));if(r.rows.length>200)section.append(node('p','Hiển thị 200 chứng từ đầu; tệp CSV chứa toàn bộ phạm vi đã tải.','muted'));out.append(section);}}finally{review.disabled=false;}});review.classList.add('primary');const manage=button('Kết quả kinh doanh tạm tính',async()=>{const v=++version;manage.disabled=true;out.replaceChildren(node('p','Đang tải dữ liệu theo kỳ…'));try{for(const store of state.store==='all'?Object.keys(state.config.stores):[state.store]){const alive=()=>v===version&&request===state.request;const parts=[];for(const name of ['orders','payroll','deliveries','businessEntries']){const data=await scanRows(api,store,name,{alive,max:2000});if(!data||!alive())return;parts.push(data);}if(!alive())return;const first=parts[0].meta;if(!first||parts.some(p=>p.truncated||!p.meta||p.meta.revision!==first.revision||p.meta.generation!==first.generation||(p.meta.adminEpoch??0)!==(first.adminEpoch??0))){out.append(node('p',storeName(store)+': Dữ liệu chưa đầy đủ hoặc vừa thay đổi. Tải lại.','error'));continue;}const result=managementReport(...parts.map(p=>p.rows),from.e.value,to.e.value);const section=card(storeName(store),'Theo ngày bán và kỳ lương; không phải dòng tiền.');const summary=table(['Chỉ tiêu','Số tiền'],result.rows.map(([label,value])=>[label,value===null?'Chưa đủ dữ liệu':money(value)]));summary.classList.add('management-table');section.append(summary);for(const w of result.warnings)section.append(node('p',w,'muted'));section.append(button('Xuất CSV kết quả',()=>download(`ket-qua-${store}.csv`,makeCsv(['Chỉ tiêu','Số tiền (đ)'],[...result.rows,...result.warnings.map(w=>[w,''])]))));out.append(section);}}finally{manage.disabled=false;}});const ledger=button('Chứng từ quản trị',async()=>{const v=++version;out.replaceChildren();for(const store of state.store==='all'?Object.keys(state.config.stores):[state.store]){const data=await scanRows(api,store,'businessEntries',{alive:()=>v===version&&request===state.request,max:2000});if(!data||v!==version||request!==state.request)return;const section=card(storeName(store),'Chứng từ mới, không suy lịch sử.');const rows=data.rows.map(r=>r.value);section.append(table(['Ngày','Loại','Nội dung','Số tiền','Thao tác'],rows.slice(0,200).map(r=>[r.date,ledgerLabels[r.kind]??'Chứng từ cũ',r.label,money(r.amount),button('Chi tiết',()=>openRecord(store,'businessEntries',r.id,request))])));section.append(button('Xuất CSV',()=>download(`chung-tu-${store}.csv`,makeCsv(['Ngày','Loại','Nội dung','Số tiền','Mã','Tham chiếu','Ghi chú'],rows.map(r=>[r.date,r.kind,r.label,r.amount,r.id,r.ref,r.note])))));if(data.truncated)section.append(node('p','Chưa tải đủ dữ liệu.','error'));out.append(section);}});panel.append(form,review,manage,ledger,out);if(state.config.commands?.['business.expense']){const section=card('Ghi chứng từ quản trị','Chọn đúng cửa hàng, nhập mã tham chiếu từ danh sách chứng từ. Mọi lần ghi đều phải xem trước.');const store=choose('Cửa hàng',Object.entries(state.config.stores)),kind=choose('Loại chứng từ',['expense','expenseReverse','salaryPay','salaryAdjust','supplierBill','supplierPay','supplierDueDate','fundOpen','fundClose','fundTransfer','otherIncome','otherExpense','capitalIn','capitalOut','dueDate'].filter(value=>state.config.commands?.['business.'+value]).map(value=>[value,ledgerLabels[value]])),ref=input('Mã tham chiếu (nếu có)'),label=input('Nội dung'),amount=input('Số tiền nguyên VND','number'),method=choose('Phương thức',[['cash','Tiền mặt'],['bank','Chuyển khoản'],['none','Không phát sinh tiền']]),date=input('Ngày chứng từ','date'),note=input('Ghi chú / hạn yyyy-MM-dd'),reason=input('Lý do ít nhất 4 từ'),preview=node('div');date.e.value=today;if(state.store!=='all')store.select.value=state.store;const fields=node('div',undefined,'field-grid');fields.append(store.wrap,kind.wrap,ref.wrap,label.wrap,amount.wrap,method.wrap,date.wrap,note.wrap,reason.wrap);let edit=0;for(const el of [store.select,kind.select,ref.e,label.e,amount.e,method.select,date.e,note.e,reason.e])el.addEventListener('input',()=>{edit++;preview.replaceChildren();});const planBtn=button('Xem trước chứng từ',async()=>{const n=++edit;const value=Number(amount.e.value||'0');if(!Number.isSafeInteger(value)||value<0||value>1000000000000)throw Error('Số tiền không hợp lệ.');planBtn.disabled=true;try{const plan=await api('admin/preview',{store:store.select.value,commands:[{type:'business.'+kind.select.value,id:crypto.randomUUID(),reason:reason.e.value,args:{ref:ref.e.value.trim(),label:label.e.value.trim(),amount:value,method:method.select.value,date:date.e.value,note:note.e.value}}]});if(n===edit&&request===state.request&&preview.isConnected)admin.presentPlan(preview,plan);}finally{planBtn.disabled=false;}});section.append(fields,planBtn,preview);panel.append(section);}}
 async function related(store,id,container,request){const value=await api(`admin/related/${encodeURIComponent(id)}?store=${encodeURIComponent(store)}`);if(request!==state.request||!container.isConnected)return;const panel=card('Hàng hóa và chứng từ liên quan',`${value.product.name} · ${storeName(store)}`);panel.append(node('p',`${value.product.lots?.length??0} lô hàng · ${value.orders.length} hóa đơn · ${value.moves} phiếu nhập/xuất · ${value.deliveries} chuyến giao`));panel.append(node('p',value.hasHistory?'Hàng đã có lịch sử. Hãy xử lý chứng từ sai và ngừng bán/ẩn hàng khi đủ điều kiện. Không xóa lịch sử để làm khớp số liệu.':'Chưa tìm thấy lịch sử trong dữ liệu thử. Có thể dùng chức năng xóa hàng chưa sử dụng; hệ thống sẽ kiểm tra lại trước khi lưu.'));panel.append(table(['Khách hàng','Trạng thái','Tổng đơn','Thao tác'],value.orders.slice(0,100).map(o=>[o.customerName,o.status,money(o.total),button('Xem hóa đơn',()=>openRecord(store,'orders',o.id,request))])));if(value.orders.length>100)panel.append(node('p','Hiển thị 100 hóa đơn đầu.','muted'));container.replaceChildren(panel);}
 async function identityEditor(store,row,request){
  const body=node('div'),action=choose('Thao tác',row?[['reset','Đổi mật khẩu tạm'],['disable','Khóa đăng nhập toàn hệ thống'],['enable','Mở lại đăng nhập'],['revoke','Thu hồi phiên đăng nhập'],['delete','Xóa vĩnh viễn tài khoản Firebase']]:[['create','Tạo tài khoản Firebase']]),email=input('Email đăng nhập','email'),name=input('Họ tên'),role=choose('Vai trò',[['sales','Nhân viên bán hàng'],['driver','Tài xế'],['other','Vị trí khác']]),reason=input('Lý do'),out=node('div');
  body.append(node('p','Xóa vĩnh viễn sẽ xóa danh tính đăng nhập và quyền tại cả hai cửa hàng nếu có; giữ lịch sử nghiệp vụ. Các thao tác đăng nhập khác giữ phạm vi hiện tại.'));if(row)body.append(node('p',row.displayName));if(row?.role==='owner'){for(const opt of [...action.select.options])if(opt.value!=='delete')opt.remove();}body.append(action.wrap);if(!row)body.append(email.wrap,name.wrap,role.wrap);body.append(reason.wrap);
  let version=0;for(const e of [action.select,email.e,name.e,role.select,reason.e])e.oninput=()=>{version++;out.replaceChildren();};
  const review=button('Xem trước thay đổi đăng nhập',async()=>{const v=++version;review.disabled=true;stage.lock(true);try{const p=await api('admin/auth-lifecycle/preview',{store,action:action.select.value,uid:row?.id,email:email.e.value,displayName:name.e.value,role:role.select.value,reason:reason.e.value});if(v!==version||request!==state.request)return;const summary=card('Xác nhận thay đổi Firebase Auth',p.account.email);summary.append(node('p','Cửa hàng: '+storeName(store)),node('p','Thao tác: '+action.select.options[action.select.selectedIndex].textContent),node('p','Nếu yêu cầu bị gián đoạn, kiểm tra nhật ký trước khi thử lại. Thu hồi phiên không bảo đảm token cũ hết hạn ngay trên mọi client.'));if(p.action==='delete')summary.append(node('p',p.otherBefore?'Xóa quyền ở cả Hai Sóc và Bảy Hải.':'Xóa quyền ở cửa hàng đã chọn.'),node('p','Xóa vĩnh viễn danh tính Firebase. Không thể hoàn tác bằng nút khôi phục chứng từ; lịch sử bán hàng được giữ nguyên.','error'));const password=input('Mật khẩu tạm (ít nhất 12 ký tự)','password');password.e.autocomplete='new-password';const needs=['create','reset'].includes(p.action);if(needs)summary.append(password.wrap,node('p','Người dùng phải đổi mật khẩu khi đăng nhập. Không lưu mật khẩu vào nhật ký.'));const check=node('input');check.type='checkbox';const label=node('label',undefined,'check-confirm');label.append(check,node('span','Tôi xác nhận thao tác trên tài khoản này.'));const apply=button('Xác nhận thực hiện',async()=>{if(!check.checked||v!==version||request!==state.request)return;apply.disabled=true;check.disabled=true;confirmStage.lock(true);try{await api('admin/auth-lifecycle/apply',{id:p.id,digest:p.digest,confirm:true,...(needs?{password:password.e.value}:{})});await saved('Đã hoàn tất thay đổi đăng nhập.');}finally{password.e.value='';confirmStage.lock(false);check.checked=false;check.disabled=false;apply.disabled=true;}});apply.disabled=true;check.onchange=()=>apply.disabled=!check.checked;summary.append(label,apply);const confirmStage=openScreen('Xác nhận thao tác Auth',summary,{step:'Bước 3 · Xác nhận'});}finally{stage.lock(false);review.disabled=false;}});body.append(review,out);const stage=openScreen('Quản lý đăng nhập Firebase',body,{step:'Bước 2 · Thao tác Auth'});
 }
 async function accounts(request){if(!state.config.profileMode)return false;const store=state.store==='all'?'bay-hai':state.store;const panel=card('Tài khoản và quyền cửa hàng',state.config.profileMode==='iam-existing'?'Thay đổi quyền tại cửa hàng cho hồ sơ đã tồn tại. Không tạo hoặc xóa tài khoản đăng nhập Firebase.':state.config.profileMode==='iam-lookup'?'Cấp quyền cửa hàng cho email Firebase đã tồn tại. Khóa quyền tại cửa hàng không khóa đăng nhập toàn hệ thống.':state.config.profileMode==='demo'?'Tài khoản mẫu trên máy này; không phải tài khoản đăng nhập Firebase. Có thể tập cấp quyền và khóa tài khoản.':'Cấp hoặc thay đổi quyền tại cửa hàng cho tài khoản đăng nhập đã tồn tại trong môi trường thử. Có thể cấp quyền cho unified-test-new@example.test. Khóa tại cửa hàng không khóa tài khoản ở mọi cửa hàng.');$('content').append(panel);const data=await api('admin/profiles?store='+store);if(request!==state.request)return true;const editor=node('div'),roleName=role=>formatValue('role',role);const edit=row=>{editor.replaceChildren();const section=card(row?'Chỉnh sửa quyền cửa hàng':'Cấp quyền cửa hàng',storeName(store)),name=input('Họ tên'),role=choose('Vai trò',[['owner','Chủ cửa hàng'],['sales','Nhân viên bán hàng'],['driver','Tài xế'],['other','Vị trí khác']]),status=choose('Trạng thái',[['active','Cho phép sử dụng'],['locked','Khóa tại cửa hàng']]),reason=input('Lý do thay đổi'),email=input('Email đăng nhập','email'),result=node('div');name.e.value=row?.displayName??'';role.select.value=row?.role??'sales';status.select.value=row?.active===false?'locked':'active';const form=node('div',undefined,'field-grid');form.append(name.wrap,role.wrap,status.wrap,reason.wrap);if(!row&&['emulator','iam-lookup'].includes(state.config.profileMode))form.append(email.wrap);section.append(form);let version=0;for(const e of [name.e,role.select,status.select,reason.e,email.e]){e.oninput=()=>{version++;result.replaceChildren();};}const review=button('Xem trước thay đổi quyền',async()=>{const v=++version;result.replaceChildren();review.disabled=true;try{const plan=await api('admin/profiles/preview',{store,id:row?.id,email:!row&&['emulator','iam-lookup'].includes(state.config.profileMode)?email.e.value:undefined,displayName:name.e.value,role:role.select.value,active:status.select.value==='active',reason:reason.e.value});if(v!==version||request!==state.request)return;const summary=card('Xác nhận quyền cửa hàng',plan.after.displayName);summary.append(node('p',`Trước: ${plan.before?roleName(plan.before.role)+' · '+(plan.before.active?'Đang hoạt động':'Đã khóa'):'Chưa có quyền'}`),node('p',`Sau: ${roleName(plan.after.role)} · ${plan.after.active?'Được sử dụng':'Đã khóa'}`));const check=node('input');check.type='checkbox';const label=node('label',undefined,'check-confirm');label.append(check,node('span','Tôi xác nhận thay đổi quyền tại cửa hàng này.'));const apply=button('Lưu quyền cửa hàng',async()=>{if(!check.checked||v!==version||request!==state.request)return;apply.disabled=true;check.disabled=true;confirmStage.lock(true);try{await api('admin/profiles/apply',{id:plan.id,digest:plan.digest,confirm:true});await saved('Đã lưu quyền cửa hàng thành công.');}finally{confirmStage.lock(false);check.disabled=false;apply.disabled=!check.checked;}});apply.classList.add('primary');apply.disabled=true;check.onchange=()=>apply.disabled=!check.checked;summary.append(label,apply);const confirmStage=openScreen('Xác nhận quyền cửa hàng',summary,{step:'Bước 3 · Kiểm tra và xác nhận'});}finally{review.disabled=false;}});section.append(review,result);openScreen(row?'Chỉnh sửa quyền cửa hàng':'Cấp quyền cửa hàng',section,{step:'Bước 2 · Chỉnh sửa'});};if(state.config.profileMode!=='iam-existing')panel.append(button(state.config.profileMode==='demo'?'+ Thêm tài khoản mẫu':'+ Cấp quyền tài khoản có sẵn',()=>edit(null)));if(state.config.authLifecycle)panel.append(button('+ Tạo tài khoản Firebase',()=>identityEditor(store,null,request)));panel.append(table(['Họ tên','Vai trò','Trạng thái','Thao tác'],data.rows.map(row=>{const actions=node('div');actions.append(button('Đổi quyền / khóa',()=>edit(row)));if(state.config.authLifecycle)actions.append(button('Đăng nhập / mật khẩu',()=>identityEditor(store,row,request)));return [row.displayName,roleName(row.role),row.active?'Đang hoạt động':'Đã khóa',actions];})),editor);const history=card('Lịch sử thay đổi quyền',state.config.profileMode==='iam-existing'?'Các lần đổi quyền từ Super Admin.':'Các lần sửa từ Super Admin trong môi trường thử.');if(data.historyError||!Array.isArray(data.history)){history.append(node('p',`Chưa tải được lịch sử quyền (${data.historyError?.code??'INVALID_RESPONSE'}). Không coi đây là lịch sử trống.`,'error'),button('Tải lại tài khoản',()=>load()));}else{history.append(table(['Ngày','Họ tên','Vai trò sau sửa','Trạng thái'],data.history.map(r=>[formatValue('at',r.at),r.after?.displayName??'Chưa xác định',roleName(r.after?.role),r.after?.active===true?'Đang hoạt động':r.after?.active===false?'Đã khóa':'Chưa xác định'])));}panel.append(history);if(state.config.authLifecycle){const authHistory=card('Nhật ký đăng nhập Firebase','Đang xử lý = cần kiểm tra thủ công nếu thao tác đã bị gián đoạn; không tự lặp lại.');try{const j=await api('admin/auth-lifecycle?store='+store);if(request!==state.request)return true;if(!Array.isArray(j.rows))throw new Error('Nhật ký không hợp lệ.');authHistory.append(table(['Ngày','UID','Thao tác','Trạng thái'],j.rows.map(r=>[formatValue('at',r.at),r.uid,r.action,r.state==='done'?'Hoàn tất':'Cần đối chiếu'])));}catch(e){if(request!==state.request)return true;authHistory.append(node('p','Chưa tải được nhật ký đăng nhập. '+e.message,'error'),button('Tải lại tài khoản',()=>load()));}panel.append(authHistory);}return true;}
 return {related,render:async(page,request)=>{const pages={transfer,importPage,reports,suppliers,quotes};if(page==='accounts')return accounts(request);if(!pages[page])return false;await pages[page](request);return true;}};
}
