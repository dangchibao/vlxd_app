import { createHash } from 'node:crypto';
import { createReadStream, existsSync } from 'node:fs';
import { mkdir, readdir, readFile, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { dirname, extname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const require = createRequire(import.meta.url);
const workspace = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const root = resolve(workspace, process.env.VLXD_QA_WEB_ROOT ?? 'build/uiux-web');
const run = process.env.VLXD_QA_RUN ?? 'uiux-review';
if (!/^[a-z0-9-]+$/.test(run)) throw Error('Tên thư mục ảnh chỉ dùng chữ thường, số và dấu gạch ngang.');
const output = join(workspace, '.qa', run);
const port = Number(process.env.VLXD_QA_PORT ?? 7358);
const origin = 'http://127.0.0.1:' + port;
const types = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png',
};
const assets = new Map();
for (const file of (await readdir(root, { recursive: true, withFileTypes: true }))) {
  if (!file.isFile() || file.name.startsWith('.') || /\.(map|symbols)$/.test(file.name)) continue;
  const path = join(file.parentPath, file.name);
  const key = path.slice(root.length + 1).replaceAll('\\', '/');
  assets.set('/' + key.split('/').map(encodeURIComponent).join('/'), path);
}
for (const file of ['/index.html', '/main.dart.js', '/offline-sw.js', '/manifest.json']) {
  if (!assets.has(file)) throw Error('Thiếu bản Web DEMO: ' + file);
}
if (!(await readFile(assets.get('/main.dart.js'), 'utf8')).includes('vlxd.uiux')) {
  throw Error('Thư mục build không chứa bản DEMO có nhãn vlxd.uiux.');
}
assets.delete('/offline-manifest.js');
const entryPaths = [...assets.keys()].sort();
const stamp = createHash('sha256');
for (const key of entryPaths) stamp.update(key).update(await readFile(assets.get(key)));
const manifest = 'self.vlxdOfflineManifest = ' + JSON.stringify({
  version: stamp.digest('hex').slice(0, 24),
  files: entryPaths.map(key => key.slice(1)),
  demoOnly: true,
});
const server = createServer((req, res) => {
  const path = req.url.split('?')[0];
  if (req.headers.host !== new URL(origin).host || !['GET', 'HEAD'].includes(req.method)) {
    return res.writeHead(404).end();
  }
  if (path === '/offline-manifest.js') {
    return res.writeHead(200, { 'Content-Type': types['.js'], 'Cache-Control': 'no-store' })
      .end(req.method === 'HEAD' ? undefined : manifest);
  }
  const file = assets.get(path === '/' ? '/index.html' : path);
  if (!file) return res.writeHead(404).end();
  res.writeHead(200, { 'Content-Type': types[extname(file)] ?? 'application/octet-stream', 'Cache-Control': 'no-store' });
  if (req.method === 'HEAD') return res.end();
  createReadStream(file).on('error', error => res.destroy(error)).pipe(res);
});
await new Promise((ok, fail) => server.once('error', fail).listen(port, '127.0.0.1', ok));
console.log(origin);
if (!process.argv.includes('--serve')) {
  try { await capture(); } finally { server.close(); }
}

async function capture() {
  const bundled = process.env.VLXD_QA_NODE_MODULES ?? join(process.env.USERPROFILE ?? '', '.cache',
    'codex-runtimes', 'codex-primary-runtime', 'dependencies', 'node', 'node_modules');
  const dependency = name => {
    try { return require.resolve(name); } catch { return require.resolve(join(bundled, name)); }
  };
  const { chromium } = require(dependency('playwright'));
  const { PNG } = require(dependency('pngjs'));
  const { default: pixelmatch } = await import(pathToFileURL(dependency('pixelmatch')).href);
  const browser = await chromium.launch({
    channel: process.argv.includes('--chrome') ? 'chrome' : 'msedge',
    args: ['--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1', '--disable-background-networking'],
  });
  const tour = process.argv.includes('--tour');
  const panels = process.argv.includes('--panels');
  const sizes = panels ? [[1366,768]] : tour ? [[390,844],[1366,768]] : process.argv.includes('--matrix')
    ? [[360,800], [390,844], [430,932], [768,1024], [1280,720], [1366,768], [1600,900], [1920,1080]]
    : [[390,844], [768,1024], [1440,900]];
  const screens = [['00-dang-nhap', 'Đăng nhập DEMO'], ['01-tong-quan', 'Tổng quan'],
    ['02-hang-hoa', 'Hàng hóa'], ['03-ban-hang', 'Bán hàng'], ['04-kho', 'Kho']];
  if (tour) screens.push(
    ['05-giao-hang','Giao hàng'], ['06-cong-no','Công nợ'], ['07-bao-cao','Báo cáo'],
    ['08-hoa-don','Hóa đơn'], ['09-ke-toan','Kế toán & Thuế'], ['10-nhat-ky','Nhật ký'], ['11-cai-dat','Cài đặt'],
  );
  const baseline = process.env.VLXD_QA_BASELINE ? resolve(process.env.VLXD_QA_BASELINE) : null;
  if (baseline === output) throw Error('Thư mục ảnh chuẩn phải tách khỏi thư mục ảnh mới.');
  await mkdir(output, { recursive: true });
  const differences = [];
  try {
    for (const [width, height] of sizes) {
      const context = await browser.newContext({
        viewport: { width, height }, deviceScaleFactor: 1, locale: 'vi-VN',
        timezoneId: 'Asia/Ho_Chi_Minh', reducedMotion: 'reduce',
      });
      try {
        const external = new Set();
        context.on('request', request => {
          if (/^https?:/.test(request.url()) && new URL(request.url()).origin !== origin) external.add(new URL(request.url()).host);
        });
        await context.route('**/*', route =>
          new URL(route.request().url()).origin === origin ? route.continue() : route.abort());
        const page = await context.newPage();
        page.setDefaultTimeout(15000);
        await page.clock.setFixedTime(new Date('2026-11-28T09:00:00+07:00'));
        await page.goto(origin, { waitUntil: 'load' });
        await page.locator('flt-semantics-placeholder').dispatchEvent('click');
        const enter = page.getByRole('button', { name: 'Dùng thử với vai trò Chủ' });
        await enter.waitFor();
        const nav = name => page.getByRole('button', { name, exact: true }).last();
        for (const [index, [id, title]] of screens.entries()) {
          if (index === 1) await enter.click();
          if (index > 1) {
            if (width < 1000 && index > 4) {
              await page.getByText('Thêm', { exact: true }).last().click();
              const drawer = page.getByText(title, { exact: true }).last();
              await drawer.click();
            } else {
              await nav(title).click();
            }
          }
          if (index === 1) await page.getByRole('button', { name: 'Tạo đơn hàng', exact: true }).waitFor();
          if (index > 1 && width < 1000) {
            await page.getByRole('heading', { name: 'Bảy Hải • ' + title, exact: true }).waitFor();
          }
          await page.mouse.move(1, 1);
          await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
          const name = id + '-' + width + 'x' + height + '.png';
          const current = await page.screenshot({ path: join(output, name), animations: 'disabled' });
          if (tour && id === '09-ke-toan' && process.argv.includes('--last4')) {
            const results = page.getByRole('checkbox', {name: /^Kết quả kinh doanh/});
            await results.scrollIntoViewIfNeeded();
            await results.click();
            await page.getByRole('checkbox', {name: /^Kết quả kinh doanh/, checked: true}).waitFor();
            await page.screenshot({path:join(output,'13-ket-qua-'+width+'x'+height+'.png'),animations:'disabled'});
          }
          if (panels && id === '03-ban-hang') {
            for (const [button, heading, name] of [
              ['Báo giá','Tìm mã, khách hàng hoặc ngày','04-bao-gia'],
              ['Lịch sử đơn hàng','Tìm mã đơn hoặc mã khách','05-lich-su'],
              ['Thêm khách hàng mới','Họ tên / công trình','11-them-khach'],
            ]) {
              const action = page.getByRole('button', { name: button, exact: true }).first();
              await action.click();
              await page.getByRole('textbox', { name: new RegExp(heading) }).first().waitFor();
              await page.screenshot({path:join(output,name+'.png'), animations:'disabled'});
              await page.keyboard.press('Escape');
              await action.waitFor();
            }
          }
          if (panels && id === '04-kho') {
            await page.getByRole('button', { name: 'Nhập hàng', exact: true }).first().click();
            await page.getByRole('textbox').last().waitFor();
            await page.screenshot({path:join(output,'07-nhap-kho.png'), animations:'disabled'});
            await page.keyboard.press('Escape');
          }
          if (baseline && existsSync(join(baseline, name))) {
            const previous = PNG.sync.read(await readFile(join(baseline, name)));
            const next = PNG.sync.read(current);
            if (previous.width !== next.width || previous.height !== next.height) throw Error('Ảnh chuẩn khác kích thước: ' + name);
            const diff = new PNG({ width, height });
            const pixels = pixelmatch(previous.data, next.data, diff.data, width, height, { threshold: 0.1 });
            if (pixels) await writeFile(join(output, 'diff-' + name), PNG.sync.write(diff));
            differences.push({ name, pixels });
          }
        }
        if (tour && process.argv.includes('--large-text')) {
          await page.getByRole('checkbox', {name:'Rất lớn (145%)', exact:true}).click();
          await nav('Bán hàng').click();
          await page.setViewportSize({width:390,height:844});
          await page.getByRole('heading', {name:'Bảy Hải • Bán hàng',exact:true}).waitFor();
          const search = page.getByRole('textbox').first();
          await search.click();
          await page.keyboard.type('PR6060VD');
          await page.getByText('1 sản phẩm', {exact:true}).waitFor();
          await page.setViewportSize({width:390,height:450});
          await page.getByText('1 sản phẩm', {exact:true}).waitFor();
          await page.screenshot({path:join(output,'pos-large-text-short-viewport.png')});

        }
        if (external.size) throw Error('Bản DEMO có yêu cầu ra ngoài: ' + [...external].join(', '));
        const pwa = await page.evaluate(async () => ({
          controlled: !!navigator.serviceWorker.controller,
          cached: (await caches.keys()).some(key => key.startsWith('vlxd-offline-')),
        }));
        if (!pwa.controlled || !pwa.cached) throw Error('Service worker DEMO chưa sẵn sàng.');
        console.log(width + '×' + height + ': ' + screens.length + ' ảnh, PWA có cache');
      } catch (error) {
        const page = context.pages()[0];
        if (page) {
          await page.screenshot({ path: join(output, 'error-' + width + '.png'), timeout: 3000 }).catch(() => {});
          console.error((await page.locator('body').ariaSnapshot()).slice(0, 4000));
        }
        throw error;
      } finally { await context.close(); }
    }
  } finally { await browser.close(); }
  const sections = screens.map(([id, title]) => '<h2>' + title + '</h2><section>' +
    sizes.map(([w, h]) => '<figure><img src="' + id + '-' + w + 'x' + h +
    '.png" alt="' + title + '"><figcaption>' + w + ' × ' + h + '</figcaption></figure>').join('') + '</section>').join('');
  await writeFile(join(output, 'index.html'), '<!doctype html><html lang="vi"><meta charset="utf-8">' +
    '<title>VLXD · Duyệt ảnh UI/UX</title><style>body{font:16px system-ui;margin:24px;background:#eef2f6}' +
    'section{display:grid;grid-template-columns:1fr 1fr 2fr;gap:16px}figure{margin:0}img{max-width:100%;border:1px solid #adbacc}' +
    'figcaption{padding:6px 0}</style><h1>VLXD · Ảnh UI/UX DEMO</h1>' + sections);
  console.log(JSON.stringify({ screenshots: screens.length * sizes.length, differences }));
  if (baseline && (differences.length !== screens.length * sizes.length || differences.some(diff => diff.pixels))) process.exitCode = 1;
}
