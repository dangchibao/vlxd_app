// Typed editor for the existing sandbox command contract. No direct writes.
// All values still pass the authoritative Dart/domain and CAS preview checks.
export function scaledQuantity(text) {
  const match = /^(\d+)(?:[.,](\d{1,4}))?$/.exec(String(text).trim());
  if (!match) throw Error('Số lượng cần là số không âm, tối đa 4 chữ số thập phân (không dùng dấu phân nhóm).');
  const value = BigInt(match[1]) * 10000n + BigInt((match[2] ?? '').padEnd(4, '0'));
  if (value > BigInt(Number.MAX_SAFE_INTEGER)) throw Error('Số lượng vượt giới hạn an toàn.');
  return Number(value);
}
const qtyText = value => Number.isSafeInteger(value) ? `${Math.floor(value / 10000)}${value % 10000 ? '.' + String(value % 10000).padStart(4,'0').replace(/0+$/,'') : ''}` : '';
const names = { code:'Mã hàng',name:'Tên hàng / khách',size:'Quy cách',unit:'Đơn vị chính',secondaryUnit:'Đơn vị phụ',ratio:'Một đơn vị phụ bằng bao nhiêu đơn vị chính',price:'Giá bán / đơn vị chính (đ)',minimum:'Ngưỡng cảnh báo tồn',supplier:'Nhà cung cấp',note:'Ghi chú',images:'Ảnh (mỗi URL một dòng)',active:'Đang hoạt động',area:'Số lượng theo đơn vị chính',initialArea:'Lượng nhập ban đầu',cost:'Giá vốn / đơn vị chính (đ)',date:'Ngày nhập',lotId:'Mã lô',lotQuantities:'Số lượng từng lô (JSON, scale 10.000)',customerName:'Tên khách trên hóa đơn',customerPhone:'Số điện thoại trên hóa đơn',customerAddress:'Địa chỉ trên hóa đơn',soldAt:'Ngày bán',customerId:'ID khách hàng',ship:'Phí giao (đ)',discount:'Giảm giá (đ)',hold:'Giữ hàng',cashReturned:'Đã thực sự hoàn tiền',refundMethod:'Phương thức hoàn tiền',paymentId:'Mã khoản thu',amount:'Số tiền (đ)',receivable:'Tổng phải thu đúng sau điều chỉnh (đ)',received:'Tổng đã thu đúng sau điều chỉnh (đ)',phone:'Điện thoại',address:'Địa chỉ',orderId:'ID hóa đơn',driver:'Tài xế',vehicle:'Phương tiện',fee:'Phí giao (đ)',salary:'Lương (đ)',advance:'Ứng lương (đ)',collection:'Collection',patch:'Trường cần sửa (JSON)',productId:'ID hàng hóa',basePrice:'Giá / đơn vị chính (đ)',saleUnit:'Đơn vị bán trên hóa đơn',saleQuantity:'Số lượng bán'};
const scaled = new Set(['area','initialArea','ratio','minimum']);
const ints = new Set(['price','cost','basePrice','ship','discount','amount','receivable','received','fee','salary','advance']);
const booleans = new Set(['active','hold','cashReturned']);
const schemas = {
  'product.save':['code','name','size','unit','secondaryUnit','ratio','price','supplier','minimum','note','images'],
  'product.correctUnit':['unit','secondaryUnit','ratio','price','lotQuantities'],
  'stock.receive':['lotId','date','area','cost'], 'lot.correct':['lotId','area','initialArea','cost','date'],
  'order.metadata':['customerName','customerPhone','customerAddress','note','soldAt'],
  'order.replace':['ship','discount','hold','customerId','customerName','customerPhone','customerAddress','soldAt'],
  'order.cancel':['cashReturned','refundMethod'], 'payment.correct':['paymentId','amount'], 'payment.receive':['amount'], 'debt.adjust':['receivable','received'],
  'customer.save':['name','phone','address'], 'delivery.save':['orderId','driver','vehicle','address','fee','cost','note','images'],
  'payroll.correct':['salary','advance'], 'json.patch':['collection','patch']
};
const required = { 'product.save':['code','name','unit','price','ratio','minimum'], 'stock.receive':['lotId','date','area','cost'], 'lot.correct':['lotId','area','cost'], 'order.replace':['ship','discount','hold'], 'payment.correct':['paymentId','amount'], 'payment.receive':['amount'], 'payroll.correct':['salary','advance'], 'debt.adjust':['receivable','received'], 'customer.save':['name'], 'product.correctUnit':['unit','secondaryUnit','ratio','price','lotQuantities'], 'delivery.save':['orderId','driver','address','fee','cost'], 'json.patch':['collection','patch'] };
function el(tag,text,cls) {const n=document.createElement(tag);if(text!==undefined)n.textContent=text;if(cls)n.className=cls;return n;}
function field(key, val, must = false, labelOverride, options, compact=false) {
  const label=labelOverride??names[key]??key;
  const wrap=el('label',label), element=el(options?'select':key==='images'||key==='lotQuantities'||key==='patch'?'textarea':'input');
  wrap.className='field'; element.setAttribute('aria-label',label);
  const present = val !== undefined;
  if(options){const blank=el('option',must?'Chọn hàng hóa / chứng từ':'Không thay đổi / không chọn');blank.value='';element.append(blank);for(const item of options){const opt=el('option',item.label);opt.value=item.id;element.append(opt);}if(val&&!options.some(o=>o.id===val)){const opt=el('option','Bản ghi hiện tại (ngoài danh sách đã tải)');opt.value=val;element.append(opt);}element.value=val??'';}
  else if(booleans.has(key)) {element.type='checkbox';element.checked=val===true;wrap.classList.add('boolean-field');}
  else if(scaled.has(key)) {element.inputMode='decimal';element.value=qtyText(val);element.placeholder='Ví dụ: 1,5';}
  else if(ints.has(key)) {element.inputMode='numeric';element.value=Number.isSafeInteger(val)?String(val):'';element.placeholder='Nhập số nguyên VND';}
  else if(key==='images') {element.value=Array.isArray(val)?val.join('\n'):'';element.rows=3;}
  else if(key==='lotQuantities'||key==='patch') {element.value=JSON.stringify(val??{},null,2);element.rows=3;}
  else if(key==='date'||key==='soldAt'){element.type='datetime-local';const d=new Date(val??'');element.value=Number.isFinite(d.getTime())?new Date(d.getTime()-d.getTimezoneOffset()*60000).toISOString().slice(0,16):'';}else {element.value=val??'';}
  const initialDisplay=element.value;wrap.append(element);
  return {wrap, read(strict=true){
    if(booleans.has(key)) return [key,element.checked];
    const text=element.value.trim();
    if(!text && (scaled.has(key)||ints.has(key))) {if(must&&strict)throw Error('Chưa nhập '+(names[key]??key));return null;}
    if(scaled.has(key)) return [key,scaledQuantity(text)];
    if(ints.has(key)) {if(!/^-?\d+$/.test(text)||!Number.isSafeInteger(Number(text)))throw Error('Giá trị tiền phải là số nguyên an toàn: '+names[key]);return [key,Number(text)];}
    if(key==='images') return [key,text.split(/\r?\n/).map(x=>x.trim()).filter(Boolean)];
    if(key==='patch'||key==='lotQuantities')return [key,JSON.parse(text||'{}')];
    if(key==='date'||key==='soldAt'){if(!text){if(must&&strict)throw Error('Chưa chọn ngày.');return null;}if(text===initialDisplay&&present)return [key,val];const d=new Date(text);if(!Number.isFinite(d.getTime()))throw Error('Ngày giờ không hợp lệ.');return [key,d.toISOString()];}
    if(key==='saleQuantity')return [key,text||null];
    if(!text&&!present&&!must)return null;
    if(must&&strict&&!text&&key!=='secondaryUnit')throw Error('Chưa nhập '+(names[key]??key));
    return [key,text];
  }};
}
function lotFields(values){const wrap=el('section',undefined,'line-editor');wrap.append(el('h4','Số lượng từng lô sau điều chỉnh'));const entries=Object.entries(values).map(([id,value],index)=>{const f=field('area',value,true,`Lô ${index+1} — số lượng mới`);wrap.append(f.wrap);return [id,f];});return {wrap,read(strict=true){return ['lotQuantities',Object.fromEntries(entries.map(([id,f])=>[id,f.read(strict)?.[1]??values[id]]))];}};}
export function createArgsEditor(type, initial, changed, choices={}, compact=false) {
  const root=el('div',undefined,'args-editor'), grid=el('div',undefined,'field-grid'), hint=el('p','Nhập số lượng theo đơn vị đang hiển thị, tối đa 4 chữ số lẻ. Nhập tiền bằng đồng, không dùng dấu phân cách hàng nghìn. Hệ thống sẽ kiểm tra lại trước khi lưu.','muted');
  const advanced=el('details'), summary=el('summary','Tham số JSON nâng cao'), json=el('textarea');json.setAttribute('aria-label','Tham số JSON');json.value=JSON.stringify(initial??{},null,2);advanced.append(summary,json);
  let fields=[], lines=[], rawMode=false, last=structuredClone(initial??{});
  function build(value){
    fields=[];lines=[];grid.replaceChildren();const technical=el('details',undefined,'technical');technical.append(el('summary','Thông tin bổ sung / kỹ thuật'));const technicalGrid=el('div',undefined,'field-grid');technical.append(technicalGrid);
    for(const key of [...new Set([...(schemas[type]??[]),...Object.keys(value).filter(k=>k!=='lines')])]) {const label=type==='delivery.save'&&key==='cost'?'Chi phí giao hàng (đ)':({productId:'Hàng hóa',customerId:'Khách hàng (nếu đổi)',orderId:'Hóa đơn liên quan',date:'Ngày nhập',soldAt:'Ngày bán'})[key];const f=key==='lotQuantities'&&compact&&value[key]&&typeof value[key]==='object'&&!Array.isArray(value[key])?lotFields(value[key]):field(key,value[key],(required[type]??[]).includes(key),label,choices[key],compact);fields.push(f);const hide=compact&&['lotId','paymentId'].includes(key)&&value[key]!==undefined||compact&&['images','soldAt','patch','collection'].includes(key);(hide?technicalGrid:grid).append(f.wrap);}
    if(type==='order.replace'){
      const group=el('section',undefined,'line-editor');group.append(el('h4','Dòng hàng thay thế'),el('p','Số lượng theo đơn vị chính phải khớp số lượng và đơn vị bán trên hóa đơn. Kiểm tra trước khi lưu.','muted'));
      const list=el('div');
      const addLine=(row)=>{const panel=el('div',undefined,'line-item'), head=el('div',undefined,'section-head'), fs=['productId','area','basePrice','saleUnit','saleQuantity','note'].map(key=>field(key,row[key],['productId','area','basePrice'].includes(key),key==='productId'?'Hàng hóa':undefined,choices[key],compact));const item={panel,fields:fs};const del=el('button','Bỏ dòng','danger-outline');del.type='button';del.onclick=()=>{lines=lines.filter(x=>x!==item);panel.remove();changed();};head.append(el('strong','Dòng hàng'),del);const body=el('div',undefined,'field-grid');for(const f of fs)body.append(f.wrap);panel.append(head,body);list.append(panel);lines.push(item);};
      for(const row of value.lines??[])addLine(row);
      const add=el('button','+ Thêm dòng hàng');add.type='button';add.onclick=()=>{addLine({});changed();};group.append(list,add);grid.append(group);
    }
    if(!fields.length&&type!=='order.replace')grid.append(el('p','Thao tác không cần nhập thêm thông tin. Vui lòng kiểm tra đối tượng và nhập lý do.','muted'));if(technicalGrid.childElementCount)grid.append(technical);
  }
  function collect(strict=true){const out=Object.fromEntries(fields.map(f=>f.read(strict)).filter(Boolean));if(type==='order.replace'){if(strict&&!lines.length)throw Error('Cần ít nhất một dòng hàng.');out.lines=lines.map(item=>Object.fromEntries(item.fields.map(f=>f.read(strict)).filter(Boolean)));}return out;}
  build(last);root.append(hint,grid,advanced);
  // Explicit switch: opening advanced JSON captures the current typed values;
  // closing attempts to restore form values without silently losing invalid JSON.
  const mode=el('button','Mở trình sửa dữ liệu nâng cao');mode.type='button';
  advanced.open=false;advanced.hidden=true;root.insertBefore(mode,advanced);
  mode.onclick=()=>{try{if(!rawMode){json.value=JSON.stringify(collect(false),null,2);rawMode=true;grid.hidden=true;advanced.hidden=false;advanced.open=true;mode.textContent='Quay lại biểu mẫu';}else{const parsed=JSON.parse(json.value);if(!parsed||typeof parsed!=='object'||Array.isArray(parsed))throw Error('JSON phải là object.');build(parsed);rawMode=false;grid.hidden=false;advanced.hidden=true;mode.textContent='Mở trình sửa dữ liệu nâng cao';}changed();}catch(e){const old=root.querySelector('.editor-error');old?.remove();root.append(el('p',e.message,'error editor-error'));}};
  root.addEventListener('input',()=>{root.querySelector('.editor-error')?.remove();changed();});
  return {root,read:()=>rawMode?JSON.parse(json.value):collect()};
}
