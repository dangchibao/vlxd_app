/* The release build script generates the manifest from actual output files. */
importScripts('offline-manifest.js');

const manifest = self.vlxdOfflineManifest;
const cachePrefix = 'vlxd-offline-' + self.registration.scope + '-';
const cacheName = cachePrefix + manifest.version;
const appUrl = file => new URL(file, self.registration.scope).href;
const appFiles = manifest.files.map(appUrl);
const hashes = new Map(Object.entries(manifest.hashes ?? {})
  .map(([file, hash]) => [appUrl(file), hash]));
const firebaseModules = (manifest.demoOnly ? [] : ['app', 'auth', 'firestore-pipelines']).map(
  name => 'https://www.gstatic.com/firebasejs/13.1.0/firebase-' + name + '.js',
);
const staticFiles = new Set([...appFiles, ...firebaseModules]);

// Which open pages still run an older release, and from which cache.
// Cache storage keeps it across service worker restarts.
const metaName = 'vlxd-meta-' + self.registration.scope;
const stateUrl = appUrl('__vlxd_clients__');
let statePromise;

// Pages already open when this release takes over are recorded here, before
// any request is answered: a browser may send one while "activate" still runs.
function loadState() {
  return statePromise ??= (async () => {
    const saved = await (await caches.open(metaName)).match(stateUrl);
    const state = saved ? await saved.json() : { active: null, pins: {} };
    if (state.active !== cacheName) {
      const older = (await caches.keys())
        .filter(name => name.startsWith(cachePrefix) && name !== cacheName);
      // Workers before this design kept no record: their active cache is the
      // oldest one still present.
      const previous = older.includes(state.active) ? state.active : older[0];
      if (previous) {
        for (const client of await openClients()) state.pins[client.id] ??= previous;
      }
      state.active = cacheName;
      await saveState(state);
    }
    return state;
  })().catch(error => {
    statePromise = undefined;
    throw error;
  });
}

async function saveState(state) {
  await (await caches.open(metaName)).put(stateUrl, new Response(JSON.stringify(state)));
}

const openClients = () =>
  self.clients.matchAll({ includeUncontrolled: true, type: 'all' });

async function sha256(response) {
  const digest = await crypto.subtle.digest('SHA-256', await response.clone().arrayBuffer());
  return [...new Uint8Array(digest)]
    .map(byte => byte.toString(16).padStart(2, '0')).join('').toUpperCase();
}

// An unchanged file is copied from an earlier release instead of downloaded,
// and only when its content matches this release.
async function reuse(cache, earlier, url) {
  const expected = hashes.get(url);
  // A Firebase module address carries its version, so it never changes.
  if (!expected && !firebaseModules.includes(url)) return false;
  for (const old of earlier) {
    const stored = await old.match(url, { ignoreVary: true });
    if (!stored || (expected && await sha256(stored) !== expected)) continue;
    await cache.put(url, stored);
    return true;
  }
  return false;
}

async function download(cache, url) {
  const request = new Request(url, { cache: 'reload', credentials: 'omit' });
  const response = await fetch(request);
  if (!response.ok) throw Error('Không tải được ' + url);
  const expected = hashes.get(url);
  // A deployment in the middle of the download must not mix two releases.
  if (expected && await sha256(response) !== expected) {
    throw Error('Tệp không khớp bản phát hành: ' + url);
  }
  await cache.put(url, response);
}

self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const names = await caches.keys();
    const existed = names.includes(cacheName);
    const cache = await caches.open(cacheName);
    try {
      // Newest first.
      const earlier = await Promise.all(names
        .filter(name => name.startsWith(cachePrefix) && name !== cacheName)
        .reverse().map(name => caches.open(name)));
      await Promise.all([...staticFiles].map(async url => {
        // A copy that cannot be read is simply downloaded.
        if (!await reuse(cache, earlier, url).catch(() => false)) await download(cache, url);
      }));
    } catch (error) {
      if (!existed) await caches.delete(cacheName);
      throw error;
    }
    // Take over once the whole release is stored. Open pages keep their own
    // files (see activate); the next load of the app gets this release.
    await self.skipWaiting();
  })());
});

async function prune(state) {
  const open = new Set((await openClients()).map(client => client.id));
  let changed = false;
  for (const [id, name] of Object.entries(state.pins)) {
    if (!open.has(id) || name === cacheName) {
      delete state.pins[id];
      changed = true;
    }
  }
  const names = await caches.keys();
  const needed = new Set(Object.values(state.pins));
  // Only caches created before this one: a later one belongs to a release
  // that is still downloading.
  await Promise.all(names.slice(0, Math.max(0, names.indexOf(cacheName)))
    .filter(name => name.startsWith(cachePrefix) && !needed.has(name))
    .map(name => caches.delete(name)));
  if (changed) await saveState(state);
}

self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    const state = await loadState();
    await self.clients.claim();
    await prune(state);
  })());
});

self.addEventListener('message', event => {
  if (event.data === 'vlxd-build') event.ports[0]?.postMessage(manifest.version);
});

self.addEventListener('fetch', event => {
  if (event.request.method !== 'GET') return;
  const url = new URL(event.request.url);
  // Authentication, Firestore and other API requests always go to network.
  const navigation = event.request.mode === 'navigate' &&
    url.href.startsWith(self.registration.scope);
  const target = navigation ? appUrl('index.html') : url.href;
  if (!staticFiles.has(target)) return;
  event.respondWith((async () => {
    const state = await loadState();
    const pinned = navigation ? undefined : state.pins[event.clientId];
    if (pinned && event.resultingClientId) {
      // A worker started by an older page reads the same release.
      state.pins[event.resultingClientId] = pinned;
      await saveState(state);
    }
    if (pinned) {
      const old = await (await caches.open(pinned)).match(target, { ignoreVary: true });
      if (old) return old;
    }
    const cache = await caches.open(cacheName);
    return await cache.match(target, { ignoreVary: true }) ?? fetch(event.request);
  })());
  if (navigation) event.waitUntil(loadState().then(prune));
});
