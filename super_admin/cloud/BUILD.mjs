// Bundle review only. Does not invoke wrangler, Firebase deploy, or Flutter build.
import {createRequire} from 'node:module';
import {existsSync,readFileSync,writeFileSync,mkdirSync,mkdtempSync,copyFileSync,rmSync} from 'node:fs';
import {dirname,join,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';
const here=dirname(fileURLToPath(import.meta.url)),candidate=dirname(here),root=resolve(process.argv[2]??join(candidate,'..'));
const require=createRequire(import.meta.url);
function bundler(){
 const paths=[process.env.WRANGLER_PACKAGE,process.env.APPDATA&&join(process.env.APPDATA,'npm/node_modules/wrangler/package.json')].filter(Boolean);
 try{paths.push(require.resolve('wrangler/package.json'));}catch{}
 for(const p of paths)if(existsSync(p)){try{return createRequire(resolve(p))('esbuild');}catch{}}
 for(const p of [join(root,'package.json')]){try{return createRequire(p)('esbuild');}catch{}}
 try{return require('esbuild');}catch{throw Error('Không tìm thấy esbuild đã cài. Chạy chế độ preview hoặc cài esbuild riêng khi cần đóng bundle.');}
}
const esbuild=bundler();
// Build JS from the original VLXD source. Flutter Windows/PWA binaries are not rebuilt.
if(!existsSync(join(root,'pubspec.yaml')))throw Error('Thiếu source VLXD App.');
const compile=spawnSync(process.execPath,[join(candidate,'integration/BUILD_DOMAIN.mjs'),root],{cwd:root,stdio:'inherit',windowsHide:true});
if(compile.error||compile.status!==0)throw Error('Dart domain compile failed.');
const out=mkdtempSync(join(here,'bundle-review-'));
try{
 const ui=['index.html','app.js','admin-ui.js','business-ui.js','form-ui.js','friendly-ui.js','workflow-ui.js','quote-files.js','unit-edit.js','style.css','pwa.js','manifest.webmanifest','sw.js','icon-192.png','icon-512.png','icon-maskable.png'];
 for(const name of ui)copyFileSync(join(candidate,'integration/public',name),join(out,name));
 writeFileSync(join(out,'_routes.json'),JSON.stringify({version:1,include:['/*'],exclude:[]}));
 const result=await esbuild.build({entryPoints:[join(here,'worker.mjs')],outfile:join(out,'_worker.js'),bundle:true,platform:'neutral',format:'esm',target:'es2022',external:['node:*'],metafile:true,plugins:[{name:'no-local-dart-process',setup(build){build.onResolve({filter:/^\.\/bridge\.mjs$/},args=>args.importer===join(candidate,'super_admin','operations.mjs')?{path:'cloud-domain-bridge',namespace:'cloud-stub'}:null);build.onLoad({filter:/.*/,namespace:'cloud-stub'},()=>({contents:"export function domainCommand(){throw new Error('Cloud must use compiled domain, not local Dart process.');}",loader:'js'}));}}]});
 if(Object.keys(result.metafile.inputs).some(p=>p.endsWith('/bridge.mjs')||p.endsWith('\\bridge.mjs')))throw Error('Local process bridge is not permitted in Worker.');
 const built=readFileSync(join(out,'_worker.js'),'utf8');if(/from\s*["']node:child_process["']/.test(built))throw Error('Local process import in bundle.');
 // A manifest outside public assets, so only approved UI files plus _worker.js are served.
 writeFileSync(join(here,'LAST_REVIEW_BUNDLE.txt'),out+'\n');
 console.log('CLOUD_BUNDLE_BUILT - review only; RELEASE_READY=false; no deployment.');console.log(out);
}catch(error){rmSync(out,{recursive:true,force:true});throw error;}
