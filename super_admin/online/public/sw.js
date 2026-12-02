// Network only. No CacheStorage, IndexedDB, tokens, API responses or writes queued offline.
self.addEventListener('install',event=>event.waitUntil(self.skipWaiting()));
self.addEventListener('activate',event=>event.waitUntil(self.clients.claim()));
self.addEventListener('fetch',event=>{const r=event.request;if(r.method!=='GET'||r.mode!=='navigate'||new URL(r.url).origin!==self.location.origin||new URL(r.url).pathname!=='/')return;
 event.respondWith(fetch(r,{cache:'no-store'}).catch(()=>new Response('<!doctype html><html lang="vi"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>VLXD Super Admin</title><h1>Chưa có kết nối mạng</h1><p>Super Admin cần Internet để đọc và lưu dữ liệu. Kết nối lại rồi <a href="/">mở lại ứng dụng</a>.</p></html>',{status:503,headers:{'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store','Content-Security-Policy':"default-src 'none'; frame-ancestors 'none'"}})));
});
