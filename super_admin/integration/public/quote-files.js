// Display codes mirror Flutter V4; never use as mutation identifiers.
export function readableDocumentCode(store, type, id) {
  if (typeof id !== 'string' || !id) return '—';
  if (type === 'KH') {
    const legacy = /^KH-?(\d+)$/i.exec(id);
    if (legacy) return `KH-${legacy[1].padStart(3,'0')}`;
    let checksum=0;
    for(let i=0;i<id.length;i++) checksum=(checksum*131+id.charCodeAt(i))%1000000000000;
    return `KH-X${checksum.toString(36).toUpperCase().padStart(8,'0')}`;
  }
  const prefix = store === 'hai-soc' ? 'HS' : 'BH';
  const order = type === 'HD' && /^DH-([1-9][0-9]*)$/.exec(id);
  if (order) return `${prefix}-HD-${order[1].padStart(6,'0')}`;
  const legacy = type === 'GH' && /^GH-([0-9a-fA-F]{8})$/.exec(id);
  let n = legacy ? parseInt(legacy[1],16) : 0;
  if (!legacy) for (let i=0;i<id.length;i++) n=(n*131+id.charCodeAt(i))%1000000000000;
  return `${prefix}-${type}-${String(n).padStart(12,'0')}`;
}
export function readableActorCode(store,id) {
  if (typeof id !== 'string' || !id.trim()) return '—';
  return /\s/.test(id.trim()) ? id : readableDocumentCode(store,'NV',id);
}
export function recordDisplayCode(store,collection,row) {
  const value=row.value??row;
  const id=row.id??value.id;
  if (collection==='businessEntries') return entryDisplayCode(store,{...value,id});
  const type=({orders:'HD',customers:'KH',accounts:'NV',deliveries:'GH',stockMoves:'CT',payroll:'LG',suppliers:'NCC'})[collection];
  if (type) return readableDocumentCode(store,type,id);
  return value.code??'—';
}
export function entryDisplayCode(store,row) {
  const kind=row.kind;
  if(kind==='supplierProfile') return row.details?.code??'—';
  const type=({supplierBill:'PN',supplierReturn:'TH',partialReturn:'TH',quote:'BG',quoteRevision:'BG',stockCount:'KK',stockGain:'KK',stockLoss:'KK',salaryPay:'LG',salaryAdjust:'LG',expense:'PC',supplierPay:'PC',otherExpense:'PC',capitalOut:'PC',expenseReverse:'PT',otherIncome:'PT',capitalIn:'PT',fundTransfer:'CQ'})[kind]??'CT';
  return readableDocumentCode(store,type,kind==='quoteRevision'?row.ref:row.id);
}
export function quoteHistory(entries) {
  const revisions=new Map();
  for(const row of entries.filter(r=>r.kind==='quoteRevision').sort((a,b)=>{const x=a.at+':'+a.id,y=b.at+':'+b.id;return x<y?1:x>y?-1:0;})){
    const list=revisions.get(row.ref)??[];list.push(row);revisions.set(row.ref,list);
  }
  return entries.filter(r=>r.kind==='quote').map(original=>{
    const history=[...(revisions.get(original.id)??[]),original], row=history[0];
    const parse=r=>{try{return JSON.parse(r.note);}catch{return null;}};
    const latest=parse(row), archived=latest?.archived===true;
    // Never silently skip malformed latest or previous active revisions.
    const source=archived?history.slice(1).find(r=>parse(r)?.archived!==true):row;
    return {original,row,archived,source};
  });
}
const moneyOf = (area, price) => (BigInt(area) * BigInt(price) + 5000n) / 10000n;

export function quoteDocument(store, original, latest) {
  const value = JSON.parse(latest.note);
  const integer = x => Number.isSafeInteger(x) && x >= 0;
  if (!Array.isArray(value?.lines) || !value.lines.length ||
      !integer(value.shipping) || !integer(value.discount)) throw Error('Báo giá thiếu dữ liệu gốc.');
  const groups = new Map();
  for (const line of value.lines) {
    if (!line || typeof line.productId !== 'string' || !integer(line.area) ||
        !integer(line.price) || line.area === 0 || line.price === 0) throw Error('Dòng báo giá chưa hợp lệ.');
    const key = JSON.stringify([line.productId, line.price]);
    const area = (groups.get(key)?.area ?? 0) + line.area;
    if (!integer(area)) throw Error('Số lượng vượt giới hạn.');
    groups.set(key, {area, total: moneyOf(area, line.price)});
  }
  const subtotal = [...groups.values()].reduce((sum, group) => sum + group.total, 0n);
  const total = subtotal - BigInt(value.discount) + BigInt(value.shipping);
  if (subtotal < BigInt(value.discount) || !integer(latest.amount) ||
      total !== BigInt(latest.amount) || subtotal > BigInt(Number.MAX_SAFE_INTEGER)) {
    throw Error('Tổng dòng hàng không khớp với báo giá đã lưu.');
  }
  const lines = value.lines.map(line => {
    const group = groups.get(JSON.stringify([line.productId, line.price]));
    const rounded = moneyOf(line.area, line.price);
    const amount = line.area === group.area || rounded > group.total ? group.total : rounded;
    group.area -= line.area;
    group.total -= amount;
    const declared = typeof line.unit === 'string' && line.unit &&
      integer(line.factor) && line.factor > 0 && /^\d+(?:\.\d+)?$/.test(line.quantity);
    return {
      code: line.code ?? '',
      name: line.name ?? 'Hàng theo báo giá',
      unit: declared ? line.unit : line.baseUnit ?? '',
      quantity: declared ? Number(line.quantity) : line.area / 10000,
      price: declared ? Number(BigInt(line.price) * BigInt(line.factor)) / 10000 : line.price,
      amount: Number(amount),
    };
  });
  return {...value, lines, sourceLines: value.lines,
    code: readableDocumentCode(store,'BG',original.id),
    date: latest.date, subtotal: Number(subtotal), total: Number(total)};
}

