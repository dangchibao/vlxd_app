import test from 'node:test';
import assert from 'node:assert/strict';
import {seedStores} from '../super_admin/demo.mjs';
import {loadCalculator} from './domain-js.mjs';
const calc=await loadCalculator();
function fixture(){const d=seedStores()['hai-soc'].data,p=d.products[0],lot=p.lots[0];lot.initialArea=lot.area;d.stockMoves.push({id:'receipt-1',product:p.code,productId:p.id,lot:lot.id,type:'Nhập kho',area:lot.area,cost:lot.cost,at:'2026-11-24T00:00:00Z',actor:'test'});return d;}
const command={type:'lot.void',id:'DEMO-GACH-1',args:{lotId:'LOT-DEMO-GACH-1'},reason:'Hủy phiếu nhập nhầm thử nghiệm'};
function checkVoid(d,r){const before=d.products[0].lots[0],lot=r.data.products[0].lots[0];assert.equal(lot.area,before.area-before.initialArea);assert.equal(lot.initialArea,0);const move=r.data.stockMoves.find(x=>x.id===lot.adminReceiptOverrideId);assert.ok(move);assert.equal(move.receiptId,'receipt-1');assert.equal(move.correctedInitialArea,0);assert.equal(move.area,-before.initialArea);assert.equal(move.cost,lot.cost);assert.deepEqual(r.data.stockMoves.find(x=>x.id==='receipt-1'),d.stockMoves[0]);assert.equal(r.summary.purchases,0);}
test('void receipt preserves original journal and excludes purchase through full-control override',async()=>{const d=fixture();checkVoid(d,await calc(d,[command],'tester','void-1'));});
test('void requires a uniquely identified original receipt; does not reject consumed stock or historical cost difference',async()=>{for(const mutate of [d=>d.stockMoves=[],d=>d.stockMoves.push({...d.stockMoves[0],id:'receipt-2'}),d=>d.stockMoves[0].productId='other-product']){const d=fixture();mutate(d);await assert.rejects(calc(d,[command],'tester','void-2'));}for(const mutate of [d=>d.stockMoves[0].cost++,d=>d.products[0].lots[0].area--]){const d=fixture();mutate(d);checkVoid(d,await calc(d,[command],'tester','void-3'));}});
