// Local UI review only. No production credentials, projects, deployment, or writes.
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { spawnSync } from 'node:child_process';
import assert from 'node:assert/strict';
const root = dirname(dirname(fileURLToPath(import.meta.url)));
const candidate = join(root, 'super_admin');
const project = 'demo-vlxd-superadmin';
const uids = 'unified-test-a,unified-test-b';
const password = 'Synthetic-test-only-2026';
const importFile = p => import(pathToFileURL(join(candidate,p)).href);
const file = p => join(candidate,p);
function checkedRun(args,env,cwd=root) {
  const result = spawnSync(process.execPath,args,{env,cwd,stdio:'inherit',windowsHide:true});
  if(result.error || result.status !== 0) throw Error('Preview step failed or stopped: '+args[0]);
}
async function inside() {
  assert.equal(process.env.GCLOUD_PROJECT,project);
  assert.equal(process.env.SUPER_ADMIN_UIDS,uids);
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8080');
  assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST,'127.0.0.1:9099');
  assert.equal(process.env.SUPER_ADMIN_PROJECT_ROOT,root);
  assert.ok(!process.env.GOOGLE_APPLICATION_CREDENTIALS);
  const { emulatorAdapter, EMULATOR_PROJECT }=await importFile('super_admin/emulator.mjs');
  const { seedStores }=await importFile('super_admin/demo.mjs');
  assert.equal(EMULATOR_PROJECT,project);
  const adapter=await emulatorAdapter();
  const db=adapter.backend.db, auth=adapter.app.auth();
  try {
    for(const [store,snapshot] of Object.entries(seedStores())) {
      assert.ok(['bay-hai','hai-soc'].includes(store));
      assert.equal((await db.doc(`stores/${store}/meta/state`).get()).exists,false,'Use fresh emulator only.');
      // Never clear or overwrite existing records; batch.create refuses collisions.
    }
    for(const uid of [...uids.split(','),'unified-test-other','unified-test-new','sample-owner-bay-hai','sample-owner-hai-soc']) {
      try {await auth.getUser(uid); throw Error('Test account already exists; stop.');}
      catch(e){if(e.code!=='auth/user-not-found')throw e;}
    }
    const batch=db.batch();
    for(const [store,snapshot] of Object.entries(seedStores())) {
      batch.create(db.doc(`stores/${store}/meta/state`),snapshot.meta);
      for(const [coll,rows] of Object.entries(snapshot.data)) if(Array.isArray(rows))
        for(const value of rows) batch.create(db.doc(`stores/${store}/${coll}/${value.id}`),{value,revision:1});
    }
    for (const store of ['bay-hai','hai-soc']) {
      const prefix=store==='bay-hai'?'users':`stores/${store}/members`;
      batch.create(db.doc(`${prefix}/sample-owner-${store}`),{displayName:'Chủ cửa hàng mẫu',role:'owner',active:true,mustChangePassword:false});
      batch.create(db.doc(`${prefix}/unified-test-other`),{displayName:'Nhân viên mẫu',role:'sales',active:true,mustChangePassword:false});
    }
    await batch.commit();
    for(const uid of [...uids.split(','),'unified-test-other','unified-test-new','sample-owner-bay-hai','sample-owner-hai-soc']) await auth.createUser({uid,email:uid+'@example.test',password});
  } finally { await db.terminate(); await adapter.app.delete(); }
  await importFile('integration/local-server.mjs');
  console.log('PREVIEW_LOGIN: unified-test-a@example.test / '+password+' (TEST ONLY)');
  console.log('Open http://127.0.0.1:8808/ after UNIFIED ISOLATED UI appears. Ctrl+C stops the local preview.');
}
async function main() {
  if(process.argv[2]==='--inside-emulator')return inside();
  if(process.argv.length!==2)throw Error('No command arguments needed.');
  for(const p of ['integration/BUILD_DOMAIN.mjs','integration/local-server.mjs','integration/firebase.epoch-link.json','integration/firestore.epoch.rules','super_admin/emulator.mjs'])
    assert.ok(existsSync(file(p)),'Missing candidate: '+p);
  const {RELEASE_READY}=await importFile('super_admin/release-policy.mjs');
  assert.equal(RELEASE_READY,false);
  const config=JSON.parse(readFileSync(file('integration/firebase.epoch-link.json'),'utf8'));
  assert.deepEqual(config.emulators.firestore,{host:'127.0.0.1',port:8080});
  assert.deepEqual(config.emulators.auth,{host:'127.0.0.1',port:9099});
  assert.equal(config.firestore.rules,'firestore.epoch.rules');
  const env={...process.env,VLXD_LOCAL_ADMIN_PORT:'8808'};
  for(const key of ['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','GCLOUD_PROJECT','GOOGLE_CLOUD_PROJECT','GOOGLE_APPLICATION_CREDENTIALS','FIREBASE_CONFIG','SUPER_ADMIN_HOSTED','SUPER_ADMIN_PUBLIC_ORIGIN','VLXD_IAM_SECRET','VLXD_ACCESS_VERIFIERS','IAM_READ_ONLY']) delete env[key];
  const java=env.JAVA_HOME, dart=env.SUPER_ADMIN_DART;
  assert.ok(java && existsSync(join(java,'bin/java.exe')),'JDK 21 missing');
  assert.ok(existsSync(dart),'Dart SDK missing');
  env.JAVA_HOME=java; env.Path=join(java,'bin')+';'+(env.Path??env.PATH??'');
  env.SUPER_ADMIN_PROJECT_ROOT=root;env.SUPER_ADMIN_DART=dart;env.SUPER_ADMIN_UIDS=uids;env.GCLOUD_PROJECT=project;
  const cli=env.VLXD_FIREBASE_CLI;
  assert.ok(existsSync(cli),'Firebase CLI missing');
  checkedRun([file('integration/BUILD_DOMAIN.mjs'),root],env);
  checkedRun([cli,'emulators:exec','--only','firestore,auth','--project',project,'--config',file('integration/firebase.epoch-link.json'),'node tools/admin-preview.mjs --inside-emulator'],env);
}
main().catch(e=>{console.error('STOP (local preview only): '+e.message);process.exitCode=1;});
