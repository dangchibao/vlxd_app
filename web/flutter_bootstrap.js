{{flutter_js}}
{{flutter_build_config}}

function watchUpdates(registration) {
  const serviceWorker = navigator.serviceWorker;
  const notify = () => {
    if (!serviceWorker.controller || document.getElementById('vlxd-update')) return;
    const banner = document.createElement('aside');
    banner.id = 'vlxd-update';
    banner.setAttribute('role', 'status');
    banner.textContent = 'Có bản mới. Hãy lưu công việc, đóng các tab VLXD rồi mở lại.';
    banner.style.cssText = 'position:fixed;bottom:1rem;right:1rem;left:1rem;z-index:10000;margin:auto;max-width:32rem;padding:.75rem 1rem;background:#eaf3ff;color:#17395e;border:1px solid #91b9e5;border-radius:.5rem;font:16px system-ui;display:flex;align-items:center;gap:.75rem';
    const dismiss = document.createElement('button');
    dismiss.textContent = 'Đóng';
    dismiss.onclick = () => banner.remove();
    banner.append(dismiss);
    document.body.append(banner);
  };
  if (registration.waiting) notify();
  registration.addEventListener('updatefound', () => {
    const worker = registration.installing;
    worker?.addEventListener('statechange', () => {
      if (worker.state === 'installed') notify();
    });
  });
  window.addEventListener('focus', () => registration.update().catch(() => {}));
}

async function start() {
  if ('serviceWorker' in navigator) {
    try {
      const registration = navigator.serviceWorker.register('offline-sw.js', {
        updateViaCache: 'none',
      }).then(async registration => {
        watchUpdates(registration);
        return navigator.serviceWorker.ready;
      });
      await Promise.race([registration, new Promise(resolve => setTimeout(resolve, 6000))]);
    } catch (error) {
      console.warn('Không thể chuẩn bị bộ nhớ Web ngoại tuyến.', error);
    }
  }
  await _flutter.loader.load();
}

start();
