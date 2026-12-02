import test from 'node:test';
import assert from 'node:assert/strict';
import {readableDocumentCode,readableActorCode,recordDisplayCode} from './public/quote-files.js';
import {matchesRow} from './public/friendly-ui.js';

test('V8 readable aliases preserve store scope, original identifiers, legacy orders and parity with Flutter',()=>{
 const raw='12345678-1234-4234-abcd-1234567890ab';
 const row={id:raw,value:{name:'Khách',actor:raw}};
 assert.equal(readableDocumentCode('hai-soc','KH','abc'),'KH-X0000ZYEQ');
 assert.equal(readableDocumentCode('hai-soc','HD','DH-3'),'HS-HD-000003');
 assert.match(readableDocumentCode('hai-soc','LO',raw),/^HS-LO-\d{12}$/);
 for(const [collection,type] of [['customers','KH'],['accounts','NV'],['orders','HD']]){
  const code=recordDisplayCode('hai-soc',collection,row);
  assert.equal(code,readableDocumentCode('hai-soc',type,raw));
  assert(matchesRow(row,code,'hai-soc',collection));
  assert(matchesRow(row,raw,'hai-soc',collection));
  if(collection!=='customers')assert(!matchesRow(row,code,'bay-hai',collection));
 }
 assert.equal(readableActorCode('hai-soc',raw),readableDocumentCode('hai-soc','NV',raw));
 assert.equal(readableActorCode('hai-soc','Chủ cửa hàng'),'Chủ cửa hàng');
 assert.equal(row.id,raw);
});

test('short customer references and actual supplier profile code are searchable',()=>{
 assert.equal(readableDocumentCode('bay-hai','KH','KH002'),'KH-002');
 const row={id:'event123',value:{kind:'supplierProfile',ref:'supplier123',label:'Bảo',details:{code:'NCC-001'}}};
 assert.equal(recordDisplayCode('hai-soc','businessEntries',row),'NCC-001');
 assert(matchesRow(row,'ncc-001','hai-soc','businessEntries'));
 assert(matchesRow(row,'bao','hai-soc','businessEntries'));
 assert.equal(row.value.ref,'supplier123');
});
