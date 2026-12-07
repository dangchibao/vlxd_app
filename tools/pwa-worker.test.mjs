import assert from 'node:assert/strict';
import {createHash, webcrypto} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const origin = 'https://sample.invalid/';
const cacheOf = version => 'vlxd-offline-' + origin + '-' + version;
const source = readFileSync(new URL('../web/offline-sw.js', import.meta.url), 'utf8');
const sha = text => createHash('sha256').update(text).digest('hex').toUpperCase();
const files = ['index.html', 'main.dart.js'];
const release = version => Object.fromEntries(files.map(f => [f, `${f}@${version}`]));

/** One browser: its cache storage, open pages and the hosting server. */
function browser() {
  const storage = new Map();
  const pages = new Set();
  const server = {files: {}, offline: false, fetched: []};
  const caches = {
    keys: async () => [...storage.keys()],
    delete: async name => storage.delete(name),
    open: async name => {
      if (!storage.has(name)) storage.set(name, new Map());
      const entries = storage.get(name);
      return {
        put: async (url, response) => { entries.set(url, await response.text()); },
        match: async url => entries.has(url) ? new Response(entries.get(url)) : undefined,
      };
    },
  };
  const fetch = async request => {
    if (server.offline) throw Error('offline');
    const path = request.url.startsWith(origin) ? request.url.slice(origin.length) : request.url;
    server.fetched.push(path);
    const body = path.startsWith('https:') ? 'firebase module' : server.files[path];
    return new Response(body ?? '', {status: body === undefined ? 404 : 200});
  };

  /** A service worker process for one release. */
  function worker(version, published = release(version), {demoOnly = true} = {}) {
    const events = new Map();
    let skipped = 0;
    const self = {
      registration: {scope: origin},
      vlxdOfflineManifest: {
        version,
        files,
        hashes: Object.fromEntries(files.map(f => [f, sha(published[f])])),
        demoOnly,
      },
      addEventListener: (name, listener) => events.set(name, listener),
      clients: {claim: async () => {}, matchAll: async () => [...pages].map(id => ({id}))},
      skipWaiting: async () => { skipped++; },
    };
    vm.runInNewContext(source, {
      self, caches, fetch, URL, Request, Response, Uint8Array,
      crypto: webcrypto, importScripts() {},
    });
    const dispatch = (name, properties = {}) => {
      const waits = [];
      let response;
      events.get(name)({
        ...properties,
        waitUntil: p => waits.push(p),
        respondWith: p => { response = p; },
      });
      return {response, done: Promise.all(waits)};
    };
    const get = (path, {clientId = '', mode = 'same-origin', method = 'GET'} = {}) =>
      dispatch('fetch', {
        clientId,
        request: {url: path.startsWith('https:') ? path : origin + path, method, mode},
      });
    return {
      dispatch, get,
      text: async (path, options) => (await get(path, options).response).text(),
      install: () => dispatch('install').done,
      activate: () => dispatch('activate').done,
      async deploy() {
        server.files = published;
        await this.install();
        await this.activate();
        return this;
      },
      skipped: () => skipped,
    };
  }
  return {storage, pages, server, worker};
}

test('takes over only after the whole release is stored', async () => {
  const b = browser();
  const v1 = b.worker('1');
  b.server.files = release('1');
  await v1.install();
  assert.equal(v1.skipped(), 1);
  assert.equal(b.storage.get(cacheOf('1')).size, 2);
});

test('an update downloads only the files that changed', async () => {
  const b = browser();
  await b.worker('1').deploy();
  b.server.fetched = [];
  const published = {...release('1'), 'main.dart.js': 'main.dart.js@2'};
  const v2 = await b.worker('2', published).deploy();

  assert.deepEqual(b.server.fetched, ['main.dart.js']);
  assert.equal(await v2.text('main.dart.js'), 'main.dart.js@2');
  assert.equal(await v2.text('index.html'), 'index.html@1');
});

test('a stored copy that does not match is downloaded again', async () => {
  const b = browser();
  await b.worker('1').deploy();
  b.storage.get(cacheOf('1')).set(origin + 'index.html', 'damaged');
  b.server.fetched = [];
  const v2 = await b.worker('2', release('1')).deploy();

  assert.deepEqual(b.server.fetched, ['index.html']);
  assert.equal(await v2.text('index.html'), 'index.html@1');
});

test('Firebase modules are not downloaded again', async () => {
  const b = browser();
  await b.worker('1', release('1'), {demoOnly: false}).deploy();
  assert.equal(b.server.fetched.filter(p => p.startsWith('https:')).length, 3);
  b.server.fetched = [];
  await b.worker('2', release('2'), {demoOnly: false}).deploy();

  assert.deepEqual(b.server.fetched.sort(), ['index.html', 'main.dart.js']);
  assert.equal(b.storage.get(cacheOf('2')).size, 5);
});

