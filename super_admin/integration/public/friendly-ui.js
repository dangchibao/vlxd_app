import {readableDocumentCode,recordDisplayCode,readableActorCode} from './quote-files.js';
import {productUnits,conversionText,photoSource,validReason} from './unit-edit.js';
// Presentation helpers only. No new write path or independent financial ledger.
export const entityNames={products:'Hàng hóa',orders:'Hóa đơn',customers:'Khách hàng',deliveries:'Giao hàng',stockMoves:'Nhập xuất kho',businessEntries:'Chứng từ quản trị',payroll:'Lương',accounts:'Tài khoản',audit:'Nhật ký',requests:'Đồng bộ',notifications:'Thông báo'};
export const fieldNames={code:'Mã hàng',name:'Tên',size:'Quy cách',unit:'Đơn vị',secondaryUnit:'Đơn vị phụ',ratio:'Hệ số quy đổi',price:'Giá bán',minimum:'Ngưỡng tồn',supplier:'Nhà cung cấp',note:'Ghi chú',active:'Hoạt động',deleted:'Đã xóa',archivedFromLists:'Đã ẩn',customerName:'Khách hàng',customerPhone:'Điện thoại',customerAddress:'Địa chỉ',phone:'Điện thoại',address:'Địa chỉ',status:'Trạng thái',at:'Ngày tạo',soldAt:'Ngày bán',date:'Ngày nhập',total:'Tổng đơn',subtotal:'Tiền hàng',ship:'Phí giao',discount:'Giảm giá',refund:'Hoàn tiền',amount:'Số tiền',salary:'Lương',advance:'Ứng lương',fee:'Phí giao',cost:'Giá vốn / chi phí',area:'Số lượng',initialArea:'Lượng nhập',reserved:'Đang giữ',driver:'Tài xế',vehicle:'Phương tiện',type:'Loại giao dịch',product:'Mã hàng',action:'Hoạt động',detail:'Nội dung',displayName:'Tên tài khoản',role:'Vai trò',lines:'Dòng hàng',lots:'Lô hàng',payments:'Khoản thu',images:'Hình ảnh',receivable:'Phải thu',received:'Đã thu',saleQuantity:'SL bán',saleUnit:'ĐVT bán',salePrice:'Đơn giá bán',lotNumber:'Số lô',mustChangePassword:'Cần đổi mật khẩu',voided:'Đã hủy khoản thu'};
const currency=new Set(['price','minimumMoney','total','subtotal','ship','discount','refund','amount','salary','advance','fee','cost','receivable','received','basePrice']);
const quantities=new Set(['ratio','minimum','area','initialArea','reserved']);
const number=new Intl.NumberFormat('vi-VN',{maximumFractionDigits:4});
Object.assign(fieldNames, {supplierName:'Nhà cung cấp trên phiếu', method:'Phương thức', label:'Nội dung chứng từ', refundMethod:'Phương thức hoàn', period:'Kỳ lương', finishedAt:'Hoàn tất lúc'});
export const formatValue=(key,value)=>{
 if(value===undefined||value===null||value==='')return '—';
 if(currency.has(key))return Number.isSafeInteger(value)?number.format(value)+' đ':'Chưa xác định';
 if(quantities.has(key))return Number.isSafeInteger(value)?number.format(value/10000):'Chưa xác định';
 if(key==='role')return ({owner:'Chủ cửa hàng',sales:'Nhân viên bán hàng',driver:'Tài xế',other:'Vai trò khác'})[value]??'Chưa xác định';
 if(key==='method')return ({cash:'Tiền mặt',bank:'Chuyển khoản',none:'Không phát sinh tiền'})[value]??'Chưa phân loại';
 if(typeof value==='boolean')return value?'Có':'Không';
 if(Array.isArray(value))return `${value.length} mục`;
 if(typeof value==='object')return 'Xem chi tiết';
 if(['date','at','soldAt','finishedAt'].includes(key)&&typeof value==='string'&&Number.isFinite(Date.parse(value)))return new Date(value).toLocaleString('vi-VN',{timeZone:'Asia/Ho_Chi_Minh'});
 if(key==='action')return plainText(value);return String(value);
};
export function rowTitle(value={},fallback='Bản ghi') {return value.name||value.customerName||value.displayName||value.code||value.product||value.driver||value.label||value.action||fallback;}
export function normalizeSearch(text){return String(text??'').normalize('NFD').replace(/\p{M}/gu,'').replace(/đ/gi,'d').toLocaleLowerCase('vi').trim();}
export function matchesRow(row,query,store,collection){const v=row.value??row;const display=store&&collection?recordDisplayCode(store,collection,row):'';const hay=normalizeSearch([row.id,display,store?readableActorCode(store,v.actor):'',v.code,v.name,v.customerName,v.customerPhone,v.phone,v.address,v.customerAddress,v.product,v.displayName,v.orderId,v.driver,v.status,v.supplier,v.supplierName,v.type,v.label,v.details?.code].filter(x=>typeof x==='string').join(' '));return normalizeSearch(query).split(/\s+/).every(part=>hay.includes(part));}

