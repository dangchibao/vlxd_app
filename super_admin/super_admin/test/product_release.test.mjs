import {test} from 'node:test';
import assert from 'node:assert/strict';
import {once} from 'node:events';
import http from 'node:http';
import {selectionCommands} from '../public/friendly-ui.js';
import {Operations} from '../operations.mjs';
import {LocalState,hash} from '../state.mjs';
import {seedStores,demoAdapter} from '../demo.mjs';
import {createAdminServer,configuredOrigin} from '../server.mjs';
const actor={uid:'test-admin'};
const commands=(ids,mode)=>selectionCommands(ids.map(id=>({id,value:{active:true}})),mode,'Kiểm tra hàng đã chọn');
test('bulk UI generates lifecycle commands without deleting any history; rejects bad selections',()=>{
 const rows=[{id:'p1',value:{active:true}},{id:'p2',value:{active:true}}];
 assert.deepEqual(selectionCommands(rows,'archive','Ngừng bán mẫu').map(c=>c.type),['product.archive','product.archive']);
 assert.deepEqual(selectionCommands(rows,'delete','Xóa hàng mẫu').map(c=>c.type),['product.delete','product.delete']);
 for(const [r,m] of [[rows,'purge'],[[rows[0],rows[0]],'archive'],[[{id:'p',value:{deleted:true}}],'delete'],[[],'archive']])assert.throws(()=>selectionCommands(r,m,'Lý do thử'));
 assert.throws(()=>selectionCommands(rows,'delete','x'));
});
test('mixed lifecycle or duplicate batch and stale selection rejected before running domain',async()=>{
 const b=new LocalState(seedStores()),o=new Operations(b,{calculate:async()=>{throw Error('domain must not run');}}),store='bay-hai';
 const cs=commands(['DEMO-GACH-1','DEMO-GACH-2'],'archive');
 await assert.rejects(o.preview({store,commands:[cs[0],{...cs[1],type:'product.delete'}]},actor),e=>e.code==='COMMAND_BATCH');
 await assert.rejects(o.preview({store,commands:[cs[0],cs[0]]},actor),e=>e.code==='COMMAND_BATCH');
 await assert.rejects(o.preview({store,commands:cs,selectionMeta:{revision:0,generation:'DEMO-ONLY'}},actor),e=>e.code==='STALE_SELECTION');
 assert.equal((await b.list('plans')).length,0);
});
test('real Dart: missing product blocks bulk delete; archive and soft delete preserve history',async()=>{
 const b=new LocalState(seedStores()),o=new Operations(b),store='bay-hai',before=hash(b.state.stores);
  await assert.rejects(o.preview({store,commands:commands(['MISSING-PRODUCT','DEMO-GACH-2'],'delete')},actor),e=>e.code==='DOMAIN_REJECTED');
 assert.equal(hash(b.state.stores),before);
 const p=await o.preview({store,commands:commands(['DEMO-GACH-1','DEMO-GACH-2'],'archive'),selectionMeta:{revision:1,generation:'DEMO-ONLY'}},actor);
 assert.equal(hash(b.state.stores),before);
 await o.apply(p.id,p.digest,actor);
 const after=b.state.stores[store].data;assert(after.products.every(p=>p.active===false));
 assert.deepEqual(after.orders,seedStores()[store].data.orders);assert.equal(after.products[0].lots[0].area,720000);
 assert.deepEqual(b.state.stores['hai-soc'],seedStores()['hai-soc']);
 const stores=seedStores();const p2=stores[store].data.products[1];stores[store].data.products.push({...structuredClone(p2),id:'DEMO-GACH-3',code:'DEMO-GACH-3'});const b2=new LocalState(stores),o2=new Operations(b2);const deletion=await o2.preview({store,commands:commands(['DEMO-GACH-2','DEMO-GACH-3'],'delete')},actor);await o2.apply(deletion.id,deletion.digest,actor);assert.equal(b2.state.stores[store].data.products.length,3);assert(b2.state.stores[store].data.products.slice(1).every(p=>p.deleted===true&&p.active===false));assert.deepEqual(b2.state.stores[store].data.orders,stores[store].data.orders);
});
test('hosted mode accepts only exact HTTPS origin and explicit live read-only adapter',()=>{
 for(const v of ['http://example.com','https://example.com/','https://user@example.com','https://example.com?q=1','https://localhost','https://example.com/path'])assert.throws(()=>configuredOrigin(v));
 assert.equal(configuredOrigin('https://admin.example.com').host,'admin.example.com');
 assert.throws(()=>createAdminServer({adapter:demoAdapter(),demo:true,publicOrigin:'https://admin.example.com'}));
 assert.throws(()=>createAdminServer({adapter:{...demoAdapter(),publicReadOnly:true,project:'vlxd-bay-hai',backend:new LocalState(seedStores())},publicOrigin:'https://admin.example.com'}));
 assert.throws(()=>createAdminServer({adapter:demoAdapter(),publicOrigin:'https://admin.example.com'}));
});
test('hosted HTTP guard rejects mismatched hosts, cross-origin, unauthenticated and writes',async t=>{
 const origin='https://admin.example.com';const adapter={...demoAdapter(),project:'vlxd-bay-hai',publicReadOnly:true,authenticate:async token=>{assert.equal(token,'test');return actor;}};
 const server=createAdminServer({adapter,publicOrigin:origin});server.listen(0,'127.0.0.1');await once(server,'listening');t.after(()=>new Promise(resolve=>server.close(resolve)));
 const req=(path,headers={},method='GET')=>new Promise((resolve,reject)=>{const r=http.request({hostname:'127.0.0.1',port:server.address().port,path,method,headers:{Host:'admin.example.com',...headers}},res=>{let body='';res.on('data',c=>body+=c);res.on('end',()=>resolve({status:res.statusCode,headers:res.headers,body}));});r.on('error',reject);r.end();});
 assert.equal((await req('/',{Host:'evil.example','X-Forwarded-Host':'admin.example.com'})).status,403);
 assert.equal((await req('/api/config',{Origin:'https://evil.example'})).status,403);
 assert.equal((await req('/api/config',{'Sec-Fetch-Site':'cross-site'})).status,403);
 assert.equal((await req('/api/stores/bay-hai/products')).status,401);
 const config=await req('/api/config');assert.equal(JSON.parse(config.body).readOnly,true);assert.equal(config.headers['strict-transport-security'],'max-age=31536000');assert.equal(config.headers['cache-control'],'no-store');
 assert.equal((await req('/api/stores/bay-hai/products',{Authorization:'Bearer test'})).status,200);
 assert.equal((await req('/api/admin/preview',{Authorization:'Bearer test',Origin:origin},'POST')).status,403);
 assert.equal((await req('//evil.example/path')).status,400);
});
