// No business data or tokens are persisted. The service worker handles only offline navigation fallback.
const install=document.getElementById('install-app'),net=document.getElementById('network-state');let pending=null;
function network(){net.hidden=navigator.onLine;net.textContent='Mất kết nối mạng. Cần kết nối lại để đọc hoặc lưu dữ liệu.';}
window.addEventListener('online',network);window.addEventListener('offline',network);network();
window.addEventListener('beforeinstallprompt',event=>{event.preventDefault();pending=event;install.hidden=false;});
window.addEventListener('appinstalled',()=>{pending=null;install.hidden=true;});
install.addEventListener('click',async()=>{if(pending){const p=pending;pending=null;await p.prompt();install.hidden=true;}});
if('serviceWorker' in navigator&&(location.protocol==='https:'||location.hostname==='127.0.0.1'))navigator.serviceWorker.register('/sw.js',{updateViaCache:'none'}).catch(()=>{});
// Files are served with no-store, so a reload always gets the latest release. This only tells a tab or
// installed app that stayed open. It never reloads by itself.
const releaseFiles=['/app.js','/admin-ui.js','/business-ui.js','/form-ui.js','/friendly-ui.js','/workflow-ui.js','/quote-files.js','/unit-edit.js','/style.css','/pwa.js'];
let loaded='',postponed='',looked=0,notice=null;
async function release(){const parts=await Promise.all(releaseFiles.map(async path=>{const r=await fetch(path,{cache:'no-store'});if(!r.ok)throw Error(path);return r.text();}));return parts.join('\0');}
function choice(label,action){const b=document.createElement('button');b.type='button';b.textContent=label;b.addEventListener('click',action);return b;}
function dismiss(){notice?.remove();notice=null;}
function offer(latest){dismiss();notice=document.createElement('div');notice.className='banner';notice.setAttribute('role','status');const text=document.createElement('span');text.textContent='Có phiên bản mới ';
 notice.append(text,choice('Cập nhật ngay',()=>{if(confirm('Nội dung đang nhập chưa lưu sẽ mất và có thể phải đăng nhập lại. Cập nhật ngay?'))location.reload();}),choice('Để sau',()=>{postponed=latest;dismiss();}));net.before(notice);}
async function checkRelease(){if(document.visibilityState==='hidden'||!navigator.onLine||Date.now()-looked<60000)return;looked=Date.now();
 try{const current=await release();if(!loaded)loaded=current;else if(current===loaded)dismiss();else if(current!==postponed)offer(current);}catch{}}
document.addEventListener('visibilitychange',checkRelease);
for(const name of ['focus','online','pageshow'])window.addEventListener(name,checkRelease);
setInterval(checkRelease,30*60*1000);checkRelease();