export function invoicePaymentDisplay(order) {
 const total = order.total;
 const paid = Array.isArray(order.payments) && order.payments.every(payment => payment &&
   Number.isSafeInteger(payment.amount) && payment.amount >= 0)
   ? order.payments.reduce((sum, payment) => sum + (payment.voided === true ? 0 : payment.amount), 0)
   : null;
 const refund = order.refund ?? 0;
 const net = Number.isSafeInteger(paid) && Number.isSafeInteger(refund) && refund >= 0 ? paid - refund : null;
 const due = ['Đã hủy', 'Đã trả hàng'].includes(order.status) ? 0
   : net === null || !Number.isSafeInteger(total) || total < 0 ? null
   : total - Math.max(0, Math.min(net, total));
 return {net, due};
}

export function stockMoveDisplay(move) {
 return [move.type, move.product, move.supplierName,
   formatValue('date',move.date ?? move.at), formatValue('area',move.area)];
}

export function payrollBalance(row) {
 const {salary,advance}=row;
 return Number.isSafeInteger(salary)&&Number.isSafeInteger(advance)&&advance>=0&&salary>=advance
   ? salary-advance : null;
}

export function ordersForCustomer(rows, customerId) {
 if (typeof customerId !== 'string' || !customerId) return [];
 return rows.filter(row => row.value?.customerId === customerId && row.value.adminDeleted !== true)
   .sort((a,b) => String(b.value.soldAt ?? b.value.at ?? '').localeCompare(String(a.value.soldAt ?? a.value.at ?? '')));
}
export function isRetired(v){return v.deleted===true||v.archivedFromLists===true||v.active===false;}
// Bounded, explicit search. Each paged result must be from the same revision/generation.
export async function scanRows(api,store,collection,{max=2000,alive=()=>true}={}){
 const rows=[];let next=null,meta=null;const seen=new Set();
 do{if(!alive())return null;const page=await api(`stores/${store}/${collection}?limit=${Math.min(100,max-rows.length)}${next?'&after='+encodeURIComponent(next):''}`);if(!alive())return null;
 if(!Array.isArray(page.rows)||page.rows.length>Math.min(100,max-rows.length))throw Error('Trang dữ liệu không hợp lệ.');
 if(meta&&(meta.revision!==page.meta?.revision||meta.generation!==page.meta?.generation||(meta.adminEpoch??0)!==(page.meta?.adminEpoch??0)))throw Error('Dữ liệu vừa thay đổi trong lúc tìm. Hãy tải lại.');
 meta=page.meta;for(const row of page.rows){if(seen.has(row.id))throw Error('Dữ liệu bị lặp khi chuyển trang. Hãy tải lại.');seen.add(row.id);rows.push(row);}
 if(page.next&&(!page.rows.length||page.next===next))throw Error('Không thể tiếp tục phân trang.');next=page.next;
 }while(next&&rows.length<max);
 return {rows,meta,truncated:!!next};
}
export function compareCatalog(left,right){const index=rows=>{const m=new Map();for(const row of rows){const code=row.value?.code;if(typeof code!=='string'||!code)continue;const a=m.get(code)??[];a.push(row);m.set(code,a);}return m;};const a=index(left),b=index(right),keys=[...new Set([...a.keys(),...b.keys()])].sort((x,y)=>x.localeCompare(y,'vi'));return keys.map(code=>{const x=a.get(code)??[],y=b.get(code)??[];const l=x[0],r=y[0];let status=x.length>1||y.length>1?'Trùng mã':!l?'Chỉ Hai Sóc':!r?'Chỉ Bảy Hải':['name','size','unit','secondaryUnit','ratio','price','active','deleted','archivedFromLists'].some(k=>(l.value[k]??null)!==(r.value[k]??null))?'Khác thông tin':'Giống thông tin chính';return {code,left:l,right:r,status};});}
export function csvCell(value){let text=String(value??'');if(/^[\s\uFEFF]*[=+\-@\t\r\n]/.test(text))text="'"+text;return '"'+text.replaceAll('"','""')+'"';}
export function makeCsv(headers,rows){return '\uFEFF'+[headers,...rows].map(row=>row.map(csvCell).join(',')).join('\r\n');}
export function bulkCommands(rows,field,value,reason){
 if(!['price','supplier','minimum','category'].includes(field)||!Array.isArray(rows)||!rows.length||rows.length>25||new Set(rows.map(r=>r.id)).size!==rows.length)throw Error('Chọn từ 1–25 hàng hóa khác nhau và trường được phép.');
 if(rows.some(r=>isRetired(r.value)))throw Error('Không sửa hàng đã ngừng bán, ẩn hoặc xóa trong thao tác hàng loạt.');
 if(field==='category'){
  if(typeof value!=='string'||value.trim().length>80)throw Error('Tên nhóm hàng tối đa 80 ký tự.');
  const date=new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Ho_Chi_Minh'}).format(new Date());
  return rows.map(row=>({type:'business.productGroup',id:crypto.randomUUID(),args:{ref:row.id,label:'Đổi nhóm hàng',amount:0,method:'none',note:value.trim(),date},reason}));
 }
 if(field==='price'&&(!Number.isSafeInteger(value)||value<1||value>1000000000)||field==='minimum'&&(!Number.isSafeInteger(value)||value<0)||field==='supplier'&&(typeof value!=='string'||value.length>500))throw Error('Giá trị nhập không hợp lệ.');
 return rows.map(row=>({type:'product.save',id:row.id,args:{[field]:value},reason}));
}
export function detailsFor(node,value,collection,store){const root=node('div',undefined,'human-detail');if(!value||typeof value!=='object'){root.append(node('p',formatValue('',value)));return root;}
 const pairs=node('div',undefined,'friendly-facts');if(store&&collection&&value.id){const item=node('div');item.append(node('small','Mã hiển thị'),node('strong',recordDisplayCode(store,collection,value)));pairs.append(item);}if(store&&value.actor){const item=node('div');item.append(node('small','Người thao tác'),node('strong',readableActorCode(store,value.actor)));pairs.append(item);}for(const [key,label] of Object.entries(fieldNames)){if(!Object.hasOwn(value,key)||Array.isArray(value[key])||typeof value[key]==='object'&&value[key]!==null)continue;const item=node('div');item.append(node('small',label),node('strong',formatValue(key,value[key])));pairs.append(item);}if(pairs.childElementCount)root.append(pairs);if(value.lots&&value.unit){const {unit,secondaryUnit,ratio}=productUnits(value);if(ratio>0&&secondaryUnit)root.append(node('p',`1 ${secondaryUnit} = ${conversionText(ratio)} ${unit} · 1 ${unit} ≈ ${Number(conversionText(ratio,true)).toLocaleString('vi-VN',{maximumFractionDigits:6})} ${secondaryUnit}`,'muted'));}if(Array.isArray(value.images)&&value.images.length){const photos=node('div',undefined,'photo-grid');for(const [i,v] of value.images.entries()){const src=photoSource(v);if(!src)continue;const img=node('img');img.src=src;img.alt='Ảnh '+(i+1);photos.append(img);}if(photos.childElementCount)root.append(node('h4','Hình ảnh'),photos);}
 if(collection==='orders') {
   const payment = invoicePaymentDisplay(value);
   root.append(node('p',`Thu ròng ${formatValue('amount',payment.net)} · Còn nợ theo đơn ${formatValue('amount',payment.due)}`));
 }
 if(collection==='payroll') root.append(node('p',`Còn phải trả ${formatValue('amount',payrollBalance(value))}`));
 if(collection==='deliveries') {
   const completedBy=store&&value.finishedBy ? readableActorCode(store,value.finishedBy) : '—';
   root.append(node('p',`Người xác nhận giao hàng: ${completedBy}`));
 }
 const specs=[['lines','Dòng hàng',['name','saleQuantity','saleUnit','salePrice','area','unit','price','amount']],['lots','Từng lô hàng',['lotNumber','date','initialArea','area','reserved','cost']],['payments','Các khoản thu',['at','amount','method','voided']]];
 for(const [key,title,fields] of specs){if(!Array.isArray(value[key])||!value[key].length)continue;const wrap=node('div',undefined,'table-wrap'),table=node('table'),thead=node('thead'),head=node('tr');table.dataset.collection=key;head.append(node('th','#'));if(store&&key==='lots')head.append(node('th','Mã lô'));if(store&&key==='payments')head.append(node('th','Mã phiếu'),node('th','Người thu'));for(const f of fields)head.append(node('th',fieldNames[f]??f));thead.append(head);table.append(thead);const body=node('tbody');value[key].forEach((row,i)=>{const tr=node('tr');tr.append(node('td',i+1));if(store&&key==='lots')tr.append(node('td',readableDocumentCode(store,'LO',row?.id)));if(store&&key==='payments')tr.append(node('td',readableDocumentCode(store,'PT',row?.id)),node('td',readableActorCode(store,row?.actor)));for(const f of fields)tr.append(node('td',formatValue(f,row?.[f])));body.append(tr);});table.append(body);wrap.append(table);root.append(node('h4',title),wrap);}
 if(!root.childElementCount)root.append(node('p','Thông tin chi tiết nằm trong mục kỹ thuật bên dưới.','muted'));return root;}

