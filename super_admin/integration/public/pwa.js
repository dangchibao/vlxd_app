// No business data or tokens are persisted. The service worker handles only offline navigation fallback.
const install=document.getElementById('install-app'),net=document.getElementById('network-state');let pending=null;
function network(){net.hidden=navigator.onLine;net.textContent='Mất kết nối mạng. Cần kết nối lại để đọc hoặc lưu dữ liệu.';}
window.addEventListener('online',network);window.addEventListener('offline',network);network();
window.addEventListener('beforeinstallprompt',event=>{event.preventDefault();pending=event;install.hidden=false;});
window.addEventListener('appinstalled',()=>{pending=null;install.hidden=true;});
install.addEventListener('click',async()=>{if(pending){const p=pending;pending=null;await p.prompt();install.hidden=true;}});
if('serviceWorker' in navigator&&(location.protocol==='https:'||location.hostname==='127.0.0.1'))navigator.serviceWorker.register('/sw.js',{updateViaCache:'none'}).catch(()=>{});
