import {validReason} from './public/unit-edit.js';
import { ApiError, assertId, assertStore } from './core.mjs';
import { hash } from './state.mjs';
const fail=(message)=>{throw new ApiError(422,'WORKFLOW_INPUT',message);};
export function reasonText(reason){if(!validReason(reason))fail('Nhập lý do ít nhất 4 từ, tối đa 1.000 ký tự.');return reason.trim();}
const active=p=>p?.active!==false&&!p?.deleted&&!p?.archivedFromLists;
const qty=n=>Number.isSafeInteger(n)&&n>=0&&n<=10000000000;
const price=n=>Number.isSafeInteger(n)&&n>=0&&n<=1000000000;
export function transferInputs(snapshots,{source,target,productId,destinationProductId,newCode,confirmConversion,lotId,quantity,reason},id){
 assertStore(source);assertStore(target);assertId(productId);reason=reasonText(reason);
 if(source===target)fail('Chọn hai cửa hàng khác nhau.');
 if(!qty(quantity)||quantity===0)fail('Nhập số lượng gửi lớn hơn 0 và trong giới hạn cho phép.');
 const src=snapshots[source].data.products.find(p=>p.id===productId);
 if(!src||!active(src)||typeof src.code!=='string'||!src.code.trim())fail('Hàng gửi không còn hoạt động hoặc không hợp lệ.');
 if(!Array.isArray(src.lots)||(!src.lots.length&&src.stock>0))fail('Thiếu dữ liệu lô hàng. Kiểm tra lại tồn kho.');
 if(!src.lots.length)fail('Hàng gửi chưa có lô nhập kho.');
 if(src.lots.some(row=>!Number.isSafeInteger(row?.area)||!qty(row.reserved)))fail('Dữ liệu số lượng lô không hợp lệ. Kiểm tra lại tồn kho.');
 const available=src.lots.reduce((sum,row)=>sum+row.area-row.reserved,0);
 if(!Number.isSafeInteger(available)||available<quantity)fail('Tổng tồn khả dụng của hàng gửi không đủ.');
 assertId(lotId);
 const matches=src.lots.filter(l=>l.id===lotId),lot=matches[0];
 if(matches.length!==1||!qty(lot.area)||!price(lot.cost))fail('Lô xuất không hợp lệ hoặc chưa rõ giá vốn.');
 if(lot.area-lot.reserved<quantity)fail('Số lượng gửi vượt tồn khả dụng của lô.');
 const products=snapshots[target].data.products;
 if ((destinationProductId!=null)===(newCode!=null)) fail('Chọn hàng nhận hoặc nhập mã hàng mới.');
 let dst, create;
 if(newCode!=null){
   if(typeof newCode!=='string'||!newCode.trim()||newCode.length>40||!/^[\p{L}\p{N} ._-]+$/u.test(newCode)||products.some(p=>p.code?.trim().toLowerCase()===newCode.trim().toLowerCase()))fail('Mã hàng mới không hợp lệ hoặc đã có tại kho nhận.');
   const fields=['name','size','unit','secondaryUnit','ratio','price','minimum','note','images'];
   create={type:'product.save',id:`product-${id}`,args:{...Object.fromEntries(fields.filter(k=>src[k]!=null).map(k=>[k,src[k]])),code:newCode.trim(),supplier:''},reason};
   dst={...create.args,id:create.id,lots:[]};
 } else {
   assertId(destinationProductId);
   dst=products.find(p=>p.id===destinationProductId);
 }
 if(!dst||!active(dst)||!Array.isArray(dst.lots)||!src.unit||!dst.unit)fail('Hàng nhận không còn hoạt động hoặc thiếu đơn vị.');
 let receivedQuantity=quantity, receivedCost=lot.cost;
 if(src.unit!==dst.unit){
   const factors=[];
   if(src.secondaryUnit===dst.unit&&qty(src.ratio)&&src.ratio>0)factors.push([10000n,BigInt(src.ratio)]);
   if(dst.secondaryUnit===src.unit&&qty(dst.ratio)&&dst.ratio>0)factors.push([BigInt(dst.ratio),10000n]);
   const [n,d]=factors[0]??[];
   if(!n||factors.some(([a,b])=>a*d!==n*b))fail('Hai đơn vị chưa có quy đổi hợp lệ và nhất quán.');
   if(confirmConversion!==true)fail('Xác nhận dùng quy đổi đơn vị đã khai báo trên hàng hóa.');
   const area=BigInt(quantity)*n,cost=BigInt(lot.cost)*d;
   if(area%d||cost%n)fail('Số lượng hoặc giá vốn sau quy đổi cần làm tròn. Chọn số lượng hoặc hàng nhận khác.');
   receivedQuantity=Number(area/d);receivedCost=Number(cost/n);
   if(!qty(receivedQuantity)||!price(receivedCost))fail('Số lượng hoặc giá vốn quy đổi vượt giới hạn.');
 }
 const destinationLotId=`transfer-${id}`;
 if(dst.lots.some(l=>l.id===destinationLotId))fail('Mã lô chuyển đã tồn tại.');
 const receipts=snapshots[source].data.stockMoves.filter(m=>m.type==='Nhập kho'&&m.lot===lotId&&m.productId===productId);
 const origin=lot.transferOrigin??{store:source,productId,lotId,date:lot.date??null,
   receiptId:receipts.length===1?receipts[0].id:null,supplierId:receipts.length===1?(receipts[0].supplierId??null):null,
   supplierName:receipts.length===1?(receipts[0].supplierName??null):null,cost:lot.cost,unit:src.unit};
 const date=new Date().toISOString();
 return {source,target,productId,destinationProductId:dst.id,lotId,destinationLotId,quantity,cost:lot.cost,unit:src.unit,name:src.name,code:src.code,reason,
  receivedQuantity,receivedCost,destinationUnit:dst.unit,destinationCode:dst.code,destinationName:dst.name,origin,createsProduct:!!create,
  commands:{[source]:[{type:'lot.correct',id:src.id,args:{lotId,area:lot.area-quantity},reason:`Chuyển kho đi: ${reason}`.slice(0,1000)}],[target]:[...(create?[create]:[]),{type:'stock.receive',id:dst.id,args:{lotId:destinationLotId,area:receivedQuantity,cost:receivedCost,date},reason:`Nhận chuyển kho: ${reason}`.slice(0,1000)}]}};
}
// Refuse a domain result that changes anything besides the two intended products,
// audit and stock movements. This also checks exact conservation of quantity.
export function verifyTransferResult(before,after,t,store){
 const source=store===t.source,pid=source?t.productId:t.destinationProductId;
 for(const key of ['orders','customers','deliveries','payroll','requests','notifications','businessEntries'])if(hash(before[key])!==hash(after[key]))fail('Điều chuyển không được thay đổi chứng từ, khách hàng hoặc công nợ.');
 const a=before.products.find(p=>p.id===pid),b=after.products.find(p=>p.id===pid);
 const creating=!source&&t.createsProduct;
 if((creating?!!a:!a)||!b||hash(before.products.filter(p=>p.id!==pid))!==hash(after.products.filter(p=>p.id!==pid)))fail('Điều chuyển tác động hàng ngoài phạm vi.');
 const {lots:al,...ap}=a??{lots:[]},{lots:bl,...bp}=b;
 if(creating ? b.code!==t.destinationCode||b.unit!==t.destinationUnit||b.name!==t.destinationName||b.supplier : hash(ap)!==hash(bp))fail('Điều chuyển không được đổi thông tin danh mục.');
 if(source){const expected=al.map(l=>l.id===t.lotId?{...l,area:l.area-t.quantity}:l);if(hash(expected)!==hash(bl))fail('Số lượng/lô nguồn sau chuyển không đúng.');}
 else {const lot=bl.find(l=>l.id===t.destinationLotId);if(!lot||lot.area!==t.receivedQuantity||lot.initialArea!==t.receivedQuantity||lot.reserved!==0||lot.cost!==t.receivedCost||hash(bl.filter(l=>l.id!==t.destinationLotId))!==hash(al))fail('Lô nhận không đúng số lượng hoặc giá vốn.');lot.transferOrigin=t.origin;}
 for(const key of ['stockMoves','audit']){const byId=new Map(after[key].map(r=>[r.id,r]));if(before[key].some(r=>hash(r)!==hash(byId.get(r.id)??null)))fail('Không được ghi đè lịch sử.');}
 const newMoves=after.stockMoves.filter(m=>!before.stockMoves.some(old=>old.id===m.id));
 if(newMoves.length!==1||newMoves[0].productId!==pid||newMoves[0].lot!==(source?t.lotId:t.destinationLotId)||newMoves[0].area!==(source?-t.quantity:t.receivedQuantity)||newMoves[0].cost!==(source?t.cost:t.receivedCost))fail('Phiếu nhập/xuất chuyển kho không khớp.');
 // The domain records these as lot correction / receipt; classify the new
 // movement explicitly so transfers are never counted as purchases.
 newMoves[0].type=source?'Chuyển kho đi':'Nhận chuyển kho';newMoves[0].transferId=t.destinationLotId;newMoves[0].otherStore=source?t.target:t.source;
 newMoves[0].otherProductId=source?t.destinationProductId:t.productId;
 newMoves[0].otherProductCode=source?t.destinationCode:t.code;
 newMoves[0].otherLotId=source?t.destinationLotId:t.lotId;
}
export function catalogImportCommands(data,rows,mode,reason,makeId){
 reason=reasonText(reason);if(!['create','update','both'].includes(mode)||!Array.isArray(rows)||!rows.length||rows.length>25)fail('Chọn cách nhập và từ 1 đến 25 dòng hàng.');
 const seen=new Set(),commands=[];
 for(const row of rows){if(!row||typeof row!=='object'||Array.isArray(row)||Object.keys(row).some(k=>!['code','name','size','unit','secondaryUnit','ratio','price','supplier','minimum','note'].includes(k)))fail('Chỉ nhập các cột danh mục được cho phép.');
 const {code,name,unit,price:p,ratio,minimum}=row;
 if(typeof code!=='string'||!/^[A-Za-z0-9_-]{1,40}$/.test(code)||typeof name!=='string'||!name.trim()||name.length>500||typeof unit!=='string'||!unit.trim()||unit.length>40||!price(p)||p===0||!qty(ratio)||!qty(minimum))fail('Mã hàng, tên, đơn vị, giá bán, quy đổi hoặc ngưỡng tồn không hợp lệ.');
 if(['size','secondaryUnit','supplier','note'].some(k=>row[k]!==undefined&&(typeof row[k]!=='string'||row[k].length>500)))fail('Thông tin hàng quá dài hoặc không hợp lệ.');
 const codeKey=code.toLowerCase();if(seen.has(codeKey))fail(`Trùng mã hàng trong file: ${code}`);seen.add(codeKey);
 const matches=data.products.filter(p=>typeof p.code==='string'&&p.code.toLowerCase()===codeKey);if(matches.length>1)fail(`Mã hàng ${code} bị trùng trong cửa hàng.`);
 const existing=matches[0];if(existing&&(!active(existing)||mode==='create'))fail(`Hàng ${code} đã có hoặc không hoạt động; không tự ghi đè.`);
 if(!existing&&mode==='update')fail(`Chưa có mã hàng ${code} để cập nhật.`);
 if(existing&&(existing.code!==code||existing.unit!==unit||existing.ratio!==ratio||(existing.secondaryUnit??'')!==(row.secondaryUnit??'')))fail(`Hàng ${code} khác mã hoặc đơn vị/quy đổi. Hãy sửa riêng trước.`);
 commands.push({type:'product.save',id:existing?.id??makeId(),args:{...row},reason});
 }
 return commands;
}
export function relatedProduct(data,id){assertId(id);const product=data.products.find(p=>p.id===id);if(!product)throw new ApiError(404,'NOT_FOUND','Không tìm thấy hàng hóa.');
 const orders=data.orders.filter(o=>Array.isArray(o.lines)&&o.lines.some(l=>l.productId===id));const orderIds=new Set(orders.map(o=>o.id));const moves=data.stockMoves.filter(m=>m.productId===id||m.product===product.code);const deliveries=data.deliveries.filter(d=>orderIds.has(d.orderId));
 return {product,orders:orders.map(({id,customerName,status,total,at,soldAt})=>({id,customerName,status,total,at,soldAt})),moves:moves.length,deliveries:deliveries.length,hasHistory:!!(orders.length||moves.length||deliveries.length||product.lots?.length)};
}

