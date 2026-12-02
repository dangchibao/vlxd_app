import {readFileSync,writeFileSync,mkdirSync,mkdtempSync,rmSync} from 'node:fs';
import {dirname,join,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';
const here=dirname(fileURLToPath(import.meta.url)),root=resolve(process.argv[2]??join(here,'../..'));
const dart=process.env.SUPER_ADMIN_DART??(process.platform==='win32'?'D:/development/flutter/bin/cache/dart-sdk/bin/dart.exe':'dart');
const dest=join(here,'generated');mkdirSync(dest,{recursive:true});
let s=readFileSync(join(here,'../super_admin/domain_bridge.dart'),'utf8').replace(/\r\n/g,'\n');
const once=(a,b)=>{assert.equal(s.split(a).length,2,'Unexpected bridge source: '+a.slice(0,60));s=s.replace(a,b);};
once("import 'dart:io';","import 'dart:js_interop';\nimport 'dart:js_interop_unsafe';");
once('Future<void> main() async {','String calculateForWeb(String inputJson) {');
once('jsonDecode(await stdin.transform(utf8.decoder).join())','jsonDecode(inputJson)');
once('    stdout.write(\n      jsonEncode({','    return jsonEncode({');
once("      }),\n    );\n  } catch (error) {\n    stdout.write(jsonEncode({'ok': false, 'message': '$error'}));\n    exitCode = 1;","      });\n  } catch (error) {\n    return jsonEncode({'ok': false, 'message': '$error'});");
s+="\nvoid main() {\n  globalContext.setProperty('vlxdDomainCommand'.toJS, ((JSString input) => calculateForWeb(input.toDart).toJS).toJS);\n}\n";
const temporary=mkdtempSync(join(root,'.vlxd_unified_compile_'));try{const input=join(temporary,'domain_web.dart'),output=join(dest,'domain_web.js');writeFileSync(input,s);
const p=spawnSync(dart,['compile','js','-O2','-o',output,input],{cwd:root,stdio:'inherit',windowsHide:true});if(p.error||p.status!==0)throw Error('Domain compile failed.');}finally{rmSync(temporary,{recursive:true,force:true});}
console.log('UNIFIED_DOMAIN_COMPILED');
