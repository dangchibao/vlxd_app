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