// The original VLXD schema stores supplier names on products, not a separate
// supplier/payable collection. Change labels only, never fabricate a debt book.
export function supplierGroups(data){
 const groups=new Map();
 for(const product of data.products){
  if(product.deleted||product.archivedFromLists)continue;
  const name=product.supplier??'';
  if(typeof name!=='string')fail('Tên nhà cung cấp hiện có không hợp lệ; cần đối chiếu.');
  if(!groups.has(name))groups.set(name,[]);
  groups.get(name).push({id:product.id,code:product.code,name:product.name,active:product.active!==false});
 }
 return [...groups].sort(([a],[b])=>a.localeCompare(b,'vi')).map(([name,rows])=>({name,rows:rows.sort((a,b)=>a.code.localeCompare(b.code,'vi'))}));
}
export function supplierCommands(data,{from,to,ids,reason}){
 reason=reasonText(reason);
 if(typeof from!=='string'||typeof to!=='string'||to.length>500||/[\u0000-\u001f\u007f]/u.test(to))fail('Tên nhà cung cấp không hợp lệ.');
 to=to.trim();
 if(from===to)fail('Tên mới phải khác tên đang dùng.');
 if(!Array.isArray(ids)||!ids.length||ids.length>25||new Set(ids).size!==ids.length)fail('Chọn từ 1 đến 25 hàng hóa khác nhau.');
 const group=supplierGroups(data).find(g=>g.name===from);
 if(!group||ids.some(id=>!group.rows.some(r=>r.id===assertId(id))))fail('Hàng đã đổi nhà cung cấp hoặc đã ẩn/xóa. Hãy tải lại danh sách.');
 return ids.map(id=>({type:'product.save',id,args:{supplier:to},reason}));
}
