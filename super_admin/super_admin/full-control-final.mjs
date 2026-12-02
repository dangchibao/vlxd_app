// Explicit, reviewed hard-delete/cash corrections. No generic raw database writes.
import {ApiError} from './core.mjs';
import {clone,hash} from './state.mjs';
import {listRefundVouchers} from './refund-vouchers.mjs';
export const FINAL_COMMANDS=Object.freeze({
 'order.purge':'Xóa vĩnh viễn hóa đơn và chuyến giao liên kết',
 'delivery.purge':'Xóa vĩnh viễn chuyến giao',
 'payroll.purge':'Xóa vĩnh viễn bảng lương',
 'customer.purgeDetach':'Xóa vĩnh viễn khách, giữ hóa đơn không liên kết',
 'product.purgeCascade':'Xóa vĩnh viễn hàng và TOÀN BỘ hóa đơn có hàng này',
 'payment.purge':'Xóa vĩnh viễn khoản thu và đính chính tiền hoàn',
 'payment.reconcile':'Đính chính khoản thu và tiền hoàn cùng lúc',
 'order.refundCorrect':'Đính chính tổng tiền hoàn cũ',
 'order.refundIssue':'Lập phiếu chi hoàn tiền',
 'order.refundVoid':'Hủy phiếu chi ghi nhầm',
});
export const isFinalCommand=type=>Object.hasOwn(FINAL_COMMANDS,type);
const bad=(msg)=>{throw new ApiError(422,'FINAL_CONTROL_INVALID',msg);};
const find=(rows,id)=>rows.find(x=>x.id===id)??bad('Không tìm thấy bản ghi.');
const amount=(v)=>{if(!Number.isSafeInteger(v)||v<0||v>9000000000000)bad('Số tiền không hợp lệ.');return v;};
const fields=(a,allowed)=>{if(Object.keys(a).some(k=>!allowed.includes(k)))bad('Trường không hợp lệ cho thao tác.');};
const remove=(rows,id)=>{const row=find(rows,id);rows.splice(rows.indexOf(row),1);return row;};
function reverseOrder(data,order,actor,operationId,reason,at){
 if(listRefundVouchers(data.audit,order.id).length)bad('Đơn có lịch sử phiếu chi; lưu hóa đơn để đối chiếu.');
 if(['Đã bán','Giữ hàng'].includes(order.status))for(const line of order.lines){
  const p=find(data.products,line.productId);
  for(const a of line.allocations){const lot=find(p.lots,a.lot);if(!Number.isSafeInteger(a.area)||a.area<=0)bad('Phân bổ lô không hợp lệ.');if(order.status==='Giữ hàng'){lot.reserved-=a.area;if(lot.reserved<0)bad('Lượng giữ không khớp phân bổ.');}else lot.area+=a.area;lot.hiddenFromInventory=false;}
  data.stockMoves.push({id:`purge-${operationId}-${data.stockMoves.length}`,product:p.code,productId:p.id,lot:order.id,area:line.area,type:order.status==='Giữ hàng'?'Bù trừ xóa vật lý: giải phóng giữ':'Bù trừ xóa vật lý: nhập lại',actor,at,reason,orderId:order.id});
 }
 const trips=data.deliveries.filter(d=>d.orderId===order.id).map(d=>d.id);data.deliveries=data.deliveries.filter(d=>d.orderId!==order.id);remove(data.orders,order.id);
 // Request IDs deliberately remain retired: a delayed retry must never recreate the deleted invoice.
 return {orderId:order.id,deletedDeliveryIds:trips,recordedPayments:order.payments,recordedRefund:order.refund??0};
}
function refund(data,order,args){
 if(!Object.hasOwn(args,'refund'))return;
 const total=amount(args.refund);
 if(total!==(order.refund??0)&&listRefundVouchers(data.audit,order.id).some(row=>!row.voided)) {
  bad('Đơn đã có phiếu chi. Dùng lập hoặc hủy phiếu để thay đổi tiền hoàn.');
 }
 if(typeof args.refundMethod!=='string'||(total>0&&!args.refundMethod.trim()))bad('Nhập phương thức/ghi chú hoàn tiền.');
 order.refund=total;
 order.refundMethod=args.refundMethod.trim();
}
export function applyFinalCommand(before,command,actor,operationId,at=new Date().toISOString()){
 const data=clone(before),{type,id,args,reason}=command;let result={id};
 const audit={id:`final-${operationId}`,actor,at,action:FINAL_COMMANDS[type],target:id,detail:reason};
 if(!isFinalCommand(type))bad('Không có thao tác này.');
 switch(type){
 case 'order.purge': fields(args,[]);result=reverseOrder(data,find(data.orders,id),actor,operationId,reason,at);break;
 case 'delivery.purge': fields(args,[]);remove(data.deliveries,id);break;
 case 'payroll.purge': fields(args,[]);remove(data.payroll,id);break;
 case 'customer.purgeDetach': {
  fields(args,[]);const customer=find(data.customers,id);const linked=data.orders.filter(o=>o.customerId===id);
  for(const order of linked){order.customerId='';order.customerName=order.customerName||customer.name||'';order.customerPhone=order.customerPhone||customer.phone||'';order.customerAddress=order.customerAddress||customer.address||'';}
  remove(data.customers,id);result={id,detachedOrders:linked.map(o=>o.id),removedReceivableAdjustment:customer.receivableAdjustment??0,removedReceivedAdjustment:customer.receivedAdjustment??0};break;
 }
 case 'product.purgeCascade': {
  fields(args,[]);find(data.products,id);const linked=data.orders.filter(o=>o.lines.some(l=>l.productId===id));const removed=linked.map(o=>reverseOrder(data,o,actor,operationId,reason,at));remove(data.products,id);result={id,deletedOrders:removed,purchaseHistoryRetained:true};break;
 }
 case 'payment.purge':case 'payment.reconcile': {
  fields(args,type==='payment.purge'?['paymentId','refund','refundMethod']:['paymentId','amount','voided','refund','refundMethod']);const order=find(data.orders,id),payment=find(order.payments,args.paymentId);
  if(type==='payment.purge')remove(order.payments,payment.id);else{payment.amount=amount(args.amount);if(Object.hasOwn(args,'voided')){if(typeof args.voided!=='boolean')bad('Trạng thái khoản thu phải là boolean.');payment.voided=args.voided;}}
  refund(data,order,args);result={id,paymentId:payment.id,refund:order.refund??0};break;
 }
 case 'order.refundCorrect':fields(args,['refund','refundMethod']);if(!Object.hasOwn(args,'refund'))bad('Thiếu tiền hoàn.');refund(data,find(data.orders,id),args);break;
 case 'order.refundIssue': {
  fields(args,['amount','refundDate','refundMethod']);
  const order=find(data.orders,id), paid=amount(args.amount);
  const method=typeof args.refundMethod==='string'?args.refundMethod.trim():'';
  const date=args.refundDate;
  const validDate=typeof date==='string' && /^\d{4}-\d{2}-\d{2}$/.test(date) &&
   Number.isFinite(Date.parse(date)) && new Date(date).toISOString().startsWith(date+'T');
  const today=new Date(Date.now()+7*3600000).toISOString().slice(0,10);
  if(!paid||!method||method.length>120||!validDate||date>today)bad('Nhập số tiền dương, phương thức và ngày chi hợp lệ.');
  const gross=order.payments.reduce((sum,p)=>sum+(p.voided?0:p.amount),0);
  if(paid>gross-(order.refund??0))bad('Tiền hoàn vượt số tiền thực thu còn giữ.');
  order.refund=(order.refund??0)+paid;
  order.refundMethod=method;
  audit.id=`PC-${operationId}`;
  audit.refundVoucher={amount:paid,date,method,beneficiary:order.customerName||data.customers.find(row=>row.id===order.customerId)?.name||'Khách lẻ'};
  result={id,voucherId:audit.id,refund:order.refund,...audit.refundVoucher};
  break;
 }
 case 'order.refundVoid': {
  fields(args,['voucherId']);
  const order=find(data.orders,id);
  const voucher=find(listRefundVouchers(data.audit,id),args.voucherId);
  if(voucher.voided||(order.refund??0)<voucher.amount)bad('Phiếu đã hủy hoặc số hoàn không khớp.');
  order.refund-=voucher.amount;
  audit.voidRefundVoucher=voucher.id;
  result={id,voucherId:voucher.id,refund:order.refund,voided:true};
  break;
 }
 }
 data.audit.push(audit);
 return {data,result};
}
// Validate against the very same compiled VLXD domain before writing; preserve raw historical fields.
export async function calculateFinal(before,commands,actor,id,calculate){
 if(commands.length!==1||!isFinalCommand(commands[0].type))bad('Dùng một thao tác quản trị tổng hợp mỗi lần.');
 const initial=await calculate(before,[],actor,id);
 const {data,result}=applyFinalCommand(before,commands[0],actor,id);
 const checked=await calculate(data,[],actor,id);
 return {...checked,data,normalizedBefore:before,result:[result],beforeBooks:initial.afterBooks};
}
export function finalWarnings(type){
 if(!isFinalCommand(type))return [];
 const common=['Không chuyển tiền hoặc hoàn tiền ngân hàng; chỉ đính chính dữ liệu. Nhật ký và bản trước/sau vẫn được giữ.'];
 if(type==='order.refundIssue')common.push('Chỉ ghi số tiền đã chi ở lần này. Một phiếu chi được tạo cùng cập nhật hóa đơn.');
 if(type==='order.refundVoid')common.push('Chỉ hủy phiếu nhập nhầm. Không dùng để ghi nhận tiền đã được khách trả lại.');
 if(type==='order.purge')common.push('Xóa hóa đơn, khoản thu trên hóa đơn và toàn bộ chuyến giao liên kết; bù lại kho theo phân bổ gốc; giữ mã request chống tạo lại.');
 if(type==='product.purgeCascade')common.push('Xóa cả hóa đơn nhiều mặt hàng nếu có hàng này, toàn bộ chuyến giao liên kết và khoản thu trên các hóa đơn đó. Bù kho các hàng còn lại; lịch sử nhập kho/audit vẫn giữ.');
 if(type==='customer.purgeDetach')common.push('Giữ hóa đơn và khoản thu, bỏ liên kết khách; số dư sổ khách và điều chỉnh riêng của khách bị loại khỏi báo cáo công nợ theo khách.');
 if(type.startsWith('payment.')||type==='order.refundCorrect')common.push('Nhập tổng tiền đã hoàn từ trước đến nay. Thu ròng được tính vào đúng đơn. Tiền thừa không tự trừ nợ đơn khác.');
 return common;
}
