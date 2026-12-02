import {productUnits,conversionText,conversionRatio,validateUnitPair,canonicalUnit,baseAreaFromSale,invoiceEstimate,photoSource} from './unit-edit.js';
// Typed editor for the existing sandbox command contract. No direct writes.
// All values still pass the authoritative Dart/domain and CAS preview checks.
export function scaledQuantity(text) {
  const match = /^(-?)(\d+)(?:[.,](\d{1,4}))?$/.exec(String(text).trim());
  if (!match) throw Error('Số lượng cần là số, tối đa 4 chữ số thập phân (không dùng dấu phân nhóm).');
  const value = (match[1]==='-'?-1n:1n)*(BigInt(match[2]) * 10000n + BigInt((match[3] ?? '').padEnd(4, '0')));
  if (value > BigInt(Number.MAX_SAFE_INTEGER)||value < BigInt(Number.MIN_SAFE_INTEGER)) throw Error('Số lượng vượt giới hạn an toàn.');
  return Number(value);
}
const qtyText = value => Number.isSafeInteger(value) ? (value<0?'-':'')+`${Math.floor(Math.abs(value) / 10000)}${Math.abs(value) % 10000 ? '.' + String(Math.abs(value) % 10000).padStart(4,'0').replace(/0+$/,'') : ''}` : '';
const names = {refund:'Tiền hoàn thực tế (đ)',voided:'Khoản thu đã hủy', status:'Trạng thái chứng từ', code:'Mã hàng',name:'Tên hàng / khách',size:'Quy cách',unit:'Đơn vị chính',secondaryUnit:'Đơn vị phụ',ratio:'Một đơn vị phụ bằng bao nhiêu đơn vị chính',price:'Giá bán / đơn vị chính (đ)',minimum:'Ngưỡng cảnh báo tồn',supplier:'Nhà cung cấp',note:'Ghi chú',images:'Ảnh (mỗi URL một dòng)',active:'Đang hoạt động',area:'Số lượng theo đơn vị chính',initialArea:'Lượng nhập ban đầu',cost:'Giá vốn / đơn vị chính (đ)',date:'Ngày nhập',lotId:'Mã lô',lotQuantities:'Số lượng từng lô (JSON, scale 10.000)',customerName:'Tên khách trên hóa đơn',customerPhone:'Số điện thoại trên hóa đơn',customerAddress:'Địa chỉ trên hóa đơn',soldAt:'Ngày bán',customerId:'ID khách hàng',ship:'Phí giao (đ)',discount:'Giảm giá (đ)',hold:'Giữ hàng',cashReturned:'Đã thực sự hoàn tiền',refundMethod:'Phương thức hoàn tiền',paymentId:'Mã khoản thu',amount:'Số tiền (đ)',receivable:'Tổng phải thu đúng sau điều chỉnh (đ)',received:'Tổng đã thu đúng sau điều chỉnh (đ)',phone:'Điện thoại',address:'Địa chỉ',orderId:'ID hóa đơn',driver:'Tài xế',vehicle:'Phương tiện',fee:'Phí giao (đ)',salary:'Lương (đ)',advance:'Ứng lương (đ)',paid:'Tiền đã thu (đ)',allowNegative:'Cho phép bán vượt tồn (có ghi lý do)',period:'Kỳ lương',collection:'Collection',patch:'Trường cần sửa (JSON)',productId:'ID hàng hóa',basePrice:'Giá / đơn vị chính (đ)',saleUnit:'Đơn vị bán trên hóa đơn',saleQuantity:'Số lượng bán'};
const scaled = new Set(['area','initialArea','ratio','minimum','quantity','expected','actual']);
const ints = new Set(['refund','price','cost','basePrice','ship','discount','amount','receivable','received','fee','salary','advance','paid']);
names.refund = 'Tổng tiền đã hoàn thực tế (đ)';
names.voucherId = 'Mã phiếu chi';
names.refundDate = 'Ngày thực chi';
names.retainOverpayment = 'Xác nhận giữ tiền thừa trên đơn này';
Object.assign(names,{supplierId:'Mã hồ sơ nhà cung cấp',expectedEventId:'Phiên bản đang xem',quoteId:'Mã báo giá gốc',sourceQuoteId:'Báo giá nguồn',sourceQuoteEventId:'Phiên bản báo giá',contact:'Người liên hệ',quantity:'Số lượng trả',billId:'Phiếu công nợ nhập hàng',expectedValue:'Giá trị hàng trả đã đối chiếu',credit:'Giảm công nợ (đ)',refund:'Tiền hoàn thực tế (đ)',paymentMethod:'Phương thức thanh toán',method:'Quỹ / phương thức',label:'Nội dung',ref:'Chứng từ liên quan'});
for(const key of ['expectedValue','credit'])ints.add(key);
Object.assign(names,{expected:'Tồn sổ theo đơn vị chính',actual:'Tồn đếm được theo đơn vị chính',damage:'Ghi hàng hỏng / hao hụt'});
const booleans = new Set(['voided','active','hold','cashReturned','allowNegative','retainOverpayment','damage']);
const schemas = {
  'order.refundIssue':['amount','refundDate','refundMethod'], 'order.refundVoid':['voucherId'],
  'payment.purge':['paymentId','refund','refundMethod'], 'payment.reconcile':['paymentId','amount','voided','refund','refundMethod'], 'order.refundCorrect':['refund','refundMethod'],
  'product.save':['code','name','size','unit','secondaryUnit','ratio','price','supplier','minimum','note','images'],
  'product.correctUnit':['unit','secondaryUnit','ratio','price','lotQuantities'],
  'stock.receive':['lotId','date','area','cost','supplierId'], 'lot.correct':['lotId','area','initialArea','cost','date'], 'lot.void':['lotId'], 'lot.receiptCorrect':['lotId','initialArea'], 'lot.historicalCost':['lotId','cost'],
  'order.metadata':['customerName','customerPhone','customerAddress','note','soldAt'],
  'order.replace':['ship','discount','hold','customerId','customerName','customerPhone','customerAddress','soldAt'],
  'business.quoteSave':['customerId','ship','discount'],
  'order.create':['customerId','soldAt','paid','paymentMethod','ship','discount','hold','allowNegative','note'],
  'order.amend':['status','ship','discount','allowNegative','customerId','customerName','customerPhone','customerAddress','soldAt','note'],
  'order.cancel':['cashReturned','refundMethod'], 'payment.correct':['paymentId','amount'], 'payment.receive':['amount','paymentMethod','retainOverpayment'], 'debt.adjust':['receivable','received'],
  'customer.save':['name','phone','address'], 'delivery.save':['orderId','status','driver','vehicle','address','fee','cost','note','images'],
  'payroll.correct':['salary','advance'], 'payroll.save':['name','period','salary','advance'], 'json.patch':['collection','patch'],
  'business.supplierProfile':['code','name','contact','phone','address','active'],
  'business.supplierReturn':['billId','quantity','expectedValue','credit','refund','method','date'],
  'business.supplierLink':['supplierId','ref','label','amount','method','note','date'],
  'business.financeReverse':['ref','label','amount','method','note','date'],
  'business.productGroup':['ref','label','amount','method','note','date'],
  'business.stockCount':['productId','lotId','expected','actual','damage'],
};
for(const kind of ['expense','expenseReverse','salaryPay','salaryAdjust','supplierBill','supplierPay','fundOpen','fundClose','dueDate','fundTransfer','otherIncome','otherExpense','capitalIn','capitalOut','supplierDueDate']){
  schemas['business.'+kind]=['ref','label','amount','method','note','date'];
}
const required = { 'payment.purge':['paymentId','refund'], 'payment.reconcile':['paymentId','amount','refund'], 'order.refundCorrect':['refund'], 'product.save':['code','name','unit','price','ratio','minimum'], 'stock.receive':['lotId','date','area','cost'], 'lot.correct':['lotId','area','cost'], 'lot.receiptCorrect':['lotId','initialArea'], 'lot.historicalCost':['lotId','cost'], 'order.replace':['ship','discount','hold'], 'order.amend':['status','ship','discount','allowNegative'], 'order.create':['paid','ship','discount'], 'payment.correct':['paymentId','amount'], 'payment.receive':['amount'], 'payroll.correct':['salary','advance'], 'payroll.save':['name','period','salary','advance'], 'debt.adjust':['receivable','received'], 'customer.save':['name'], 'product.correctUnit':['unit','secondaryUnit','ratio','price','lotQuantities'], 'delivery.save':['orderId','driver','address','fee','cost'], 'json.patch':['collection','patch'] };
function el(tag,text,cls) {const n=document.createElement(tag);if(text!==undefined)n.textContent=text;if(cls)n.className=cls;return n;}
required['business.stockCount']=['productId','lotId','expected','actual'];
function ratioEditor(value, unitField, secondaryField) {
  let stored=Number.isSafeInteger(value)?value:0,reverse=stored>0&&stored<10000,dirty=false;
  const wrap=el('div',undefined,'field conversion-field'),label=el('label','Quy đổi đơn vị'),input=el('input'),direction=el('button','Đổi chiều ⇄'),hint=el('small','', 'muted');
  input.inputMode='decimal';input.setAttribute('aria-label','Hệ số quy đổi');direction.type='button';direction.title='Đổi chiều hiển thị, không đổi giá trị đã lưu';
  function text(){const u=unitField?.element.value.trim()||'đơn vị chính',s=secondaryField?.element.value.trim()||'đơn vị phụ';label.textContent=`1 ${reverse?u:s} = bao nhiêu ${reverse?s:u}`;try{const r=dirty?conversionRatio(input.value,reverse):stored;hint.textContent=r?`1 ${s} = ${conversionText(r)} ${u} · 1 ${u} ≈ ${Number(conversionText(r,true)).toLocaleString('vi-VN',{maximumFractionDigits:6})} ${s}`:'Bỏ trống nếu không dùng đơn vị phụ.';}catch(e){hint.textContent=e.message;}}
  function render(){input.value=conversionText(stored,reverse);dirty=false;text();}
  input.addEventListener('input',()=>{dirty=true;text();});
  direction.addEventListener('click',()=>{try{if(dirty)stored=conversionRatio(input.value,reverse);reverse=!reverse;render();wrap.dispatchEvent(new Event('input',{bubbles:true}));}catch(e){hint.textContent=e.message;}});
  for(const f of [unitField,secondaryField])f?.element.addEventListener('input',text);
  render();wrap.append(label,input,direction,hint);return {wrap,read(){return ['ratio',dirty?conversionRatio(input.value,reverse):stored];}};
}
function photoEditor(values,changed){
 const wrap=el('section',undefined,'field photo-editor'),title=el('strong','Hình ảnh sản phẩm (tối đa 11)'),list=el('div',undefined,'photo-grid'),status=el('small','','muted'),file=el('input');let images=Array.isArray(values)?[...values]:[],busy=false,replaceIndex=null;
 file.type='file';file.accept='image/jpeg,image/png,image/webp';file.multiple=true;file.setAttribute('aria-label','Chọn ảnh sản phẩm từ máy');
 function render(){list.replaceChildren();images.forEach((value,i)=>{const item=el('div',undefined,'photo-tile'),src=photoSource(value);if(src){const img=el('img');img.src=src;img.alt=`Ảnh ${i+1}`;item.append(img);}else item.append(el('small','Ảnh cũ không hỗ trợ xem'));const actions=el('div',undefined,'actions');for(const [label,fn] of [['Đưa lên đầu',()=>{images.unshift(images.splice(i,1)[0]);render();changed();}],['Thay',()=>{replaceIndex=i;file.multiple=false;file.click();}],['Xóa',()=>{images.splice(i,1);render();changed();}]]){const b=el('button',label);b.type='button';b.disabled=busy||label==='Đưa lên đầu'&&i===0;b.onclick=fn;actions.append(b);}item.append(actions);list.append(item);});status.textContent=`${images.length}/11 ảnh · ảnh mới được nén JPEG tối đa 40 KB`;file.disabled=busy;}
 async function encode(f){if(!['image/jpeg','image/png','image/webp'].includes(f.type)||f.size>12*1024*1024)throw Error('Chọn JPEG, PNG hoặc WebP dưới 12 MB.');const bitmap=await createImageBitmap(f);try{const canvas=el('canvas');for(const limit of [640,480,320,240,160]){const k=Math.min(1,limit/Math.max(bitmap.width,bitmap.height));canvas.width=Math.max(1,Math.round(bitmap.width*k));canvas.height=Math.max(1,Math.round(bitmap.height*k));const ctx=canvas.getContext('2d');ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(bitmap,0,0,canvas.width,canvas.height);for(const q of [.8,.65,.5,.35]){const data=canvas.toDataURL('image/jpeg',q).split(',')[1];if(data&&data.length<=53332)return data;}}throw Error('Không thể nén ảnh dưới 40 KB.');}finally{bitmap.close();}}
 file.onchange=async()=>{const files=[...file.files],target=replaceIndex;replaceIndex=null;file.multiple=true;file.value='';if(!files.length)return;busy=true;render();changed();try{if(images.length+files.length-(target===null?0:1)>11)throw Error('Tối đa 11 ảnh.');const next=await Promise.all(files.map(encode));if(target===null)images.push(...next);else images.splice(target,1,...next);busy=false;render();changed();}catch(e){busy=false;render();status.textContent=e.message;changed();}};
 file.addEventListener('cancel',()=>{replaceIndex=null;file.multiple=true;});wrap.append(title,list,file,status);render();return {wrap,read(){if(busy)throw Error('Ảnh đang xử lý.');return ['images',images.slice()];}};
}
function field(key, val, must = false, labelOverride, options, compact=false, dateOnly=false) {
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
  else if(key==='refundDate'||(key==='date'&&dateOnly)){element.type='date';element.value=val??new Date(Date.now()+7*3600000).toISOString().slice(0,10);}
  else if(key==='date'||key==='soldAt'){element.type='datetime-local';const d=new Date(val??'');element.value=Number.isFinite(d.getTime())?new Date(d.getTime()-d.getTimezoneOffset()*60000).toISOString().slice(0,16):'';}else {element.value=val??'';}
  const initialDisplay=element.value;wrap.append(element);
  return {wrap,element, read(strict=true){
    if(booleans.has(key)) return [key,element.checked];
    const text=element.value.trim();
    if(!text && (scaled.has(key)||ints.has(key))) {if(must&&strict)throw Error('Chưa nhập '+(names[key]??key));return null;}
    if(scaled.has(key)) return [key,scaledQuantity(text)];
    if(ints.has(key)) {if(!/^-?\d+$/.test(text)||!Number.isSafeInteger(Number(text)))throw Error('Giá trị tiền phải là số nguyên an toàn: '+names[key]);return [key,Number(text)];}
    if(key==='images'){const images=text.split(/\r?\n/).map(x=>x.trim()).filter(Boolean);if(images.length>11)throw Error('Tối đa 11 ảnh cho một hàng hóa.');return [key,images];}
    if(key==='patch'||key==='lotQuantities')return [key,JSON.parse(text||'{}')];
    if(key==='date'&&dateOnly)return [key,text];
    if(key==='date'||key==='soldAt'){if(!text){if(must&&strict)throw Error('Chưa chọn ngày.');return null;}if(text===initialDisplay&&present)return [key,val];const d=new Date(text);if(!Number.isFinite(d.getTime()))throw Error('Ngày giờ không hợp lệ.');return [key,d.toISOString()];}
    if(key==='saleQuantity')return [key,text||null];
    if(!text&&!present&&!must)return null;
    if(must&&strict&&!text&&key!=='secondaryUnit')throw Error('Chưa nhập '+(names[key]??key));
    return [key,text];
  }};
}
function lotFields(values){const wrap=el('section',undefined,'line-editor');wrap.append(el('h4','Số lượng từng lô sau điều chỉnh'));const entries=Object.entries(values).map(([id,value],index)=>{const f=field('area',value,true,`Lô ${index+1} — số lượng mới`);wrap.append(f.wrap);return [id,f];});return {wrap,read(strict=true){return ['lotQuantities',Object.fromEntries(entries.map(([id,f])=>[id,f.read(strict)?.[1]??values[id]]))];}};}
export function createArgsEditor(type, initial, changed, choices={}, compact=false) {
  if (type === 'order.cancel') {
    choices = {...choices, refundMethod: ['Tiền mặt', 'Chuyển khoản'].map(value => ({id:value,label:value}))};
  }
  const supplierLabel = type === 'stock.receive' ? 'Nhà cung cấp (chỉ ghi kho)' : undefined;
  const root=el('div',undefined,'args-editor'), grid=el('div',undefined,'field-grid'), hint=el('p','Nhập số lượng theo đơn vị đang hiển thị, tối đa 4 chữ số lẻ. Nhập tiền bằng đồng, không dùng dấu phân cách hàng nghìn. Hệ thống sẽ kiểm tra lại trước khi lưu.','muted');
  const advanced=el('details'), summary=el('summary','Tham số JSON nâng cao'), json=el('textarea');json.setAttribute('aria-label','Tham số JSON');json.value=JSON.stringify(initial??{},null,2);advanced.append(summary,json);
  let fields=[], lines=[], rawMode=false, last=structuredClone(initial??{}), totalHint=null;
  const fmt=v=>new Intl.NumberFormat('vi-VN').format(v)+' đ';
  function updateTotal(){if(!totalHint)return;try{const a=collect(false);const n=invoiceEstimate(a.lines,a.ship??0,a.discount??0,{multiplePrices:type==='business.quoteSave'});totalHint.textContent=`Tiền hàng ${fmt(n.gross)} · Tổng dự kiến ${fmt(n.total)} (sau giảm giá, gồm phí giao)`;}catch(e){totalHint.textContent='Tổng dự kiến: kiểm tra các dòng hàng, phí giao và giảm giá.';}}
  function build(value){
    if (['product.save','product.correctUnit'].includes(type)) value={...value,...productUnits(value)};
    fields=[];lines=[];totalHint=null;grid.replaceChildren();const technical=el('details',undefined,'technical');technical.append(el('summary','Thông tin bổ sung / kỹ thuật'));const technicalGrid=el('div',undefined,'field-grid');technical.append(technicalGrid);
    for(const key of [...new Set([...(schemas[type]??[]),...Object.keys(value).filter(k=>k!=='lines'&&!(type==='order.amend'&&k==='hold'))])]) {if(type==='business.supplierProfile'&&key==='code'&&!value.supplierId&&!value.expectedEventId)continue;const label=type==='business.supplierProfile'&&key==='code'?'Mã nhà cung cấp':type==='delivery.save'&&key==='cost'?'Chi phí giao hàng (đ)':({supplierId:supplierLabel,productId:'Hàng hóa',customerId:'Khách hàng (nếu đổi)',orderId:'Hóa đơn liên quan',date:type.startsWith('business.')?'Ngày chứng từ':'Ngày nhập',soldAt:'Ngày bán'})[key];const f=key==='ratio'&&['product.save','product.correctUnit'].includes(type)?ratioEditor(value[key],fields.find(f=>f.key==='unit'),fields.find(f=>f.key==='secondaryUnit')):key==='images'&&type==='product.save'?photoEditor(value[key],changed):key==='lotQuantities'&&compact&&value[key]&&typeof value[key]==='object'&&!Array.isArray(value[key])?lotFields(value[key]):field(key,value[key],(required[type]??[]).includes(key),label,key==='status'?(['order.amend'].includes(type)?['Đã bán','Giữ hàng','Đã hủy','Đã trả hàng']:['Đang giao','Đã xong','Đã hủy']).map(id=>({id,label:id})):choices[key]??(['paymentMethod','method'].includes(key)?[['cash','Tiền mặt'],['bank','Ngân hàng'],...(key==='method'?[['none','Không phát sinh tiền']]:[])].map(([id,label])=>({id,label})):undefined),compact,type.startsWith('business.'));f.key=key;fields.push(f);const hide=compact&&['lotId','paymentId','billId','expectedEventId','supplierId','ref','sourceQuoteId','sourceQuoteEventId','quoteId'].includes(key)&&value[key]!==undefined||compact&&['patch','collection'].includes(key);(hide?technicalGrid:grid).append(f.wrap);}
    if(type==='business.stockCount'&&compact){
      for(const field of fields){
        if(['productId','lotId'].includes(field.key))technicalGrid.append(field.wrap);
        if(['productId','lotId','expected'].includes(field.key))field.element.readOnly=true;
        if(field.key==='damage')field.element.disabled=true;
      }
    }
    if(['order.create','order.amend','order.replace','business.quoteSave'].includes(type)){
      const group=el('section',undefined,'line-editor');group.append(el('h4',type==='business.quoteSave'?'Dòng hàng báo giá':type==='order.create'?'Dòng hàng hóa đơn mới':type==='order.amend'?'Dòng hàng trên hóa đơn gốc':'Dòng hàng thay thế'),el('p','Nhập số lượng bán và chọn đơn vị; hệ thống tự quy đổi nếu có thông tin đơn vị của hàng hóa. Tổng tiền dưới đây chỉ là dự kiến.','muted'));
      const list=el('div');
      const addLine=(row)=>{const panel=el('div',undefined,'line-item'), head=el('div',undefined,'section-head'), fs=['productId','saleUnit','saleQuantity','area','basePrice','note'].map(key=>field(key,row[key],['productId','area','basePrice'].includes(key),key==='productId'?'Hàng hóa':undefined,key==='saleUnit'?[]:choices[key],compact));const [product,unit,quantity,area,price]=fs,unitHint=el('small','','muted');const productInfo=()=>choices.productId?.find(p=>p.id===product.element.value);const factor=()=>{const p=productInfo(),u=canonicalUnit(unit.element.value);return p&&u===canonicalUnit(p.unit)?10000:p&&p.ratio>0&&u===canonicalUnit(p.secondaryUnit)?p.ratio:0;};
      function unitOptions(preferred){const p=productInfo(),opts=[...new Set([p?.unit,p?.secondaryUnit,preferred].filter(Boolean))];unit.element.replaceChildren();const blank=el('option','Chọn đơn vị');blank.value='';unit.element.append(blank);for(const u of opts){const opt=el('option',u);opt.value=u;unit.element.append(opt);}unit.element.value=preferred??'';}
      function convert(){try{const f=factor();area.element.readOnly=!!f&&!!quantity.element.value.trim();if(f&&quantity.element.value.trim()){area.element.value=qtyText(baseAreaFromSale(quantity.element.value,f));unitHint.textContent=`Đã quy đổi sang ${productInfo().unit}.`;}else unitHint.textContent='Chưa có hệ số: kiểm tra số lượng chính.';}catch(e){area.element.value='';unitHint.textContent=e.message;}updateTotal();changed();}
      unitOptions(row.saleUnit??'');area.element.readOnly=!!factor()&&!!quantity.element.value.trim();unitHint.textContent='Số lượng gốc được giữ nguyên đến khi bạn đổi số lượng hoặc đơn vị.';
      product.element.onchange=()=>{const p=productInfo();unitOptions(p?.unit??'');if(Number.isSafeInteger(p?.price))price.element.value=String(p.price);convert();};unit.element.onchange=convert;quantity.element.oninput=convert;area.wrap.append(unitHint);const item={panel,fields:fs,check(){if(factor()&&quantity.element.value.trim()&&scaledQuantity(area.element.value)!==baseAreaFromSale(quantity.element.value,factor()))throw Error('Số lượng quy đổi chưa khớp. Hãy kiểm tra và nhập lại số lượng bán.');}};const del=el('button','Bỏ dòng','danger-outline');del.type='button';del.onclick=()=>{lines=lines.filter(x=>x!==item);panel.remove();updateTotal();changed();};head.append(el('strong','Dòng hàng'),del);const body=el('div',undefined,'field-grid');for(const f of fs)body.append(f.wrap);panel.append(head,body);list.append(panel);lines.push(item);};
      for(const row of value.lines??[])addLine(row);
      const add=el('button','+ Thêm dòng hàng');add.type='button';add.onclick=()=>{addLine({});updateTotal();changed();};totalHint=el('p','','invoice-total');group.append(list,add,totalHint);grid.append(group);updateTotal();
    }
    if(!fields.length&&!['order.create','order.amend','order.replace','business.quoteSave'].includes(type))grid.append(el('p','Thao tác không cần nhập thêm thông tin. Vui lòng kiểm tra đối tượng và nhập lý do.','muted'));if(technicalGrid.childElementCount)grid.append(technical);
  }
  function collect(strict=true){const out=Object.fromEntries(fields.map(f=>f.read(strict)).filter(Boolean));if(strict&&['product.save','product.correctUnit'].includes(type))Object.assign(out,validateUnitPair(out.unit,out.secondaryUnit,out.ratio));if(['order.create','order.amend','order.replace','business.quoteSave'].includes(type)){if(strict&&!lines.length)throw Error('Cần ít nhất một dòng hàng.');if(strict)for(const item of lines)item.check();out.lines=lines.map(item=>Object.fromEntries(item.fields.map(f=>f.read(strict)).filter(Boolean)));}return out;}
  build(last);root.append(hint,grid,advanced);
  // Explicit switch: opening advanced JSON captures the current typed values;
  // closing attempts to restore form values without silently losing invalid JSON.
  const mode=el('button','Mở trình sửa dữ liệu nâng cao');mode.type='button';
  advanced.open=false;advanced.hidden=true;root.insertBefore(mode,advanced);
  mode.onclick=()=>{try{if(!rawMode){json.value=JSON.stringify(collect(false),null,2);rawMode=true;grid.hidden=true;advanced.hidden=false;advanced.open=true;mode.textContent='Quay lại biểu mẫu';}else{const parsed=JSON.parse(json.value);if(!parsed||typeof parsed!=='object'||Array.isArray(parsed))throw Error('JSON phải là object.');build(parsed);rawMode=false;grid.hidden=false;advanced.hidden=true;mode.textContent='Mở trình sửa dữ liệu nâng cao';}changed();}catch(e){const old=root.querySelector('.editor-error');old?.remove();root.append(el('p',e.message,'error editor-error'));}};
  root.addEventListener('input',()=>{root.querySelector('.editor-error')?.remove();updateTotal();changed();});
  return {root,read:()=>rawMode?JSON.parse(json.value):collect(),setNumber(key,value){
    const control=fields.find(field=>field.key===key)?.element;
    if(rawMode||!control||!Number.isSafeInteger(value))return false;
    control.value=String(value);
    changed();
    return true;
  }};
}