const xml = value => String(value ?? '').replace(/[\x00-\x08\x0b\x0c\x0e-\x1f]/g, '')
  .replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
const header = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
const sheet = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const pkg = 'http://schemas.openxmlformats.org/package/2006/relationships';

export function quoteRowsForExport(doc, storeName) {
  return [
    [storeName, 'BÁO GIÁ', doc.code],
    ['Ngày', doc.date, 'Khách hàng', doc.customerName ?? 'Khách lẻ'],
    ['Mã hàng', 'Hàng hóa', 'Số lượng', 'ĐVT', 'Đơn giá (đ)', 'Thành tiền (đ)'],
    ...doc.lines.map(row => [row.code, row.name, row.quantity, row.unit, row.price, row.amount]),
    ['Tiền hàng', doc.subtotal], ['Giảm giá', doc.discount],
    ['Phí giao hàng', doc.shipping], ['Tổng báo giá', doc.total],
  ];
}

export function quoteWorkbook(doc, storeName) {
  const rows = quoteRowsForExport(doc, storeName).map((row, index) =>
    '<row r="' + (index + 1) + '">' + row.map((value, column) => {
      const address = String.fromCharCode(65 + column) + (index + 1);
      return typeof value === 'number'
        ? '<c r="' + address + '"><v>' + value + '</v></c>'
        : '<c r="' + address + '" t="inlineStr"><is><t xml:space="preserve">' + xml(value) + '</t></is></c>';
    }).join('') + '</row>').join('');
  return storedZip({
    '[Content_Types].xml': header + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>',
    '_rels/.rels': header + '<Relationships xmlns="' + pkg + '"><Relationship Id="rId1" Type="' + rel + '/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': header + '<workbook xmlns="' + sheet + '" xmlns:r="' + rel + '"><sheets><sheet name="Báo giá" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels': header + '<Relationships xmlns="' + pkg + '"><Relationship Id="rId1" Type="' + rel + '/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
    'xl/worksheets/sheet1.xml': header + '<worksheet xmlns="' + sheet + '"><cols><col min="1" max="1" width="23" customWidth="1"/><col min="2" max="2" width="36" customWidth="1"/><col min="3" max="6" width="18" customWidth="1"/></cols><sheetData>' + rows + '</sheetData></worksheet>',
  });
}

// Small UTF-8, uncompressed ZIP for the five OOXML parts above.
function storedZip(files) {
  const encoder = new TextEncoder(), local = [], central = [];
  let offset = 0, centralSize = 0;
  const bytes = (size, fields) => {
    const data = new Uint8Array(size), view = new DataView(data.buffer);
    for (const [position, width, value] of fields) view[width === 4 ? 'setUint32' : 'setUint16'](position, value, true);
    return data;
  };
  for (const [name, content] of Object.entries(files)) {
    const path = encoder.encode(name), data = encoder.encode(content);
    let crc = 0xffffffff;
    for (const byte of data) {
      crc ^= byte;
      for (let bit = 0; bit < 8; bit++) crc = (crc >>> 1) ^ (crc & 1 ? 0xedb88320 : 0);
    }
    crc = (crc ^ 0xffffffff) >>> 0;
    const first = bytes(30, [[0,4,0x04034b50],[4,2,20],[6,2,0x800],[12,2,33],[14,4,crc],[18,4,data.length],[22,4,data.length],[26,2,path.length]]);
    const dir = bytes(46, [[0,4,0x02014b50],[4,2,20],[6,2,20],[8,2,0x800],[14,2,33],[16,4,crc],[20,4,data.length],[24,4,data.length],[28,2,path.length],[42,4,offset]]);
    local.push(first, path, data);
    central.push(dir, path);
    offset += first.length + path.length + data.length;
    centralSize += dir.length + path.length;
  }
  const count = central.length / 2;
  const end = bytes(22, [[0,4,0x06054b50],[8,2,count],[10,2,count],[12,4,centralSize],[16,4,offset]]);
  return new Blob([...local, ...central, end], {type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'});
}
