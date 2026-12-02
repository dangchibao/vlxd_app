// Optional local smoke check. No credential output, no business reads, no writes.
import {readFile,stat,realpath} from 'node:fs/promises';
import {resolve,relative,isAbsolute} from 'node:path';
import {createLiveReader} from './integration/live-read.mjs';
try{
 if(process.argv.length!==3)throw new Error('KEY_PATH_REQUIRED');
 if(process.env.FIRESTORE_EMULATOR_HOST||process.env.FIREBASE_AUTH_EMULATOR_HOST)throw new Error('EMULATOR_ENV');
 const file=await realpath(resolve(process.argv[2]));
 const root=await realpath(process.cwd());
 const rel=relative(root,file);
 if(!rel||(!rel.startsWith('..')&&!isAbsolute(rel)))throw new Error('KEY_INSIDE_PROJECT');
 const info=await stat(file);if(!info.isFile()||info.size>32768)throw new Error('KEY_FILE_INVALID');
 const reader=createLiveReader(await readFile(file,'utf8'));
 for(const store of ['bay-hai','hai-soc']){const meta=await reader.meta(store);if(!meta.exists)throw new Error('MISSING_STORE_META');console.log(`${store}: IAM_READ_OK`);}
 console.log('VLXD_IAM_READ_OK - only two metadata documents read, no data modified.');
}catch(e){const safe=new Set(['KEY_PATH_REQUIRED','EMULATOR_ENV','KEY_INSIDE_PROJECT','KEY_FILE_INVALID','MISSING_STORE_META','ENOENT','EACCES','CREDENTIAL','LIVE_READ_FAILED','BAD_META','BAD_DOCUMENT']);const code=safe.has(e?.code)?e.code:safe.has(e?.message)?e.message:'CREDENTIAL_OR_NETWORK_FAILED';console.error('STOP: '+code);process.exitCode=1;}
