import {scanRows,rowTitle,formatValue,isRetired,makeCsv,normalizeSearch} from './friendly-ui.js';
import {scaledQuantity} from './form-ui.js';
import {importColumns,importRows,salesReport} from './business-ui.js';
export function workflowUI({state,$,node,button,card,api,run,load,admin,openRecord,money}){
 const storeName=s=>state.config.stores[s]??s;
 const choose=(label,items)=>{const select=node('select'),wrap=node('label',label);select.setAttribute('aria-label',label);for(const [v,t] of items){const o=node('option',t);o.value=v;select.append(o);}wrap.append(select);return {select,wrap};};
 const input=(label,type='text')=>{const e=node('input'),wrap=node('label',label);e.type=type;e.setAttribute('aria-label',label);wrap.append(e);return {e,wrap};};
 const download=(name,text)=>{const url=URL.createObjectURL(new Blob([text],{type:'text/csv;charset=utf-8'}));const a=node('a');a.href=url;a.download=name;a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);};
 const table=(headers,rows)=>{const wrap=node('div',undefined,'table-wrap'),t=node('table'),head=node('thead'),tr=node('tr');for(const h of headers)tr.append(node('th',h));head.append(tr);t.append(head);const body=node('tbody');for(const row of rows){const tr=node('tr');for(const cell of row){const td=node('td');if(cell instanceof Node)td.append(cell);else td.textContent=String(cell??'—');tr.append(td);}body.append(tr);}t.append(body);wrap.append(t);return wrap;};
 const valid=()=>!state.config.readOnly;
 async function transfer(request) {
  const panel=card('Chuyển hàng giữa hai cửa hàng','Chọn lô gửi và hàng nhận, rồi xem trước phiếu chuyển.');
  $('content').append(panel);
  if(!valid()){panel.append(node('p','Chức năng đang khóa.','muted'));return;}
  const stores=Object.entries(state.config.stores);
  const source=choose('Cửa hàng gửi',stores);
  source.select.value=state.store==='all'?'bay-hai':state.store;
  const other=()=>source.select.value==='bay-hai'?'hai-soc':'bay-hai';
  const target=node('p'), product=choose('Hàng gửi',[['','Chọn hàng']]), lot=choose('Lô xuất',[['','Chọn lô']]);
  const search=input('Tìm hàng nhận theo tên, mã, quy cách'), qty=input('Số lượng gửi'), reason=input('Lý do chuyển hàng');
  const newCode=input('Mã hàng mới ở cửa hàng nhận'), picked=node('p'), results=node('div'), out=node('div');
  newCode.wrap.hidden=true;
  const checkbox=label=>{const el=document.createElement('input'),wrap=node('label',undefined,'check-confirm');el.type='checkbox';wrap.append(el,node('span',label));return {el,wrap};};
  const conversion=checkbox('Xác nhận dùng quy đổi đã khai báo'), remember=checkbox('Ghi nhớ cặp hàng trên trình duyệt này');
  const form=node('div',undefined,'field-grid');
  form.append(source.wrap,product.wrap,lot.wrap,qty.wrap,reason.wrap);
  panel.append(form,target,search.wrap,results,picked,newCode.wrap,conversion.wrap,remember.wrap);
  const newProduct=Symbol();
  let sources=[], destinations=[], selected='', version=0, epoch=0;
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
  function pick(id){
   selected=id;conversion.el.checked=false;invalidate();
   const row=destinations.find(r=>r.id===id)?.value;
   conversion.wrap.hidden=!row||row.unit===from()?.unit;
   newCode.wrap.hidden=id!==newProduct;
   picked.textContent=row?`Hàng nhận đã chọn · ${row.code} · ${row.name}`:id===newProduct?'Sao chép danh mục và nhập lô mới':'Chưa chọn hàng nhận';
   if(id===newProduct)newCode.e.value=from()?.code??'';
  }
  function suggest(){
   results.replaceChildren();
   const p=from();if(!p)return;
   const remembered=links().find(entry=>entry[source.select.value==='bay-hai'?0:1]===p.id);
   const linked=remembered?.[source.select.value==='bay-hai'?1:0];
   const query=terms(search.e.value), words=new Set(terms([p.name,p.brand,p.size,p.unit,p.secondaryUnit].join(' ')));
   const matches=destinations.filter(({value})=>query.every(word=>normalizeSearch(descriptor(value)).includes(word)));
   const ranked=matches.map(row=>({row,score:(row.id===linked?10000:0)+terms(descriptor(row.value)).filter(word=>words.has(word)).length}));
   ranked.sort((a,b)=>b.score-a.score);
   for(const {row:{id,value}} of ranked.slice(0,10)){
    const action=button(`${id===linked?'Đã liên kết · ':''}${value.code} · ${value.name}`,()=>pick(id));
    const photo=value.images?.[0];
    if(typeof photo==='string'&&photo.length<=1000000&&/^[A-Za-z0-9+/]+={0,2}$/.test(photo)){
     const image=document.createElement('img');image.src='data:image/'+(photo.startsWith('/9j/')?'jpeg':photo.startsWith('UklGR')?'webp':'png')+';base64,'+photo;image.alt='';image.width=36;image.height=36;action.prepend(image);
    }
    const item=node('div');item.append(action,node('small',` ${value.size??''} · ${value.unit??'—'} · ${money(value.price)} · khả dụng ${formatValue('area',available(value))}`));results.append(item);
   }
   if(ranked.length>10)results.append(node('p','Nhập thêm từ khóa để thu hẹp kết quả.','muted'));
   if(linked)results.append(button('Hủy liên kết đã nhớ',()=>{saveLink(p.id,linked,true);pick('');suggest();}));
   results.append(button('Sao chép thành hàng mới',()=>pick(newProduct)));
  }
  function sourceProductChanged(){
   const p=from();lot.select.replaceChildren(option('','Chọn lô'));
   for(const [i,l] of (p?.lots??[]).entries())if(l.area>l.reserved)lot.select.append(option(l.id,`Lô ${l.lotNumber??i+1} · khả dụng ${formatValue('area',l.area-l.reserved)} ${p.unit} · giá vốn ${money(l.cost)}`));
   search.e.value='';remember.el.checked=false;pick('');suggest();
  }
  async function refresh(){
   const n=++epoch, alive=()=>n===epoch&&request===state.request;
   sources=[];destinations=[];product.select.replaceChildren(option('','Đang tải…'));sourceProductChanged();
   target.textContent='Cửa hàng nhận · '+storeName(other());
   const [a,b]=await Promise.all([source.select.value,other()].map(store=>scanRows(api,store,'products',{alive,max:2000})));
   if(!alive()||!a||!b)return;
   if(a.truncated||b.truncated)throw Error('Danh mục chưa tải đầy đủ.');
   sources=a.rows.filter(r=>!isRetired(r.value));destinations=b.rows.filter(r=>!isRetired(r.value));
   product.select.replaceChildren(option('','Chọn hàng'),...sources.map(r=>option(r.id,`${r.value.code} · ${r.value.name}`)));
  }
  source.select.onchange=()=>run(refresh);product.select.onchange=sourceProductChanged;search.e.oninput=suggest;
  for(const e of [lot.select,qty.e,reason.e,newCode.e,conversion.el,remember.el])e.addEventListener('input',invalidate);
  const review=button('Xem trước phiếu chuyển',async()=>{
   if(!from()||!lot.select.value||!selected)throw Error('Chọn hàng gửi, lô xuất và hàng nhận.');
   invalidate();const v=version;review.disabled=true;
   const save=remember.el.checked;
   try {
    const plan=await api('admin/transfer/preview',{source:source.select.value,target:other(),productId:from().id,
     ...(selected===newProduct?{newCode:newCode.e.value}:{destinationProductId:selected}),confirmConversion:conversion.el.checked,
     lotId:lot.select.value,quantity:scaledQuantity(qty.e.value),reason:reason.e.value});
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
 async function reports(request){const panel=card('Báo cáo bán hàng theo ngày','Tổng giá trị đơn hiện có trạng thái Đã bán, theo ngày bán (giờ Việt Nam). Không phải doanh thu thuế hoặc tổng thu tiền trong kỳ; đơn đã hủy/thay thế không cộng vào.');$('content').append(panel);const from=input('Từ ngày','date'),to=input('Đến ngày','date'),out=node('div');const today=new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Ho_Chi_Minh'}).format(new Date());from.e.value=today.slice(0,7)+'-01';to.e.value=today;const form=node('div',undefined,'field-grid');form.append(from.wrap,to.wrap);let version=0;for(const e of [from.e,to.e])e.onchange=()=>{version++;out.replaceChildren();};const review=button('Xem báo cáo',async()=>{const v=++version;out.replaceChildren(node('p','Đang tải chứng từ…'));review.disabled=true;try{const stores=state.store==='all'?Object.keys(state.config.stores):[state.store],results=[];for(const store of stores){const data=await scanRows(api,store,'orders',{alive:()=>request===state.request&&v===version,max:2000});if(!data)return;const report=salesReport(data.rows,from.e.value,to.e.value);results.push({store,report,truncated:data.truncated});}if(v!==version||request!==state.request)return;out.replaceChildren();for(const {store,report:r,truncated} of results){const section=card(storeName(store),`${r.sold} đơn đã bán · ${r.held} đơn giữ hàng · ${r.other} chứng từ khác`);section.append(node('strong',truncated||r.total===null?'Tổng chưa xác định đầy đủ':money(r.total),'report-total'));if(truncated||r.unknownDates||r.unknownAmounts)section.append(node('p','Có chứng từ ngoài giới hạn hoặc thiếu ngày/số tiền. Không dùng tổng này để quyết toán.','error'));section.append(button('Xuất danh sách chứng từ CSV',()=>download(`bao-cao-${store}.csv`,makeCsv(['Ngày','Khách','Trạng thái','Tổng đơn'],r.rows.map(row=>[row.day,row.value.customerName,row.value.status,row.value.total])))),table(['Ngày','Khách hàng','Trạng thái','Tổng đơn','Thao tác'],r.rows.slice(0,200).map(row=>[row.day,row.value.customerName,row.value.status,money(row.value.total),button('Mở hóa đơn',()=>openRecord(store,'orders',row.id,request))])));if(r.rows.length>200)section.append(node('p','Hiển thị 200 chứng từ đầu; tệp CSV chứa toàn bộ phạm vi đã tải.','muted'));out.append(section);}}finally{review.disabled=false;}});review.classList.add('primary');panel.append(form,review,out);}
 async function related(store,id,container,request){const value=await api(`admin/related/${encodeURIComponent(id)}?store=${encodeURIComponent(store)}`);if(request!==state.request||!container.isConnected)return;const panel=card('Hàng hóa và chứng từ liên quan',`${value.product.name} · ${storeName(store)}`);panel.append(node('p',`${value.product.lots?.length??0} lô hàng · ${value.orders.length} hóa đơn · ${value.moves} phiếu nhập/xuất · ${value.deliveries} chuyến giao`));panel.append(node('p',value.hasHistory?'Hàng đã có lịch sử. Hãy xử lý chứng từ sai và ngừng bán/ẩn hàng khi đủ điều kiện. Không xóa lịch sử để làm khớp số liệu.':'Chưa tìm thấy lịch sử trong dữ liệu thử. Có thể dùng chức năng xóa hàng chưa sử dụng; hệ thống sẽ kiểm tra lại trước khi lưu.'));panel.append(table(['Khách hàng','Trạng thái','Tổng đơn','Thao tác'],value.orders.slice(0,100).map(o=>[o.customerName,o.status,money(o.total),button('Xem hóa đơn',()=>openRecord(store,'orders',o.id,request))])));if(value.orders.length>100)panel.append(node('p','Hiển thị 100 hóa đơn đầu.','muted'));container.replaceChildren(panel);}
 async function accounts(request){if(!state.config.profileMode)return false;const store=state.store==='all'?'bay-hai':state.store;const panel=card('Tài khoản và quyền cửa hàng',state.config.profileMode==='demo'?'Tài khoản mẫu trên máy này; không phải tài khoản đăng nhập Firebase. Có thể tập cấp quyền và khóa tài khoản.':'Cấp hoặc thay đổi quyền tại cửa hàng cho tài khoản đăng nhập đã tồn tại trong môi trường thử. Khóa tại cửa hàng không khóa tài khoản ở mọi cửa hàng.');$('content').append(panel);const data=await api('admin/profiles?store='+store);if(request!==state.request)return true;const editor=node('div'),roleName=role=>formatValue('role',role);const edit=row=>{editor.replaceChildren();const section=card(row?'Chỉnh sửa quyền cửa hàng':'Cấp quyền cửa hàng',storeName(store)),name=input('Họ tên'),role=choose('Vai trò',[['owner','Chủ cửa hàng'],['sales','Nhân viên bán hàng'],['driver','Tài xế'],['other','Vị trí khác']]),status=choose('Trạng thái',[['active','Cho phép sử dụng'],['locked','Khóa tại cửa hàng']]),reason=input('Lý do thay đổi'),email=input('Email đăng nhập','email'),result=node('div');name.e.value=row?.displayName??'';role.select.value=row?.role??'sales';status.select.value=row?.active===false?'locked':'active';const form=node('div',undefined,'field-grid');form.append(name.wrap,role.wrap,status.wrap,reason.wrap);if(!row&&state.config.profileMode==='emulator')form.append(email.wrap);section.append(form);let version=0;for(const e of [name.e,role.select,status.select,reason.e,email.e]){e.oninput=()=>{version++;result.replaceChildren();};}const review=button('Xem trước thay đổi quyền',async()=>{const v=++version;result.replaceChildren();review.disabled=true;try{const plan=await api('admin/profiles/preview',{store,id:row?.id,email:!row&&state.config.profileMode==='emulator'?email.e.value:undefined,displayName:name.e.value,role:role.select.value,active:status.select.value==='active',reason:reason.e.value});if(v!==version||request!==state.request)return;const summary=card('Xác nhận quyền cửa hàng',plan.after.displayName);summary.append(node('p',`Trước: ${plan.before?roleName(plan.before.role)+' · '+(plan.before.active?'Đang hoạt động':'Đã khóa'):'Chưa có quyền'}`),node('p',`Sau: ${roleName(plan.after.role)} · ${plan.after.active?'Được sử dụng':'Đã khóa'}`));const check=node('input');check.type='checkbox';const label=node('label',undefined,'check-confirm');label.append(check,node('span','Tôi xác nhận thay đổi quyền tại cửa hàng này.'));const apply=button('Lưu quyền cửa hàng',async()=>{if(!check.checked)return;apply.disabled=true;try{await api('admin/profiles/apply',{id:plan.id,digest:plan.digest,confirm:true});await load();}finally{apply.disabled=!check.checked;}});apply.classList.add('primary');apply.disabled=true;check.onchange=()=>apply.disabled=!check.checked;summary.append(label,apply);result.append(summary);}finally{review.disabled=false;}});section.append(review,result);editor.append(section);};panel.append(button(state.config.profileMode==='demo'?'+ Thêm tài khoản mẫu':'+ Cấp quyền tài khoản có sẵn',()=>edit(null)),table(['Họ tên','Vai trò','Trạng thái','Thao tác'],data.rows.map(row=>[row.displayName,roleName(row.role),row.active?'Đang hoạt động':'Đã khóa',button('Đổi quyền / khóa',()=>edit(row))])),editor);const history=card('Lịch sử thay đổi quyền','Các lần sửa từ Super Admin trong môi trường thử.');history.append(table(['Ngày','Họ tên','Vai trò sau sửa','Trạng thái'],data.history.map(r=>[formatValue('at',r.at),r.after.displayName,roleName(r.after.role),r.after.active?'Đang hoạt động':'Đã khóa'])));panel.append(history);return true;}
 return {related,render:async(page,request)=>{const pages={transfer,importPage,reports};if(page==='accounts')return accounts(request);if(!pages[page])return false;await pages[page](request);return true;}};
}
