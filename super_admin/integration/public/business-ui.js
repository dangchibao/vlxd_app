import {scaledQuantity} from './form-ui.js';
export const importColumns=[['code','Mã hàng'],['name','Tên hàng'],['size','Quy cách'],['unit','Đơn vị chính'],['secondaryUnit','Đơn vị phụ'],['ratio','Quy đổi'],['price','Giá bán'],['supplier','Nhà cung cấp'],['minimum','Ngưỡng tồn'],['note','Ghi chú']];
// Accept Excel's comma or semicolon separated UTF-8 CSV, quoted newlines and BOM.
export function parseCsv(text){
 if(typeof text!=='string'||text.length>500000)throw Error('Tệp quá lớn hoặc không phải văn bản CSV.');
 text=text.replace(/^\uFEFF/,'');const delimiter=text.split(/\r?\n/,1)[0].includes(';')?';':',';
 const rows=[];let row=[],cell='',quoted=false,closed=false;
 const push=()=>{row.push(cell);cell='';closed=false;};const line=()=>{push();if(row.some(v=>v.trim()!==''))rows.push(row);row=[];};
 for(let i=0;i<text.length;i++){const c=text[i];if(quoted){if(c==='"'){if(text[i+1]==='"'){cell+='"';i++;}else{quoted=false;closed=true;}}else cell+=c;continue;}
 if(c===delimiter){push();continue;}if(c==='\r'||c==='\n'){if(c==='\r'&&text[i+1]==='\n')i++;line();continue;}if(closed)throw Error('Tệp CSV có ký tự sau dấu ngoặc kép.');if(c==='"'){if(cell)throw Error('Dấu ngoặc kép không hợp lệ.');quoted=true;}else cell+=c;}
 if(quoted)throw Error('Tệp CSV thiếu dấu ngoặc kép đóng.');if(cell||row.length||closed)line();return rows;
}
export function importRows(text){const [header,...rows]=parseCsv(text);if(!header||!rows.length||rows.length>25)throw Error('Tệp cần từ 1 đến 25 hàng dữ liệu.');const keys=header.map(h=>importColumns.find(([k,label])=>h.trim()===label||h.trim()===k)?.[0]);if(keys.some(k=>!k)||new Set(keys).size!==keys.length||['code','name','unit','ratio','price','minimum'].some(k=>!keys.includes(k)))throw Error('Tên cột không đúng. Hãy tải mẫu nhập danh mục.');return rows.map((row,i)=>{if(row.length!==keys.length)throw Error(`Dòng ${i+2}: sai số cột.`);const v=Object.fromEntries(keys.map((key,n)=>[key,row[n].trim()]));if(!/^\d+$/.test(v.price)||!Number.isSafeInteger(Number(v.price)))throw Error(`Dòng ${i+2}: giá bán phải là số nguyên, không dấu phân cách.`);return {...v,price:Number(v.price),ratio:scaledQuantity(v.ratio),minimum:scaledQuantity(v.minimum)};});}
function dateKey(value){if(typeof value!=='string'||!Number.isFinite(Date.parse(value)))return null;const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Ho_Chi_Minh',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date(value));const get=k=>parts.find(p=>p.type===k).value;return `${get('year')}-${get('month')}-${get('day')}`;}
export function salesReport(rows,start,end){if(!/^\d{4}-\d{2}-\d{2}$/.test(start)||!/^\d{4}-\d{2}-\d{2}$/.test(end)||start>end)throw Error('Chọn khoảng ngày hợp lệ.');const result={sold:0,held:0,other:0,total:0,rows:[],unknownDates:0,unknownAmounts:0};let amount=0n;for(const row of rows){const v=row.value??row;const day=dateKey(v.soldAt??v.at);if(!day){result.unknownDates++;continue;}if(day<start||day>end)continue;result.rows.push({...row,day});if(v.status==='Đã bán'){result.sold++;if(!Number.isSafeInteger(v.total)||v.total<0)result.unknownAmounts++;else amount+=BigInt(v.total);}else if(v.status==='Giữ hàng')result.held++;else result.other++;}result.total=result.unknownDates||result.unknownAmounts||amount>BigInt(Number.MAX_SAFE_INTEGER)?null:Number(amount);return result;}

// Read-only report: matches the app's current-document report, not cash flow.
export const ledgerLabels = Object.freeze({
  expense: 'Chi phí', expenseReverse: 'Hủy chi phí',
  salaryPay: 'Chi lương', salaryAdjust: 'Điều chỉnh lương',
  supplierBill: 'Công nợ nhà cung cấp', supplierPay: 'Trả nợ nhà cung cấp',
  supplierDueDate: 'Hạn trả nhà cung cấp', supplierProfile: 'Hồ sơ nhà cung cấp',
  supplierLink: 'Liên kết nhà cung cấp', supplierReturn: 'Trả hàng nhà cung cấp',
  fundOpen: 'Thiết lập số dư', fundClose: 'Kiểm tra số dư thực tế',
  fundTransfer: 'Chuyển quỹ', otherIncome: 'Thu khác', otherExpense: 'Chi khác',
  capitalIn: 'Chủ nạp tiền', capitalOut: 'Chủ rút tiền', financeReverse: 'Hủy chứng từ quỹ',
  dueDate: 'Hạn thu của khách', stockCount: 'Kiểm kê', stockLoss: 'Hàng hỏng / hao hụt',
  stockGain: 'Kiểm kê tăng', quote: 'Báo giá', quoteRevision: 'Cập nhật báo giá',
  partialReturn: 'Khách trả một phần',
});
export function supplierBillBalances(entries) {
 const balances = new Map(entries.filter(entry => entry.kind === 'supplierBill')
   .map(entry => [entry.id, Number.isSafeInteger(entry.amount) ? entry.amount : null]));
 for (const entry of entries) {
  if (!balances.has(entry.ref) || !['supplierPay', 'supplierReturn'].includes(entry.kind)) continue;
  const current = balances.get(entry.ref);
  const deduction = entry.kind === 'supplierPay' ? entry.amount : entry.details?.credit;
  balances.set(entry.ref, current !== null && Number.isSafeInteger(deduction) ? current - deduction : null);
 }
 return balances;
}

export function supplierReceiptGroups(entries, movements) {
 const receipts = new Map(movements.filter(row => row.type === 'Nhập kho').map(row => [row.id, row]));
 const bills = entries.filter(row => row.kind === 'supplierBill');
 const linkedReceipts = new Set(bills.map(bill => bill.ref));
 const linkOrder = row => `${String(row.at).replace(/(\.\d{3})Z$/, (_, fraction) => `${fraction}000Z`)} ${row.id}`;
 const links = new Map();
 for (const row of entries.filter(row => row.kind === 'supplierLink')) {
   const previous = links.get(row.ref);
   if (!previous || linkOrder(row) > linkOrder(previous)) links.set(row.ref, row);
 }
 return {bills,
   assignedSupplier: bill => links.get(bill.id)?.supplierId ?? bill.supplierId ?? receipts.get(bill.ref)?.supplierId,
   stockOnly: [...receipts.values()].filter(row => row.supplierId && !linkedReceipts.has(row.id))};
}

export function managementReport(orders,payroll,deliveries,entries,start,end){
 if(!/^\d{4}-\d{2}-\d{2}$/.test(start)||!/^\d{4}-\d{2}-\d{2}$/.test(end)||start>end)throw Error('Khoảng ngày không hợp lệ.');
 const valid=n=>Number.isSafeInteger(n)&&n>=0, unwrap=r=>r.value??r;
 const within=d=>typeof d==='string'&&d>=start&&d<=end;
 const affectsPeriod=(eventDay,saleDay)=>!eventDay||!saleDay||within(eventDay)||within(saleDay);
 const saleDates=new Map(orders.map(row=>{const order=unwrap(row);return [order.id,dateKey(order.soldAt??order.at)];}));
 let sales=0n,cost=0n,salary=0n,paid=0n,delivery=0n,unknownSales=0,unknownCost=0,unknownSalary=0,unknownDelivery=0,returned=0;
 for(const row of orders){const o=unwrap(row);if(o.status==='Đã trả hàng'){const d=dateKey(o.returnedAt),sold=dateKey(o.soldAt??o.at);if(!d||!sold||within(d)||within(sold))returned++;}if(o.status!=='Đã bán')continue;
 const d=dateKey(o.soldAt??o.at);if(!d){unknownSales++;unknownCost++;continue;}if(!within(d))continue;
 if(valid(o.total))sales+=BigInt(o.total);else unknownSales++;
 if(!Array.isArray(o.lines)||!o.lines.length){unknownCost++;continue;}
 for(const l of o.lines){if(!l||!valid(l.area)||!Array.isArray(l.allocations)){unknownCost++;continue;}let q=0n,c=0n,ok=true;
 for(const a of l.allocations){if(!a||!valid(a.area)||!a.area||!valid(a.cost)||typeof a.lot!=='string'||a.lot.startsWith('AM-')){ok=false;break;}q+=BigInt(a.area);c+=(BigInt(a.area)*BigInt(a.cost)+5000n)/10000n;}
 if(!ok||q===0n||q!==BigInt(l.area))unknownCost++;else cost+=c;
 }}
 for(const row of payroll){const p=unwrap(row);if(p.adminVoided===true&&p.salary===0&&p.advance===0)continue;const m=/^(0?[1-9]|1[0-2])\/([0-9]{4})$/.exec(String(p.period));if(!m){unknownSalary++;continue;}
 const mo=Number(m[1]),y=Number(m[2]),prefix=`${m[2]}-${String(mo).padStart(2,'0')}`,first=prefix+'-01',last=prefix+'-'+new Date(Date.UTC(y,mo,0)).getUTCDate();if(last<start||first>end)continue;
 if(first<start||last>end||p.archived===true||!valid(p.salary)||!valid(p.advance)||p.advance>p.salary){unknownSalary++;continue;}salary+=BigInt(p.salary);paid+=BigInt(p.advance);}
 for(const row of deliveries){const d=unwrap(row);if(d.status!=='Đã xong')continue;const day=dateKey(d.finishedAt);if(!day){unknownDelivery++;continue;}if(!within(day))continue;if(valid(d.cost))delivery+=BigInt(d.cost);else unknownDelivery++;}
 const number=n=>n===null||n>BigInt(Number.MAX_SAFE_INTEGER)||n<BigInt(Number.MIN_SAFE_INTEGER)?null:Number(n);
 const entryKinds=new Map(entries.map(row=>{const entry=unwrap(row);return [entry.id,entry.kind];}));
 let expense=0n,otherIncome=0n,loss=0n,partial=0,unknownReversals=0;
 for(const row of entries){
  const e=unwrap(row),day=dateKey(e.date);
  if(e.kind==='partialReturn'&&affectsPeriod(day,saleDates.get(e.ref)))partial++;
  if(!within(day)||!valid(e.amount))continue;
  const amount=BigInt(e.amount);
  if(e.kind==='expense'||e.kind==='otherExpense')expense+=amount;
  if(e.kind==='expenseReverse')expense-=amount;
  if(e.kind==='otherIncome')otherIncome+=amount;
  if(e.kind==='financeReverse'){
   const original=entryKinds.get(e.ref);
   if(original==='otherExpense')expense-=amount;
   else if(original==='otherIncome')otherIncome-=amount;
   else if(!original)unknownReversals++;
  }
  if(['stockCount','stockLoss'].includes(e.kind))loss+=amount;
 }
 const gross=unknownSales||unknownCost?null:sales-cost;
 const provisional=gross===null||unknownSalary||unknownDelivery||returned||partial||unknownReversals?null:gross-salary-delivery-expense-loss+otherIncome;
 const rows=[['Tiền bán (đơn hiện còn Đã bán)',unknownSales?null:number(sales)],['Giá vốn đã xác định',unknownCost?null:number(cost)],['Chênh lệch bán - vốn',number(gross)],['Lương theo kỳ',unknownSalary?null:number(salary)],['Đã ứng/trả của kỳ lương (không theo ngày chi)',unknownSalary?null:number(paid)],['Lương còn phải trả',unknownSalary?null:number(salary-paid)],['Chi phí chuyến đã hoàn tất',unknownDelivery?null:number(delivery)],['Chi phí vận hành đã ghi',unknownReversals?null:number(expense)],['Hao hụt đã ghi',number(loss)]];
 if(otherIncome!==0n||unknownReversals)rows.push(['Thu khác đã ghi',unknownReversals?null:number(otherIncome)]);
 rows.push(['Kết quả tạm tính trước thuế',number(provisional)]);
 const warnings=[];if(unknownSales)warnings.push(`${unknownSales} đơn thiếu ngày/tổng tiền.`);if(unknownCost)warnings.push(`${unknownCost} dòng/đơn thiếu giá vốn.`);if(unknownSalary)warnings.push(`${unknownSalary} kỳ lương cần đối chiếu.`);if(unknownDelivery)warnings.push(`${unknownDelivery} chuyến giao cần đối chiếu.`);if(returned)warnings.push(`${returned} đơn trả hàng cần đối chiếu lịch sử.`);if(partial)warnings.push(`${partial} chứng từ trả hàng một phần cần đối chiếu lịch sử.`);if(unknownReversals)warnings.push(`${unknownReversals} chứng từ hủy quỹ thiếu bản gốc.`);warnings.push('Chỉ tính các chứng từ chi phí đã nhập; chưa đối chiếu chi phí lịch sử, thuế và dòng tiền.');return {rows,warnings};
}
