import { cp, link, mkdtemp, open, readFile, writeFile, realpath, rm, unlink } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { randomUUID } from 'node:crypto';

const project = 'vlxd-staging';
const documentRoot = `projects/${project}/databases/(default)/documents`;
const [action, store, argument, ...extra] = process.argv.slice(2);
const file = ['export', 'verify'].includes(action) ? argument : undefined;
const drill = file ? undefined : argument;
if (!['preview', 'apply', 'reconcile', 'export', 'verify'].includes(action) || !['bay-hai', 'hai-soc', 'both'].includes(store) ||
    (store === 'both' && (!drill || !['preview', 'reconcile'].includes(action))) || (action === 'reconcile' && !drill) ||
    extra.length || Boolean(file) !== ['export', 'verify'].includes(action) || (drill && !/^drill-[a-f0-9]{32}$/.test(drill))) {
  throw new Error('Chế độ, cửa hàng hoặc đường dẫn tệp chưa hợp lệ.');
}
const root = drill ? `${documentRoot}/staging_restore_drills/${drill}` : documentRoot;
const api = `https://firestore.googleapis.com/v1/${documentRoot}`;
const base = `https://firestore.googleapis.com/v1/${root}`;
const candidate = fileURLToPath(new URL('../super_admin/', import.meta.url));
const { DATA_COLLECTIONS, hash, sameMeta, verifyBackup } = await import(pathToFileURL(join(candidate, 'super_admin/state.mjs')).href);
const backupLimit = 16 * 1024 * 1024;
if (action === 'verify') {
  const handle = await open(file, 'r');
  try {
    const info = await handle.stat();
    if (!info.isFile() || info.size > backupLimit) throw new Error('Cần tệp sao lưu JSON tối đa 16 MiB.');
    const bytes = Buffer.alloc(info.size + 1);
    const { bytesRead } = await handle.read({ buffer: bytes, length: bytes.length, position: 0 });
    if (bytesRead !== info.size) throw new Error('Tệp thay đổi trong khi đọc.');
    const backup = JSON.parse(bytes.subarray(0, bytesRead).toString('utf8'));
    const { id, at, stores } = verifyBackup(backup);
    console.log(JSON.stringify({ status: 'verified', id, at, stores: Object.keys(stores), sha256: backup.sha256 }));
  } finally { await handle.close(); }
} else {
  await runStaging();
}