export function plainText(value){return String(value??'').replace(/order\.amend/g,'Sửa hóa đơn gốc').replace(/before\/after/gi,'trước/sau').replace(/\bSKU\b/g,'mã hàng').replace(/revision\/generation|Revision\/generation/gi,'phiên bản dữ liệu').replace(/\brevision\b/gi,'phiên bản dữ liệu').replace(/\bchecksum\b|\bdigest\b/gi,'mã kiểm tra').replace(/\bOutbox\b/g,'dữ liệu chờ đồng bộ').replace(/\bsnapshot\b/gi,'bản dữ liệu tại thời điểm lưu').replace(/\bjob\b/gi,'lần xử lý').replace(/\bchunk\b/gi,'nhóm dữ liệu').replace(/\bsandbox\b/gi,'môi trường thử').replace(/\bproduction\b/gi,'dữ liệu thật').replace(/\bcommit\b/gi,'lưu thay đổi').replace(/\brequest index\b/gi,'mã chống trùng giao dịch').replace(/\bID\b/g,'mã nội bộ').replace(/\bFirebase\b/g,'kho dữ liệu').replace(/\bJSON\b/g,'dữ liệu kỹ thuật').replace(/\bactor\b/gi,'người thao tác').replace(/\bcommit\b/gi,'lưu thay đổi').replace(/\bretry\b/gi,'thử lại').replace(/\bACK\b/g,'phản hồi xác nhận').replace(/\bcommand\b/gi,'thao tác').replace(/\bplan\b/gi,'kế hoạch').replace(/\bmeta\b/gi,'thông tin phiên bản');}

// Bulk lifecycle changes use the same domain checks as single-record actions.
export function selectionCommands(rows,mode,reason){const type=({archive:'product.archive',delete:'product.delete',purge:'product.purge',restore:'product.restore'})[mode];if(!type||!Array.isArray(rows)||rows.length<1||rows.length>25||new Set(rows.map(r=>r.id)).size!==rows.length||rows.some(r=>mode==='restore'?!isRetired(r.value):mode==='purge'?false:isRetired(r.value)))throw Error('Chọn từ 1 đến 25 hàng phù hợp với thao tác.');if(!validReason(reason))throw Error('Nhập lý do ít nhất 4 từ.');return rows.map(row=>({type,id:row.id,args:{},reason:reason.trim()}));}
