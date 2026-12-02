import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const origin = 'https://sample.invalid/';
const old = 'vlxd-offline-' + origin + '-old';
const current = 'vlxd-offline-' + origin + '-new';
const source = readFileSync(new URL('../web/offline-sw.js', import.meta.url), 'utf8');

function harness({failInstall = false} = {}) {
  const events = new Map();
  const names = new Set([old, 'other-app']);
  const cached = new Map();
  let claimed = 0;
  let skipped = 0;
  const self = {
    registration: {scope: origin},
    vlxdOfflineManifest: {version: 'new', files: ['index.html', 'main.dart.js'], demoOnly: true},
    addEventListener: (event, listener) => events.set(event, listener),
    clients: {claim: async () => { claimed++; }},
    skipWaiting: async () => { skipped++; },
  };
  vm.runInNewContext(source, {
    self, URL, Request, importScripts() {},
    caches: {
      keys: async () => [...names],
      delete: async name => names.delete(name),
      open: async name => {
        names.add(name);
        return {
          addAll: async requests => {
            if (failInstall) throw Error('offline');
            for (const request of requests) cached.set(request.url, 'cached ' + request.url);
          },
          match: async url => cached.get(url),
        };
      },
    },
  });
  const dispatch = (name, properties) => {
    let result;
    events.get(name)({...properties, waitUntil: p => {result = p;}, respondWith: p => {result = p;}});
    return result;
  };
  return {names, cached, dispatch, claimed: () => claimed, skipped: () => skipped};
}

test('install caches complete release and waits for existing tabs', async () => {
  const worker = harness();
  await worker.dispatch('install');
  assert.equal(worker.cached.size, 2);
  assert.equal(worker.skipped(), 0);
  assert.equal(worker.claimed(), 0);
  assert.ok(worker.names.has(old));
  await worker.dispatch('activate');
  assert.equal(worker.claimed(), 1);
  assert.deepEqual([...worker.names].sort(), [current, 'other-app'].sort());
});

test('failed install keeps the previous cache intact', async () => {
  const worker = harness({failInstall: true});
  await assert.rejects(worker.dispatch('install'), /offline/);
  assert.ok(worker.names.has(old));
  assert.equal(worker.skipped(), 0);
});

test('serves offline navigation and bypasses API, POST and foreign requests', async () => {
  const worker = harness();
  await worker.dispatch('install');
  const request = (url, method = 'GET', mode = 'same-origin') => ({request: {url, method, mode}});
  assert.equal(await worker.dispatch('fetch', request(origin + '?screen=1', 'GET', 'navigate')),
    'cached ' + origin + 'index.html');
  assert.equal(worker.dispatch('fetch', request(origin + 'api/orders')), undefined);
  assert.equal(worker.dispatch('fetch', request(origin + 'index.html', 'POST')), undefined);
  assert.equal(worker.dispatch('fetch', request('https://firestore.googleapis.com/orders')), undefined);
});