async function runStaging() {
  let token = '';
  process.stdin.setEncoding('utf8');
  for await (const chunk of process.stdin) token += chunk;
  token = token.trim();
  if (!token || /\s/.test(token)) throw new Error('Thiếu OAuth ngắn hạn của staging.');
  const scratchParent = await realpath(tmpdir());
  const scratch = await mkdtemp(join(scratchParent, 'vlxd-restore-staging-'));
  try {
    const admin = join(scratch, 'super_admin');
    await cp(join(candidate, 'super_admin'), admin, { recursive: true, filter: source =>
      !source.split(/[\\/]/).some(part => ['.state', 'test', 'node_modules'].includes(part)) });
    const engineFile = join(admin, 'privileged-rest.mjs');
    await writeFile(engineFile, `${await readFile(engineFile, 'utf8')}\nexport { RestTransactionEngine };\n`);
    const load = path => import(pathToFileURL(join(admin, path)).href);
    const [{ RestTransactionEngine }, { Operations }, { seedStores }, { RELEASE_READY }, { loadCalculator }] = await Promise.all([
      load('privileged-rest.mjs'), load('operations.mjs'), load('demo.mjs'),
      load('release-policy.mjs'), import(pathToFileURL(join(candidate, 'integration/domain-js.mjs')).href),
    ]);
    if (RELEASE_READY !== false) throw new Error('Production phải khóa trước khi chạy công cụ staging.');

    const sample = seedStores()['bay-hai'].data;
    const targetStores = store === 'both' ? ['bay-hai', 'hai-soc'] : [store];
    const mayWrite = ['apply', 'reconcile'].includes(action);
    let activeStore = store;
    let reconciliationPaths;
    const samplePaths = new Set(DATA_COLLECTIONS.flatMap(collection =>
      sample[collection].map(row => `${collection}/${row.id}`)));
    const actor = { uid: 'staging-synthetic-restore' };
    const assertPath = path => {
      const prefix = `stores/${activeStore}/`;
      if ((path.startsWith(prefix) && samplePaths.has(path.slice(prefix.length))) || path === `${prefix}meta/state` ||
          path.startsWith(`${prefix}audit/commit-`) || reconciliationPaths?.has(path) ||
          /^superAdminControl(?:Backups|Plans|Operations|System)\/[a-zA-Z0-9-]+(?:\/chunks\/[0-9]+)?$/.test(path)) return;
      throw new Error('Phát hiện bản ghi ghi ngoài phạm vi mẫu được phép.');
    };
    const backend = new RestTransactionEngine({ root, base, mayWrite, isolated: true,
      authorization: async () => `Bearer ${token}`,
      async fetcher(url, options) {
        if (!(url.startsWith(base + '/') || url.startsWith(base + ':')) || options.redirect !== 'error') {
          throw new Error('Endpoint không thuộc staging.');
        }
        if (url === base + ':commit') {
          for (const write of JSON.parse(options.body).writes) {
            const name = write.update?.name ?? write.transform?.document;
            if (write.delete || !name?.startsWith(root + '/')) throw new Error('Không cho phép xóa hoặc ghi ngoài staging.');
            assertPath(name.slice(root.length + 1));
            if (!reconciliationPaths && name.startsWith(`${root}/stores/${activeStore}/`) && write.currentDocument?.exists !== false) {
              throw new Error('Bản ghi đích phải được tạo mới. Không ghi đè staging.');
            }
          }
        }
        const rpc = url.slice(base.length);
        const endpoint = drill && /^:(beginTransaction|batchGet|commit|rollback)$/.test(rpc) ? api + rpc : url;
        let response = await fetch(endpoint, options);
        // A fresh IAM grant can propagate unevenly. Retry only explicit denials.
        for (let retry = 0; mayWrite && response.status === 403 && retry < 4; retry++) {
          await response.body?.cancel();
          await new Promise(resolve => setTimeout(resolve, 2500));
          response = await fetch(endpoint, options);
        }
        if (!response.ok && response.status !== 404 && drill) {
          console.error(`Firestore staging ${options.method} ${rpc}: HTTP ${response.status}`);
        }
        return response;
      },
    });

    if (action === 'export') {
      const marker = await backend._get(['staging_checks', 'iam_probe']);
      if (marker?.fields?.kind?.stringValue !== 'synthetic-v1') throw new Error('Thiếu dấu xác nhận dữ liệu mẫu staging.');
      const stores = await backend.snapshots([store]);
      const backup = { id: randomUUID(), format: 'vlxd-superadmin-backup-1', at: new Date().toISOString(),
        actor: 'staging-synthetic-export', stores, excludes: ['Firebase Auth', 'Hồ sơ quyền', 'Outbox', 'Ảnh ngoài Firestore', 'Nhật ký quản trị ngoài snapshot'] };
      backup.sha256 = hash(backup);
      verifyBackup(backup);
      const data = JSON.stringify(backup);
      if (Buffer.byteLength(data) > backupLimit) throw new Error('Bản sao vượt 16 MiB.');
      const temp = join(dirname(file), `.vlxd-backup-${randomUUID()}.tmp`);
      const handle = await open(temp, 'wx', 0o600);
      try {
        try { await handle.writeFile(data, 'utf8'); await handle.sync(); } finally { await handle.close(); }
        await link(temp, file);
      } finally { await unlink(temp); }
      console.log(JSON.stringify({ status: 'exported', project, store, sha256: backup.sha256 }));
      return;
    }

    const initial = await backend.snapshots(targetStores);
    for (const store of targetStores) await assertEmpty(store, initial[store]);
    const calculate = await loadCalculator();
    await calculate(sample, [], actor.uid, randomUUID());
    const operations = new Operations(backend, { calculate });
    for (const store of targetStores) {
      activeStore = store;
      await restore(store, initial[store]);
    }
    if (action === 'reconcile') {
      const { runReconciliation } = await import('./staging-reconcile-sample.mjs');
      const { listRefundVouchers } = await load('refund-vouchers.mjs');
      const snapshot = async store => (await backend.snapshots([store]))[store];
      for (const store of targetStores) {
        activeStore = store;
        const sibling = store === 'bay-hai' ? 'hai-soc' : 'bay-hai';
        const siblingHash = hash(await snapshot(sibling));
        const result = await runReconciliation({ operations, actor, store, snapshot, listRefundVouchers,
          allowChanges(plan) {
            if (plan.changes.some(change => change.store !== store)) throw new Error('Kế hoạch đối soát ghi sang cửa hàng khác.');
            reconciliationPaths = new Set(plan.changes.map(change => `stores/${store}/${change.collection}/${change.id}`));
          },
        });
        if (hash(await snapshot(sibling)) !== siblingHash) throw new Error('Dữ liệu cửa hàng còn lại đã thay đổi.');
        console.log(JSON.stringify({ project, drill, store, status: 'reconciled', ...result }));
      }
    }

    async function assertEmpty(store, before) {
      if (before.meta.revision !== 0 || before.meta.generation != null || before.meta.adminEpoch !== 0 ||
          Object.values(before.data).some(value => Array.isArray(value) && value.length > 0) ||
          await backend._get(['stores', store, 'meta', 'state'])) {
        throw new Error(`Đích ${project}/${store} đang có dữ liệu hoặc metadata. Giữ nguyên đích.`);
      }
    }

    async function restore(store, before) {
      const backup = { id: randomUUID(), format: 'vlxd-superadmin-backup-1', at: new Date().toISOString(),
        actor: actor.uid, stores: { [store]: { meta: before.meta, data: sample } },
        excludes: ['Firebase Auth', 'Outbox', 'production data'] };
      backup.sha256 = hash(backup);
      verifyBackup(backup);
      if (action === 'preview') {
        console.log(JSON.stringify({ project, store, drill, status: 'empty', writes: 0,
          rows: Object.fromEntries(Object.entries(sample).filter(([, rows]) => Array.isArray(rows)).map(([key, rows]) => [key, rows.length])) }));
      } else {
        const imported = await operations.importBackup(backup, actor);
        const plan = await operations.restore({ backupId: imported.id, store, reason: 'Khôi phục dữ liệu tổng hợp staging' }, actor);
        if (!sameMeta(plan.expected[store], before.meta)) throw new Error('Đích staging đã thay đổi sau bước xem trước.');
        const receipt = await operations.apply(plan.id, plan.digest, actor);
        const replay = drill ? await operations.apply(plan.id, plan.digest, actor) : receipt;
        if (hash(replay) !== hash(receipt)) throw new Error('Kết quả gửi lại kế hoạch khôi phục không khớp.');
        const after = (await backend.snapshots([store]))[store];
        const expected = receipt.afterMeta[store];
        const sorted = rows => [...rows].sort((a, b) => a.id.localeCompare(b.id));
        if (!sameMeta(expected, after.meta) || DATA_COLLECTIONS.some(collection =>
          hash(sorted(after.data[collection].filter(row => collection !== 'audit' || row.id !== expected.auditId))) !==
          hash(sorted(sample[collection]))) || !after.data.audit.some(row => row.id === expected.auditId)) {
          throw new Error(`Đã ghi thao tác ${receipt.id}, nhưng đối chiếu dữ liệu sau khôi phục chưa khớp.`);
        }
        console.log(JSON.stringify({ project, store, drill, status: 'restored', operationId: receipt.id, revision: expected.revision,
          replayChecked: Boolean(drill), rows: Object.fromEntries(DATA_COLLECTIONS.map(key => [key, sample[key].length])) }));
      }
    }
  } finally {
    const resolved = await realpath(scratch);
    if (dirname(resolved) === scratchParent && basename(resolved).startsWith('vlxd-restore-staging-')) {
      await rm(resolved, { recursive: true, force: true });
    }
  }
}
