import { readFile } from 'node:fs/promises';
import { before, after, beforeEach, test } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, setDoc, getDoc, updateDoc, deleteDoc, writeBatch, serverTimestamp } from 'firebase/firestore';

let env;
const path = 'stores/bay-hai';
before(async () => {
  env = await initializeTestEnvironment({ projectId: 'demo-vlxd-tests', firestore: {
    host: '127.0.0.1', port: 8080,
    rules: await readFile(new URL('../../firestore.rules', import.meta.url), 'utf8'),
  }});
});
after(async () => { await env?.cleanup(); });
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async c => {
    for (const [uid, role, active] of [['owner','owner',true],['sales','sales',true],['driver','driver',true],['locked','sales',false]]) {
      await setDoc(doc(c.firestore(), `users/${uid}`), {role,active,displayName:uid,mustChangePassword:false});
    }
  });
});
const db = (uid) => uid ? env.authenticatedContext(uid).firestore() : env.unauthenticatedContext().firestore();
function commit(firestore, uid, mutationId, records, revision = 1, storeId = 'bay-hai') {
  const storePath = `stores/${storeId}`;
  const batch = writeBatch(firestore);
  const envelope = { revision, mutationId, updatedBy: uid, updatedAt: serverTimestamp() };
  const auditId = `commit-${mutationId}`;
  batch.set(doc(firestore, `${storePath}/meta/state`), {...envelope,auditId});
  batch.set(doc(firestore, `${storePath}/audit/${auditId}`), {...envelope,value:{id:auditId,actor:uid,action:'test',target:mutationId,detail:'test',at:'2026-11-03'}});
  for (const [collection, value] of records) batch.set(doc(firestore, `${storePath}/${collection}/${value.id}`), {...envelope,value});
  return batch.commit();
}
const product = {id:'P1',code:'P1',name:'Prime',size:'60×60',supplier:'Prime',price:240000,ratio:14400,minimum:0,active:true,images:[],lots:[]};

async function setupReturn(storeId) {
  await env.withSecurityRulesDisabled(async c => {
    if (storeId === 'hai-soc') {
      for (const [uid,role] of [['owner','owner'],['sales','sales']]) {
        await setDoc(doc(c.firestore(),`stores/${storeId}/members/${uid}`), {role,active:true,displayName:uid,mustChangePassword:false});
      }
    }
  });
  const lot={id:'L1',area:0,reserved:0,cost:300,date:'2026-11-27',ratio:10000};
  const p={...product,ratio:10000,lots:[lot]};
  const order={id:'DH1',requestId:'sale1',actor:'owner',customerId:'',status:'Đã bán',total:1000,subtotal:1000,ship:0,lines:[{productId:'P1',area:20000,amount:1000,allocations:[{lot:'L1',area:20000,cost:300}]}],payments:[{id:'pay1',amount:1000}]};
  await assertSucceeds(commit(db('owner'),'owner','sale1',[['orders',order],['requests',{id:'sale1',orderId:'DH1'}],['products',p]],1,storeId));
  const next={...order,total:500,subtotal:500,lines:[{...order.lines[0],area:10000,amount:500,allocations:[{lot:'L1',area:10000,cost:300}]}],refund:500,refundMethod:'Tiền mặt',lastPartialReturnId:'ret1'};
  const entry={id:'ret1',actor:'owner',kind:'partialReturn',ref:'DH1',label:'Trả một phần',amount:500,method:'cash',note:'Kiểm thử',date:'2026-11-27',at:'2026-11-27T00:00:00Z'};
  const restored={...p,lots:[{...lot,area:10000}]};
  const movement={id:'ret1-0',product:'P1',productId:'P1',lot:'L1',area:10000,type:'Trả một phần',orderId:'DH1',actor:'owner',at:'2026-11-27T00:00:00Z'};
  return {next,entry,restored,movement};
}
for (const storeId of ['bay-hai','hai-soc']) {
  test(`partial return ${storeId}: reject missing ledger, excessive refund, and sales; accept atomic owner batch`, async () => {
    const {next,entry,restored,movement}=await setupReturn(storeId);
    const records=(order=next,receipt=entry)=>[['orders',order],['businessEntries',receipt],['products',restored],['stockMoves',movement]];
    await assertFails(commit(db('owner'),'owner','ret1',[['orders',next],['products',restored]],2,storeId));
    await assertFails(commit(db('owner'),'owner','ret1',records({...next,refund:501}),2,storeId));
    await assertFails(commit(db('owner'),'owner','ret1',records(next,{...entry,ref:'WRONG'}),2,storeId));
    await assertFails(commit(db('sales'),'sales','ret1',[['orders',next],['businessEntries',{...entry,actor:'sales'}],['products',restored],['stockMoves',{...movement,actor:'sales'}]],2,storeId));
    await assertSucceeds(commit(db('owner'),'owner','ret1',records(),2,storeId));
    await assertFails(commit(db('owner'),'owner','ret2',records({...next,total:400,subtotal:400}),3,storeId));
  });
}
