// Product units share the exact integer scale used by lib/domain/unit_rules.dart.
// Switching the displayed direction alone never changes the stored ratio.
export const UNIT_SCALE = 10000;
export function canonicalUnit(input) {
  const s=String(input??'').trim(), k=s.toLowerCase().replaceAll(' ','');
  return ['m2','m^2','m²'].includes(k)?'m²':['m3','m^3','m³'].includes(k)?'m³':s;
}
export function productUnits(row={}) {
  const unit=canonicalUnit(row.unit)|| (canonicalUnit(row.size)==='m³'?'m³':'m²');
  const ratio=Number.isSafeInteger(row.ratio)?row.ratio:0;
  const secondaryUnit=ratio>0?(canonicalUnit(row.secondaryUnit)|| (unit==='m³'?'':'thùng')):'';
  return {unit,secondaryUnit,ratio};
}
export function conversionText(ratio, reverse=false) {
  if(!Number.isSafeInteger(ratio)||ratio<0||ratio>100000000)throw Error('Hệ số quy đổi không hợp lệ.');
  if(!ratio)return '';
  return reverse?String(Number((UNIT_SCALE/ratio).toFixed(12))):String(ratio/UNIT_SCALE);
}
export function conversionRatio(text, reverse=false) {
  const s=String(text??'').trim();
  if(!s)return 0;
  const match=/^(\d+)(?:[.,](\d{1,12}))?$/.exec(s);
  if(!match||s.length>30)throw Error('Nhập hệ số bằng số thập phân, không dùng dấu phân nhóm.');
  const fraction=match[2]??'', divisor=10n**BigInt(fraction.length), numerator=BigInt(match[1])*divisor+BigInt(fraction||'0');
  if(numerator===0n)return 0;
  const a=reverse?10000n*divisor:10000n*numerator,b=reverse?numerator:divisor;
  const result=(2n*a+b)/(2n*b);
  if(result<1n||result>100000000n)throw Error('Hệ số quy đổi vượt phạm vi hệ thống.');
  return Number(result);
}
export function validateUnitPair(base,secondary,ratio) {
  const unit=canonicalUnit(base), secondaryUnit=canonicalUnit(secondary);
  if(!unit||unit.length>40||secondaryUnit.length>40||!Number.isSafeInteger(ratio)||ratio<0||ratio>100000000||((ratio>0)!==!!secondaryUnit)||secondaryUnit.toLowerCase()===unit.toLowerCase())throw Error('Kiểm tra đơn vị chính, đơn vị phụ và hệ số quy đổi.');
  return {unit,secondaryUnit,ratio};
}
export function validReason(value,max=1000) {
  return typeof value==='string'&&value.length<=max&&value.trim().split(/\s+/u).filter(x=>/\p{L}|\p{N}/u.test(x)).length>=4;
}

// Fixed-point helpers for the typed UI; backend preview remains authoritative.
export function baseAreaFromSale(quantity,factor){
  const m=/^(\d+)(?:[.,](\d{1,4}))?$/.exec(String(quantity).trim());
  if(!m||!Number.isSafeInteger(factor)||factor<1||factor>100000000)throw Error('Số lượng hoặc đơn vị bán không hợp lệ.');
  const q=BigInt(m[1])*10000n+BigInt((m[2]??'').padEnd(4,'0'));
  const a=(q*BigInt(factor)+5000n)/10000n;
  if(a<1n||a>10000000000n)throw Error('Số lượng vượt giới hạn hoặc quá nhỏ.');
  return Number(a);
}
export function invoiceEstimate(lines,ship,discount,{multiplePrices=false}={}){
  const groups=new Map();
  for(const {productId,area,basePrice} of lines){
    if(!productId||!Number.isSafeInteger(area)||area<=0||area>10000000000||!Number.isSafeInteger(basePrice)||basePrice<1||basePrice>1000000000)throw Error('Kiểm tra dòng hàng.');
    const key=multiplePrices?JSON.stringify([productId,basePrice]):productId;
    const prev=groups.get(key);if(prev&&prev.price!==basePrice)throw Error('Một mặt hàng phải dùng cùng giá cơ sở.');
    groups.set(key,{area:(prev?.area??0n)+BigInt(area),price:basePrice});
  }
  if(!groups.size||![ship,discount].every(v=>Number.isSafeInteger(v)&&v>=0))throw Error('Kiểm tra phí giao và giảm giá.');
  let gross=0n;for(const g of groups.values())gross+=(g.area*BigInt(g.price)+5000n)/10000n;
  const total=gross-BigInt(discount)+BigInt(ship);
  if(BigInt(discount)>gross||total>9000000000000n||gross>BigInt(Number.MAX_SAFE_INTEGER))throw Error('Tổng tiền hoặc giảm giá vượt giới hạn.');
  return {gross:Number(gross),total:Number(total)};
}
export function lotTotals(row){
  if(!row||!Array.isArray(row.lots)||!row.lots.every(l=>Number.isSafeInteger(l.area)&&Number.isSafeInteger(l.reserved)))return null;
  const stock=row.lots.reduce((n,l)=>n+l.area,0),held=row.lots.reduce((n,l)=>n+l.reserved,0);
  return [stock,held,stock-held].every(Number.isSafeInteger)?{stock,held,available:stock-held}:null;
}
export function debtBalance(row){return row&&Number.isSafeInteger(row.receivable)&&Number.isSafeInteger(row.received)&&Number.isSafeInteger(row.receivable-row.received)?row.receivable-row.received:null;}
// VLXD App uses raw base64 image bytes, not URL strings. Never fetch external URLs.
export function photoSource(value){
 if(typeof value!=='string'||value.length>1000000||value.length%4!==0||! /^[A-Za-z0-9+/]+={0,2}$/.test(value))return null;
 const mime=value.startsWith('/9j/')?'jpeg':value.startsWith('iVBORw0KGgo')?'png':value.startsWith('R0lGOD')?'gif':value.startsWith('UklGR')?'webp':null;
 return mime?'data:image/'+mime+';base64,'+value:null;
}
