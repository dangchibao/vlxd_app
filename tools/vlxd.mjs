import {readFile,writeFile,mkdir,readdir,lstat} from 'node:fs/promises';
import {existsSync} from 'node:fs';
import {resolve,join,dirname} from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawn} from 'node:child_process';
import net from 'node:net';
import {homedir} from 'node:os';
export const DEMO_PROJECT='demo-vlxd-superadmin';
export function isolatedEnv(input,root,dart,java){
 const names=['SystemRoot','WINDIR','ComSpec','OS','APPDATA','LOCALAPPDATA','USERPROFILE','HOME','TEMP','TMP','PATHEXT','PROCESSOR_ARCHITECTURE','NUMBER_OF_PROCESSORS','LANG','ProgramFiles','ProgramFiles(x86)','ProgramW6432'];
 const env=Object.fromEntries(names.filter(n=>input[n]).map(n=>[n,input[n]]));
 env[process.platform==='win32'?'Path':'PATH']=[dirname(process.execPath),join(java,'bin'),input.Path??input.PATH??''].join(process.platform==='win32'?';':':');
 return {...env,JAVA_HOME:java,SUPER_ADMIN_DART:dart,SUPER_ADMIN_PROJECT_ROOT:root,CI:'true',NO_UPDATE_NOTIFIER:'1',FIREBASE_CLI_DISABLE_UPDATE_CHECK:'1',WRANGLER_SEND_METRICS:'false',FLUTTER_SUPPRESS_ANALYTICS:'true'};
}
export async function requireEmulatorCache(cli,cache=join(homedir(),'.cache/firebase/emulators')){
 const metadata=JSON.parse(await readFile(resolve(dirname(cli),'../emulator/downloadableEmulatorInfo.json'),'utf8')).firestore;
 if(!/^cloud-firestore-emulator-v[\d.]+\.jar$/.test(metadata?.downloadPathRelativeToCacheDir??''))throw Error('Không nhận ra phiên bản Emulator; không tự tải.');
 const file=join(cache,metadata.downloadPathRelativeToCacheDir);
 if(!existsSync(file)||(await lstat(file)).size!==metadata.expectedSize)throw Error('Thiếu cache Emulator đúng phiên bản: '+file+'. Dừng, không tự tải.');
 return cache;
}
async function portFree(port){await new Promise((ok,no)=>{const s=net.createServer();s.once('error',()=>no(Error(`Cổng thử ${port} đang bận; giữ nguyên tiến trình hiện có, dừng bản thử cũ rồi chạy lại.`)));s.listen(port,'127.0.0.1',()=>s.close(ok));});}
function emulatorStep(id, cwd, cli, config, project, command, extra = {}) {
  if (!/^demo-vlxd-[a-z-]+$/.test(project) || /[\r\n;&|`$<>]/.test(command ?? '')) {
    throw Error('Chỉ dùng lệnh kiểm thử cố định và project demo.');
  }
  const args = [cli, command ? 'emulators:exec' : 'emulators:start', '--only', 'firestore,auth', '--project', project, '--config', config];
  if (command) args.push(command);
  return {id,cwd,bin:process.execPath,args,env:{...extra,GCLOUD_PROJECT:project},config,longRunning:!command};
}
export async function stepsFor(candidate,root,dart,cli,flutterRoot){
 const step=(id,args,cwd=candidate)=>({id,bin:process.execPath,args,cwd,env:{}});
 const tests=async(dir,exclude=[]) => (await readdir(join(candidate,dir))).filter(n=>n.endsWith('.test.mjs')&&!exclude.includes(n)).sort().map(n=>dir+'/'+n);
 const result=[step('compile-domain',['integration/BUILD_DOMAIN.mjs',root]),step('domain-api',['--test','--test-concurrency=1',...await tests('super_admin/test')]),
  step('integration-unit',['--test','--test-concurrency=1',...await tests('integration',['emulator.test.mjs','auth-lifecycle-emulator.test.mjs','final-epoch-rules.test.mjs'])]),
  step('online-bundle-check',['online/BUILD.mjs','--verify']),step('online-unit',['--test','--test-concurrency=1',...await tests('online',['live-emulator.test.mjs'])]),step('cloud-worker-unit',['--test',...await tests('cloud')]),
  emulatorStep('sdk-emulator',candidate,cli,join(root,'firebase.emulator.json'),DEMO_PROJECT,'node --test super_admin/test/emulator.test.mjs',{SUPER_ADMIN_EMULATOR_TEST:'1'}),
  emulatorStep('backend-emulator',candidate,cli,'integration/firebase.epoch-link.json',DEMO_PROJECT,'node --test integration/emulator.test.mjs',{VLXD_UNIFIED_TEST:'1'}),
  emulatorStep('auth-emulator',candidate,cli,'integration/firebase.epoch-link.json',DEMO_PROJECT,'node --test integration/auth-lifecycle-emulator.test.mjs',{VLXD_UNIFIED_TEST:'1'}),
  emulatorStep('epoch-emulator',candidate,cli,'integration/firebase.epoch-link.json',DEMO_PROJECT,'node --test integration/final-epoch-rules.test.mjs'),
  emulatorStep('online-emulator',candidate,cli,'online/firebase.release-test.json','demo-vlxd-catalog-release','node --test online/live-emulator.test.mjs'),
  emulatorStep('migration-rules',candidate,cli,'migration/rules/firebase.epoch.json','demo-vlxd-epoch','node --test migration/rules/epoch-rules.test.mjs')];
 const flutter=(id,args)=>({id,bin:dart,args:['--packages='+join(flutterRoot,'packages/flutter_tools/.dart_tool/package_config.json'),join(flutterRoot,'bin/cache/flutter_tools.snapshot'),...args],cwd:root,env:{}});
 result.push(emulatorStep('app-rules',root,cli,'firebase.emulator.json','demo-vlxd-tests','node --test --test-concurrency=1 tools/security-tests/rules.test.mjs tools/vlxd_backup_safe/backup.test.cjs'));
 result.push(flutter('flutter-regression',['test','--no-pub']),flutter('flutter-analyze',['analyze','--no-pub']));return result;
}
async function runStep(step,env,folder){
 if(step.config){const c=JSON.parse(await readFile(resolve(step.cwd,step.config),'utf8'));for(const s of Object.values(c.emulators))if(s&&typeof s==='object'&&Number.isInteger(s.port)){if(s.host!=='127.0.0.1')throw Error('Emulator phải loopback.');await portFree(s.port);}}
 const started=Date.now();let lines='';
 const code=await new Promise((ok,no)=>{
  const child=spawn(step.bin,step.args,{cwd:step.cwd,env:{...env,...step.env},windowsHide:true,stdio:['ignore','pipe','pipe']});
  const timer=setTimeout(()=>{child.kill();no(Error('Quá thời gian: '+step.id));},step.longRunning?2147483647:1200000);
  const output=value=>{process.stdout.write(value);lines=(lines+value).slice(-2*1024*1024);};
  child.stdout.setEncoding('utf8');child.stderr.setEncoding('utf8');child.stdout.on('data',output);child.stderr.on('data',output);
  child.once('error',error=>{clearTimeout(timer);no(Error('Không chạy được '+step.id+': '+error.code));});child.once('close',value=>{clearTimeout(timer);ok(value);});
 });
 await writeFile(join(folder,step.id+'.log'),lines);
 const counts={};for(const name of ['tests','pass','fail','skipped'])counts[name]=[...lines.matchAll(new RegExp('(?:ℹ |# )'+name+' (\\d+)','g'))].at(-1)?.[1]??null;
 return {id:step.id,status:code===0?'PASS':'FAIL',exitCode:code,durationMs:Date.now()-started,counts,log:step.id+'.log'};
}

const root = fileURLToPath(new URL('../', import.meta.url));
const admin = join(root, 'super_admin');
const output = join(root, '.qa', 'checks');
const flutter = process.env.VLXD_FLUTTER_ROOT ?? 'D:/development/flutter';
const dart = join(flutter, 'bin/cache/dart-sdk/bin', process.platform === 'win32' ? 'dart.exe' : 'dart');
const java = process.env.JAVA_HOME ?? 'D:/jdk21';
const cli = process.env.VLXD_FIREBASE_CLI ?? join(process.env.APPDATA ?? '', 'npm/node_modules/firebase-tools/lib/bin/firebase.js');
const webRoot = 'build/cleanup-web';
const webBuild = ['build','web','--release','--no-pub','--no-web-resources-cdn','--pwa-strategy=none',
  '--output='+webRoot,'--dart-define=DEMO_MODE=true','--dart-define=DEMO_STORAGE_KEY=vlxd.uiux.cleanup',
  '--dart-define=VLXD_PARTIAL_RETURN_REVIEWED=true'];

async function main([mode, ...args]) {
  const policy = await import('../super_admin/super_admin/release-policy.mjs');
  if (policy.RELEASE_READY) throw Error('Local tools require the review release lock.');
  await mkdir(output, {recursive:true});
  const env = isolatedEnv(process.env,root,dart,java);
  env.VLXD_FIREBASE_CLI = cli;
  const node = (id, commands, extra = {}, longRunning = false) => ({id,bin:process.execPath,args:commands,cwd:root,env:extra,longRunning});
  const app = (id, commands) => ({
    id,bin:dart,cwd:root,env:{},args:['--packages='+join(flutter,'packages/flutter_tools/.dart_tool/package_config.json'),
      join(flutter,'bin/cache/flutter_tools.snapshot'),...commands],
  });
  if (!['backup','verify-backup','test-emulator'].includes(mode) && args.length) throw Error('Unexpected arguments.');
  let steps;
  switch (mode) {
    case 'preview-web':
      steps=[node(mode,['tools/uiux-browser.mjs','--serve'],{VLXD_QA_WEB_ROOT:webRoot,VLXD_QA_PORT:'7368'},true)];
      break;
    case 'build-web': steps=[app(mode,webBuild)]; break;
    case 'build-windows':
      steps=[app(mode,['build','windows','--release','--no-pub','--dart-define=DEMO_MODE=true','--dart-define=DEMO_STORAGE_KEY=vlxd.cleanup.windows'])];
      break;
    case 'test-app': steps=[app('flutter-analyze',['analyze','--no-pub']),app('flutter-regression',['test','--no-pub'])]; break;
    case 'preview-admin':
    case 'emulator':
    case 'test-admin':
    case 'test-emulator':
    case 'verify': {
      env.FIREBASE_EMULATORS_PATH=await requireEmulatorCache(cli);
      if (mode==='preview-admin') {
        await portFree(8808);
        steps=[node(mode,['tools/admin-preview.mjs'],{},true)];
      } else if (mode==='emulator') {
        steps=[emulatorStep(mode,root,cli,'firebase.emulator.json','demo-vlxd-tests')];
      } else {
        steps=(await stepsFor(admin,root,dart,cli,flutter)).filter(step=>{
          if (mode==='test-emulator') return step.id==='compile-domain'||Boolean(step.config);
          if (mode==='test-admin') return !step.id.startsWith('flutter-')&&step.id!=='app-rules';
          return true;
        });
        if (mode==='test-emulator' && args.length) {
          if (args.some(id=>!steps.some(step=>step.config && step.id===id))) throw Error('Unknown emulator step.');
          steps=steps.filter(step=>step.id==='compile-domain'||args.includes(step.id));
        }
      }
      break;
    }
    case 'backup': {
      const [store, destination] = args;
      const host=process.env.FIRESTORE_EMULATOR_HOST;
      if(args.length!==2||!['bay-hai','hai-soc'].includes(store)||!destination||!/^127[.]0[.]0[.]1:[0-9]+$/.test(host??'')) throw Error('Start the demo emulator. Set FIRESTORE_EMULATOR_HOST and supply store plus absolute output path.');
      steps=[node(mode,['tools/vlxd_backup_safe/vlxd-backup.cjs','backup','--project',DEMO_PROJECT,'--store',store,'--out',destination],{FIRESTORE_EMULATOR_HOST:host})];
      break;
    }
    case 'verify-backup':
      if(args.length!==1) throw Error('Supply the backup file path.');
      steps=[node(mode,['tools/vlxd_backup_safe/vlxd-backup.cjs','verify','--file',args[0]])];
      break;
    default: throw Error('Modes: preview-web, preview-admin, test-app, test-admin, test-emulator, emulator, build-web, build-windows, backup, verify-backup, verify.');
  }
  for (const step of steps) {
    console.log('VLXD '+step.id);
    const result=await runStep(step,env,output);
    if (result.exitCode!==0) throw Error('Step failed: '+step.id);
  }
}
main(process.argv.slice(2)).catch(error=>{console.error(error.message);process.exitCode=1;});