test('a deployment during the download keeps the old release intact', async () => {
  const b = browser();
  await b.worker('1').deploy();
  const v2 = b.worker('2');
  b.server.files = {...release('2'), 'main.dart.js': 'main.dart.js@3'};
  await assert.rejects(v2.install(), /không khớp/);
  assert.equal(v2.skipped(), 0);
  assert.equal(b.storage.has(cacheOf('2')), false);
  assert.equal(b.storage.get(cacheOf('1')).size, 2);
});

test('losing the network during an update keeps the old release', async () => {
  const b = browser();
  await b.worker('1').deploy();
  b.server.offline = true;
  const v2 = b.worker('2');
  await assert.rejects(v2.install(), /offline/);
  assert.equal(v2.skipped(), 0);
  assert.deepEqual([...b.storage.keys()].filter(n => n.startsWith('vlxd-offline-')), [cacheOf('1')]);
});

test('an open page keeps its files; F5 or reopening gets the new release', async () => {
  const b = browser();
  await b.worker('1').deploy();
  b.pages.add('tab-1');
  const v2 = await b.worker('2').deploy();

  assert.equal(await v2.text('main.dart.js', {clientId: 'tab-1'}), 'main.dart.js@1');
  assert.equal(await v2.text('?page=1', {mode: 'navigate'}), 'index.html@2');
  b.pages.add('tab-2');
  assert.equal(await v2.text('main.dart.js', {clientId: 'tab-2'}), 'main.dart.js@2');

  // The browser may stop and restart the worker at any time.
  const restarted = b.worker('2');
  assert.equal(await restarted.text('main.dart.js', {clientId: 'tab-1'}), 'main.dart.js@1');
});

test('a request sent while the new worker activates stays on the old release', async () => {
  const b = browser();
  await b.worker('1').deploy();
  b.pages.add('tab-1');
  const v2 = b.worker('2');
  b.server.files = release('2');
  await v2.install();
  const activating = v2.activate();
  assert.equal(await v2.text('main.dart.js', {clientId: 'tab-1'}), 'main.dart.js@1');
  await activating;
});

test('the old release is removed once no page needs it', async () => {
  const b = browser();
  await b.worker('1').deploy();
  b.pages.add('tab-1');
  const v2 = await b.worker('2').deploy();
  assert.ok(b.storage.has(cacheOf('1')));

  b.pages.delete('tab-1');
  const open = v2.get('', {mode: 'navigate'});
  await open.response;
  await open.done;
  assert.equal(b.storage.has(cacheOf('1')), false);
  assert.ok(b.storage.has(cacheOf('2')));
});

test('upgrades from the previous worker, which kept no page record', async () => {
  const b = browser();
  // What the 1.0.20 worker left behind: one cache and nothing else.
  b.storage.set('other-app', new Map());
  b.storage.set(cacheOf('legacy'), new Map(files.map(f => [origin + f, `${f}@legacy`])));
  b.pages.add('old-pwa');

  const v2 = await b.worker('2').deploy();
  assert.equal(await v2.text('main.dart.js', {clientId: 'old-pwa'}), 'main.dart.js@legacy');
  assert.equal(await v2.text('', {mode: 'navigate'}), 'index.html@2');
  assert.ok(b.storage.has('other-app'));
});

test('does not delete the cache of a release that is still downloading', async () => {
  const b = browser();
  await b.worker('1').deploy();
  const v2 = await b.worker('2').deploy();
  b.storage.set(cacheOf('3'), new Map());
  await v2.get('', {mode: 'navigate'}).done;
  assert.ok(b.storage.has(cacheOf('3')));
  assert.equal(b.storage.has(cacheOf('1')), false);
});

test('works offline; API, POST and foreign requests stay on the network', async () => {
  const b = browser();
  const v1 = await b.worker('1').deploy();
  b.server.offline = true;
  assert.equal(await v1.text('?screen=1', {mode: 'navigate'}), 'index.html@1');
  assert.equal(await v1.text('main.dart.js'), 'main.dart.js@1');
  assert.equal(v1.get('api/orders').response, undefined);
  assert.equal(v1.get('index.html', {method: 'POST'}).response, undefined);
  assert.equal(v1.get('https://firestore.googleapis.com/orders').response, undefined);
});

test('tells a page which release the next load will get', () => {
  let answer;
  browser().worker('7').dispatch('message', {
    data: 'vlxd-build',
    ports: [{postMessage: value => { answer = value; }}],
  });
  assert.equal(answer, '7');
});
