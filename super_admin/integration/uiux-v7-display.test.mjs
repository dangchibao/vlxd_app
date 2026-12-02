import test from 'node:test';
import assert from 'node:assert/strict';
import {readableDocumentCode,entryDisplayCode,quoteHistory,quoteDocument} from './public/quote-files.js';
import {matchesRow} from './public/friendly-ui.js';
const original={id:'quote-1',kind:'quote',at:'2026-11-01T00:00:00Z',date:'2026-11-01',amount:100000,note:JSON.stringify({customerName:'Khách lẻ',customerId:'',shipping:0,discount:0,lines:[{productId:'p',price:100000,area:10000}]})};
const archive={...original,id:'arch-1',kind:'quoteRevision',ref:original.id,at:'2026-11-02T00:00:00Z',amount:0,note:JSON.stringify({archived:true,shipping:0,discount:0,lines:[]})};
const restore={...original,id:'restore-1',kind:'quoteRevision',ref:original.id,at:'2026-11-03T00:00:00Z'};
test('V4 numeric display parity, both stores and old delivery codes',()=>{
 assert.equal(readableDocumentCode('bay-hai','GH','GH-000000ff'),'BH-GH-000000000255');
 assert.equal(readableDocumentCode('hai-soc','BG','abc'),'HS-BG-000001677554');
 assert.equal(readableDocumentCode('bay-hai','PT','abc'),'BH-PT-000001677554');
 assert.equal(entryDisplayCode('hai-soc',archive),entryDisplayCode('hai-soc',original));
 assert(matchesRow({id:'GH-000000ff',value:{}},'BH-GH-000000000255','bay-hai','deliveries'));
 assert(!matchesRow({id:'GH-000000ff',value:{}},'HS-GH-000000000255','bay-hai','deliveries'));
});
test('archived quotes retain prior printable snapshot but not an active status',()=>{
 const [q]=quoteHistory([archive,original]);assert.equal(q.archived,true);assert.equal(q.row.id,archive.id);assert.equal(q.source.id,original.id);assert.equal(quoteDocument('bay-hai',q.original,q.source).total,100000);
});
test('restore uses latest revision regardless of arrival order',()=>{
 for(const entries of [[restore,archive,original],[original,restore,archive]]){const [q]=quoteHistory(entries);assert.equal(q.archived,false);assert.equal(q.source.id,restore.id);assert.equal(quoteDocument('hai-soc',q.original,q.source).code,readableDocumentCode('hai-soc','BG',original.id));}
});
test('malformed or inconsistent historical quote is rejected, not silently recovered',()=>{
 const [q]=quoteHistory([archive,{...original,note:'bad json'}]);assert.throws(()=>quoteDocument('bay-hai',q.original,q.source));
 assert.throws(()=>quoteDocument('bay-hai',original,{...original,amount:1}));
});
