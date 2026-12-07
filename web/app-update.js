/* Detects a new Web/PWA release. It never reloads a running app on its own:
 * only before the app starts, or when the user chooses "Cập nhật ngay".
 * It does not touch IndexedDB, localStorage, sign-in or the offline queue. */
(() => {
  const sw = navigator.serviceWorker;
  const listeners = new Set();
  const state = { ready: false, version: '', build: '', latest: '' };
  let registration = null;
  let checking = null;
  let lastCheck = 0;

  const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
  const within = (promise, ms) =>
    Promise.race([promise, wait(ms).then(() => { throw Error('timeout'); })]);
  const emit = () => listeners.forEach(listener => listener(JSON.stringify(state)));
  const pending = () => registration?.installing ?? registration?.waiting ?? null;

  // The build.json served to this page belongs to the release it is running.
  async function readPageBuild() {
    if (state.build) return;
    try {
      const info = await (await within(fetch('build.json'), 8000)).json();
      state.version = info.version ?? '';
      state.build = info.id ?? '';
    } catch (_) { /* Development server: no build.json. */ }
  }

  // The release that the next load of the app will get.
  async function activeBuild() {
    const worker = sw.controller;
    if (!worker) {
      const info = await (await within(fetch('build.json', { cache: 'no-store' }), 8000)).json();
      return info.id ?? '';
    }
    return within(new Promise(resolve => {
      const channel = new MessageChannel();
      channel.port1.onmessage = event => resolve(event.data);
      worker.postMessage('vlxd-build', [channel.port2]);
    }), 3000);
  }

  async function refresh() {
    await readPageBuild();
    try {
      const latest = await activeBuild();
      if (!state.build || !latest) return;
      const ready = latest !== state.build;
      if (ready === state.ready && latest === state.latest) return;
      state.ready = ready;
      state.latest = latest;
      emit();
    } catch (_) { /* A worker from before this design does not answer. */ }
  }

  function settled(worker) {
    return new Promise(resolve => {
      const look = () => {
        if (['activated', 'redundant'].includes(worker.state)) resolve();
        // A rolled-back release without skipWaiting stays installed.
        if (worker.state === 'installed') wait(3000).then(resolve);
      };
      worker.addEventListener('statechange', look);
      look();
    });
  }

  // 'ready' | 'current' | 'offline' | 'failed'
  async function runCheck(downloadMs) {
    if (!registration) return 'failed';
    if (navigator.onLine === false) return 'offline';
    lastCheck = Date.now();
    try {
      await within(registration.update(), 15000);
    } catch (_) {
      return 'offline';
    }
    const worker = pending();
    if (worker) {
      try {
        await within(settled(worker), downloadMs);
      } catch (_) {
        return 'failed';
      }
    }
    await refresh();
    if (state.ready) return 'ready';
    return worker?.state === 'redundant' ? 'failed' : 'current';
  }

  function check(downloadMs = 120000) {
    checking ??= runCheck(downloadMs).finally(() => { checking = null; });
    return checking;
  }

  function automatic() {
    if (document.visibilityState === 'hidden' || Date.now() - lastCheck < 60000) return;
    check().catch(() => {});
  }

  // Before the app starts nothing has been typed or sent, so a newer release
  // can be taken at once. Once per release, so it cannot loop.
  async function applyBeforeStart(timeouts) {
    try {
      await within(registration.update(), timeouts.check);
      const worker = pending();
      if (worker) await within(settled(worker), timeouts.download);
      await refresh();
      if (!state.ready || sessionStorage.getItem('vlxd-update-applied') === state.latest) return false;
      sessionStorage.setItem('vlxd-update-applied', state.latest);
      location.reload();
      return true;
    } catch (_) {
      return false; // Slow or no network: start the stored release.
    }
  }

  // Resolves true when the page is reloading and the app must not start.
  async function prepare(timeouts = { first: 6000, check: 4000, download: 20000 }) {
    if (!sw) return false;
    const returning = Boolean(sw.controller);
    try {
      registration = await sw.register('offline-sw.js', { updateViaCache: 'none' });
    } catch (error) {
      console.warn('Không thể chuẩn bị bộ nhớ Web ngoại tuyến.', error);
      registration = await sw.getRegistration() ?? null;
      if (!registration) return false;
    }
    sw.addEventListener('controllerchange', refresh);
    document.addEventListener('visibilitychange', automatic);
    for (const name of ['focus', 'online', 'pageshow']) window.addEventListener(name, automatic);
    setInterval(automatic, 30 * 60 * 1000);
    if (!returning) {
      await Promise.race([sw.ready, wait(timeouts.first)]);
    } else if (navigator.onLine !== false) {
      lastCheck = Date.now();
      if (await applyBeforeStart(timeouts)) return true;
    }
    refresh();
    return false;
  }

  window.vlxdUpdate = {
    prepare,
    check: () => check(),
    apply: () => location.reload(),
    status: () => JSON.stringify(state),
    listen: listener => listeners.add(listener),
  };
})();
