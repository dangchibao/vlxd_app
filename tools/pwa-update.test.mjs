import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const read = path => readFileSync(new URL(path, import.meta.url), 'utf8');
const appUpdate = read('../web/app-update.js');
const adminPwa = read('../super_admin/integration/public/pwa.js');
const quick = {first: 20, check: 2000, download: 2000};
const idle = () => new Promise(resolve => setTimeout(resolve, 80));

/** A page running release "A"; `server` is what hosting publishes now. */
function page({returning = true, session = new Map()} = {}) {
  const net = {server: 'A', offline: false, broken: false};
  const events = new Map();
  const on = (name, listener) => events.set(name, listener);
  let active = 'A';
  let reloads = 0;
  let clock = 1_000_000;
  const controller = {
    postMessage: (_, [port]) => port.postMessage(active),
  };
  const registration = {
    installing: null,
    waiting: null,
    async update() {
      if (net.offline) throw Error('offline');
      if (net.server === active) return;
      const target = net.server;
      let changed;
      const worker = {state: 'installing', addEventListener: (_, f) => { changed = f; }};
      registration.installing = worker;
      setTimeout(() => {
        registration.installing = null;
        worker.state = net.broken ? 'redundant' : 'activated';
        if (!net.broken) {
          active = target;
          events.get('controllerchange')?.();
        }
        changed?.();
      }, 5);
    },
  };
  const serviceWorker = {
    controller: returning ? controller : null,
    ready: Promise.resolve(),
    register: async () => registration,
    getRegistration: async () => registration,
    addEventListener: on,
  };
  const forbidden = new Proxy({}, {get: () => { throw Error('business data was touched'); }});
  const window = {addEventListener: on};
  vm.runInNewContext(appUpdate, {
    window,
    navigator: {serviceWorker, get onLine() { return !net.offline; }},
    document: {visibilityState: 'visible', addEventListener: on},
    location: {reload: () => { reloads++; }},
    sessionStorage: {
      getItem: key => session.get(key) ?? null,
      setItem: (key, value) => session.set(key, value),
    },
    localStorage: forbidden,
    indexedDB: forbidden,
    caches: forbidden,
    fetch: async () => ({json: async () => ({version: '1.0.20+21', id: 'A'})}),
    MessageChannel: class {
      constructor() {
        this.port1 = {};
        this.port2 = {postMessage: data => queueMicrotask(() => this.port1.onmessage({data}))};
      }
    },
    Date: {now: () => clock},
    // Long safety timeouts run 100 times faster.
    setTimeout: (f, ms) => setTimeout(f, ms / 100),
    setInterval: () => 0,
    console,
  });
  const update = window.vlxdUpdate;
  return {
    net, update, session,
    status: () => JSON.parse(update.status()),
    reloads: () => reloads,
    async resume() {
      clock += 10 * 60 * 1000;
      events.get('visibilitychange')();
      await idle();
    },
  };
}

test('opening or F5 takes a published release before the app starts', async () => {
  const p = page();
  p.net.server = 'B';
  assert.equal(await p.update.prepare(quick), true);
  assert.equal(p.reloads(), 1);

  // Should the reload still serve release A, it must not reload again.
  const again = page({session: p.session});
  again.net.server = 'B';
  assert.equal(await again.update.prepare(quick), false);
  assert.equal(again.reloads(), 0);
});

test('starts at once when current, offline or on a first visit', async () => {
  const current = page();
  assert.equal(await current.update.prepare(quick), false);

  const offline = page();
  offline.net.server = 'B';
  offline.net.offline = true;
  assert.equal(await offline.update.prepare(quick), false);

  const first = page({returning: false});
  assert.equal(await first.update.prepare(quick), false);
  assert.equal(current.reloads() + offline.reloads() + first.reloads(), 0);
});

test('a running app is told about a release but never reloaded', async () => {
  const p = page();
  await p.update.prepare(quick);
  const heard = [];
  p.update.listen(json => heard.push(JSON.parse(json)));

  p.net.server = 'B';
  await p.resume();

  assert.equal(heard.at(-1).ready, true);
  assert.deepEqual(p.status(), {ready: true, version: '1.0.20+21', build: 'A', latest: 'B'});
  assert.equal(p.reloads(), 0);
  p.update.apply();
  assert.equal(p.reloads(), 1);
});

test('manual check answers current, offline, failed and ready', async () => {
  const p = page();
  await p.update.prepare(quick);
  assert.equal(await p.update.check(), 'current');
  p.net.offline = true;
  assert.equal(await p.update.check(), 'offline');
  p.net.offline = false;
  p.net.server = 'B';
  p.net.broken = true;
  assert.equal(await p.update.check(), 'failed');
  assert.equal(p.status().ready, false);
  p.net.broken = false;
  assert.equal(await p.update.check(), 'ready');
  assert.equal(p.reloads(), 0);
});

test('Super Admin offers a reload and waits for confirmation', async () => {
  let published = 1;
  let clock = 1_000_000;
  let reloads = 0;
  let confirmed = false;
  const events = new Map();
  const shown = [];
  const element = () => ({
    children: [], listeners: {},
    addEventListener(name, f) { this.listeners[name] = f; },
    setAttribute() {},
    append(...items) { this.children.push(...items); },
    before(item) { shown.push(item); },
    remove() { shown.splice(shown.indexOf(this), 1); },
  });
  const on = (name, listener) => events.set(name, listener);
  const net = element();
  vm.runInNewContext(adminPwa, {
    document: {
      visibilityState: 'visible',
      getElementById: id => id === 'network-state' ? net : element(),
      createElement: element,
      addEventListener: on,
    },
    window: {addEventListener: on},
    navigator: {onLine: true},
    location: {protocol: 'https:', reload: () => { reloads++; }},
    fetch: async path => ({ok: true, text: async () => `${path}@${published}`}),
    confirm: () => confirmed,
    Date: {now: () => clock},
    setInterval: () => 0,
  });
  const resume = async () => {
    clock += 10 * 60 * 1000;
    events.get('focus')();
    await idle();
  };
  const press = label => shown[0].children.find(c => c.textContent === label).listeners.click();

  await idle();
  await resume();
  assert.equal(shown.length, 0);
  published = 2;
  await resume();
  assert.equal(shown.length, 1);
  assert.equal(shown[0].children[0].textContent.trim(), 'Có phiên bản mới');

  press('Cập nhật ngay');
  assert.equal(reloads, 0);
  press('Để sau');
  await resume();
  assert.equal(shown.length, 0);

  published = 3;
  await resume();
  confirmed = true;
  press('Cập nhật ngay');
  assert.equal(reloads, 1);
});
