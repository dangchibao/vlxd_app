import { test } from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { emulatorAdapter, EMULATOR_PROJECT } from '../emulator.mjs';
import { Operations } from '../operations.mjs';
import { seedStores } from '../demo.mjs';
import { createAdminServer } from '../server.mjs';
import { COPY_FIELDS } from '../core.mjs';

const enabled = process.env.SUPER_ADMIN_EMULATOR_TEST === '1';
test('isolated Auth + Firestore: authorization, atomic race, ACK retry, backup, job and rollback', { skip: !enabled, timeout: 180000 }, async t => {
  // Hard gate before SDK initialization or any destructive test setup.
  for (const key of ['FIRESTORE_EMULATOR_HOST', 'FIREBASE_AUTH_EMULATOR_HOST']) assert.match(process.env[key] ?? '', /^127\.0\.0\.1:\d+$/);
  const project = process.env.GCLOUD_PROJECT ?? EMULATOR_PROJECT; assert.equal(project,EMULATOR_PROJECT);
  const firestoreHost=process.env.FIRESTORE_EMULATOR_HOST, authHost=process.env.FIREBASE_AUTH_EMULATOR_HOST;
  assert.equal((await fetch(`http://${firestoreHost}/emulator/v1/projects/${EMULATOR_PROJECT}/databases/(default)/documents`,{method:'DELETE'})).status,200);
  assert.equal((await fetch(`http://${authHost}/emulator/v1/projects/${EMULATOR_PROJECT}/accounts`,{method:'DELETE'})).status,200);
  const adapter=await emulatorAdapter({...process.env,SUPER_ADMIN_UIDS:'sandbox-super'});t.after(async()=>{await adapter.backend.db.terminate();await adapter.app.delete();});
  const backend=adapter.backend, db=backend.db, auth=adapter.app.auth(), ops=new Operations(backend);
  const password='Sandbox-only-password-2026';
  for (const uid of ['sandbox-super','ordinary-owner','ordinary-sales','disabled-user']) await auth.createUser({uid,email:`${uid}@example.test`,password,disabled:uid==='disabled-user'});
  const signIn=async uid=>{
    const response=await fetch(`http://${authHost}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-key`,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email:`${uid}@example.test`,password,returnSecureToken:true})});
    const value=await response.json();assert.equal(response.status,200);return value.idToken;
  };
  const token=await signIn('sandbox-super'), actor=await adapter.authenticate(token);
  for (const uid of ['ordinary-owner','ordinary-sales']) await assert.rejects(adapter.authenticate(await signIn(uid)),error=>error.status===403);
  await assert.rejects(adapter.authenticate('forged'),error=>error.status===403);
  const seed=seedStores(), batch=db.batch();
  for (const [store,snapshot] of Object.entries(seed)) {
    batch.set(db.doc(`stores/${store}/meta/state`),snapshot.meta);
    for (const [collection,rows] of Object.entries(snapshot.data)) if (Array.isArray(rows)) for (const value of rows) batch.set(db.doc(`stores/${store}/${collection}/${value.id}`),{value,revision:1});
  } await batch.commit();
  const command=price=>({store:'bay-hai',commands:[{type:'product.save',id:'DEMO-GACH-1',args:{price},reason:'Emulator race kiểm thử'}]});
  const p1=await ops.preview(command(120000),actor),p2=await ops.preview(command(130000),actor);
  const race=await Promise.allSettled([ops.apply(p1.id,p1.digest,actor),ops.apply(p2.id,p2.digest,actor)]);
  assert.equal(race.filter(r=>r.status==='fulfilled').length,1);
  const successful=race[0].status==='fulfilled'?p1:p2;
  const secondAdapter=await emulatorAdapter({...process.env,SUPER_ADMIN_UIDS:'sandbox-super'});t.after(async()=>{await secondAdapter.backend.db.terminate();await secondAdapter.app.delete();});
  const restarted=new Operations(secondAdapter.backend),receipt=await restarted.apply(successful.id,successful.digest,actor);
  assert.equal(receipt.id,successful.id);assert.equal((await backend.list('operations')).length,1);
  assert.equal((await db.doc('stores/bay-hai/orders/DEMO-DH-1').get()).data().value.total,338000);
  assert.equal((await db.doc('stores/hai-soc/products/DEMO-GACH-1').get()).data().value.price,110000);
  const backup=await ops.backup(['bay-hai','hai-soc'],actor);assert.equal((await backend.get('backups',backup.id)).sha256,backup.sha256);
  const undo=await ops.undo(receipt.id,actor,'Hoàn tác race kiểm thử');await ops.apply(undo.id,undo.digest,actor);
  assert.equal((await db.doc('stores/bay-hai/products/DEMO-GACH-1').get()).data().value.price,100000);
  const job=await ops.createCopyJob({source:'bay-hai',target:'hai-soc',ids:['DEMO-GACH-1','DEMO-GACH-2'],fields:[...COPY_FIELDS],strategy:'update',reason:'Copy Emulator kiểm thử',chunkSize:1},actor);
  await ops.stepCopy(job.id,0,actor);const finished=await restarted.stepCopy(job.id,1,actor);assert.equal(finished.job.status,'done');
  const concurrentRollback=await Promise.all([ops.rollbackCopy(job.id,actor,'Hoàn tác copy kiểm thử',1),restarted.rollbackCopy(job.id,actor,'Hoàn tác copy kiểm thử',1)]);
  const rollback1=concurrentRollback[0];assert.equal(rollback1.job.status,'rollingback');assert.equal(concurrentRollback[1].operation.id,rollback1.operation.id);
  const rollbackRetry=await restarted.rollbackCopy(job.id,actor,'Hoàn tác copy kiểm thử',1);assert.equal(rollbackRetry.operation.id,rollback1.operation.id);assert.equal(rollbackRetry.job.rollbackIndex,0);
  const rollback2=await restarted.rollbackCopy(job.id,actor,'Hoàn tác chunk đầu',0);assert.equal(rollback2.job.status,'rolledback');
  assert.equal((await ops.rollbackCopy(job.id,actor,'Hoàn tác chunk đầu',0)).operation.id,rollback2.operation.id);
  const retiredCopy = (await db.doc('stores/hai-soc/products/DEMO-GACH-2').get()).data()?.value;
  assert.ok(retiredCopy, 'Retain an inactive record for incremental sync');
  assert.equal(retiredCopy.active, false);
  assert.equal(retiredCopy.deleted, true);
  assert.deepEqual(retiredCopy.lots, []);
  assert.equal((await db.doc('stores/hai-soc/products/DEMO-GACH-1').get()).data().value.price,110000);
  assert.equal((await db.doc('stores/hai-soc/products/DEMO-GACH-1').get()).data().value.lots[0].area,144000);
  // A selective restore must repair the exact request identity in the same
  // transaction as its order, so retries cannot recreate a financial document.
  const restoreBackup = await ops.backup(['bay-hai'],actor);
  const lostRows=db.batch();lostRows.delete(db.doc('stores/bay-hai/orders/DEMO-DH-1'));lostRows.delete(db.doc('stores/bay-hai/requests/DEMO-REQUEST-1'));await lostRows.commit();
  const restorePlan=await ops.restore({backupId:restoreBackup.id,store:'bay-hai',collection:'orders',ids:['DEMO-DH-1'],reason:'Khôi phục hóa đơn bị thiếu Emulator'},actor);
  const restoredReceipt=await ops.apply(restorePlan.id,restorePlan.digest,actor);
  assert.deepEqual(await restarted.apply(restorePlan.id,restorePlan.digest,actor),restoredReceipt);
  const restoredOrder=(await db.doc('stores/bay-hai/orders/DEMO-DH-1').get()).data(), restoredRequest=(await db.doc('stores/bay-hai/requests/DEMO-REQUEST-1').get()).data();
  assert.equal(restoredRequest.value.orderId,restoredOrder.value.id);assert.equal(restoredRequest.revision,restoredOrder.revision);assert.equal(restoredRequest.mutationId,restoredOrder.mutationId);
  const server=createAdminServer({adapter,apiKey:`AIza${'0'.repeat(35)}`});server.listen(0,'127.0.0.1');await once(server,'listening');t.after(()=>new Promise(resolve=>server.close(resolve)));
  const base=`http://127.0.0.1:${server.address().port}`;
  assert.equal((await fetch(base+'/api/admin/operations',{headers:{Authorization:`Bearer ${await signIn('ordinary-owner')}`}})).status,403);
  assert.equal((await fetch(base+'/api/admin/operations',{headers:{Authorization:`Bearer ${token}`}})).status,200);
  await db.doc('users/ordinary-owner').set({role:'owner',active:true,displayName:'Owner thử',mustChangePassword:false});
  const ownerToken=await signIn('ordinary-owner'), rest=`http://${firestoreHost}/v1/projects/${EMULATOR_PROJECT}/databases/(default)/documents`;
  assert.equal((await fetch(`${rest}/stores/bay-hai/products/DEMO-GACH-1`,{headers:{Authorization:`Bearer ${ownerToken}`}})).status,200);
  assert.equal((await fetch(`${rest}/superAdminSandboxOperations/${receipt.id}`,{headers:{Authorization:`Bearer ${ownerToken}`}})).status,403);
  // A changed business row outside meta is also rejected, not overwritten.
  const stale=await ops.preview(command(155000),actor);await db.doc('stores/bay-hai/products/DEMO-GACH-1').update({'value.price':144000});
  await assert.rejects(ops.apply(stale.id,stale.digest,actor),error=>error.code==='ROW_CONFLICT');
  const metaRef=db.doc('stores/bay-hai/meta/state'), validMeta=(await metaRef.get()).data();await metaRef.update({revision:null});
  await assert.rejects(ops.preview(command(160000),actor),error=>error.code==='INVALID_META');
  await metaRef.update({revision:validMeta.revision});
  await auth.updateUser('sandbox-super',{disabled:true});await assert.rejects(adapter.authenticate(token),error=>error.status===403);
  await auth.updateUser('sandbox-super',{disabled:false});await new Promise(resolve=>setTimeout(resolve,1100));await auth.revokeRefreshTokens('sandbox-super');await assert.rejects(adapter.authenticate(token),error=>error.status===403);
});
