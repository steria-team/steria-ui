// Measures the release web build in headless Chromium with the screen of an
// iPhone (390x844 at 3x). The GPU is emulated on the CPU, so "gpu ms" is not
// what a phone spends, but it grows and shrinks with the amount of drawing.
// Compare two builds measured on the same machine, not absolute numbers.
//
//   flutter build web --release --no-web-resources-cdn
//   node tool/perf/bench.js build/web [screenshot-dir]
//
// Needs Playwright.
const http = require('http');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const root = path.resolve(process.argv[2] || 'build/web');
const shots = process.argv[3];
const types = {
  '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json',
  '.wasm': 'application/wasm', '.png': 'image/png',
};
const server = http.createServer((req, res) => {
  const name = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  const file = path.join(root, name === '/' ? 'index.html' : name);
  if (!file.startsWith(root) || !fs.existsSync(file)) {
    res.writeHead(404).end();
    return;
  }
  res.writeHead(200, {
    'content-type': types[path.extname(file)] || 'application/octet-stream',
  });
  fs.createReadStream(file).pipe(res);
});

const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

(async () => {
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const url = `http://127.0.0.1:${server.address().port}/`;
  const browser = await chromium.launch({
    args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
  });
  const context = await browser.newContext({
    viewport: { width: 390, height: 844 },
    deviceScaleFactor: 3, isMobile: true, hasTouch: true, locale: 'ru-RU',
  });
  // Counts the animation frames in which something was drawn.
  await context.addInitScript(() => {
    window.perf = { frames: 0, draws: 0 };
    let dirty = false;
    for (const type of [WebGLRenderingContext, WebGL2RenderingContext]) {
      for (const name of ['drawArrays', 'drawElements', 'drawArraysInstanced',
        'drawElementsInstanced', 'drawRangeElements']) {
        const original = type.prototype[name];
        if (!original) continue;
        type.prototype[name] = function (...args) {
          window.perf.draws++;
          if (!dirty) {
            dirty = true;
            window.perf.frames++;
            setTimeout(() => { dirty = false; }, 0);
          }
          return original.apply(this, args);
        };
      }
    }
  });
  // The same map and neighbours in every run, without the network.
  const cors = { 'access-control-allow-origin': '*' };
  await context.route('https://tile.openstreetmap.org/**', (route) =>
    route.fulfill({ path: path.join(root, 'icons/Icon-192.png'), headers: cors }));
  const building = (i) => ({
    r_name: `Дом ${i}`, r_adress: `Улица, дом ${i}`,
    lat: 59.934087 + i * 0.0003, lon: 30.306124 + i * 0.0003, distance_m: i * 40,
  });
  await context.route('**/v1/house/nearby?*', (route) => route.fulfill({
    json: { house: building(0), nearby: [1, 2, 3, 4, 5].map(building) }, headers: cors,
  }));
  const page = await context.newPage();
  page.on('pageerror', (error) => console.error('page error:', error.message));
  const cdp = await context.newCDPSession(page);
  const system = await browser.newBrowserCDPSession();
  await cdp.send('Performance.enable');
  await page.goto(url);
  await page.waitForFunction(() => window.perf.frames > 0, null, { timeout: 60000 });
  await wait(4000);

  const cpu = async () => {
    const { processInfo } = await system.send('SystemInfo.getProcessInfo');
    const sum = (type) => processInfo.filter((p) => p.type === type)
      .reduce((total, p) => total + p.cpuTime * 1000, 0);
    return { gpu: sum('GPU'), page: sum('renderer') };
  };
  const swipe = (dy) => cdp.send('Input.synthesizeScrollGesture', {
    x: 195, y: 420, yDistance: dy, speed: 900, gestureSourceType: 'touch',
  });
  const tab = (i) => page.touchscreen.tap(20 + 350 * (i + 0.5) / 3, 795);
  const shot = (name) =>
    shots && page.screenshot({ path: path.join(shots, `${name}.png`) });

  const rows = [];
  const measure = async (name, action) => {
    const before = { ...(await page.evaluate(() => window.perf)), ...(await cpu()) };
    const start = Date.now();
    await action();
    const seconds = (Date.now() - start) / 1000;
    const after = { ...(await page.evaluate(() => window.perf)), ...(await cpu()) };
    const frames = after.frames - before.frames;
    const per = (value) => frames ? +(value / frames).toFixed(1) : 0;
    rows.push({
      scenario: name,
      frames,
      fps: +(frames / seconds).toFixed(1),
      'draws/frame': per(after.draws - before.draws),
      'gpu ms/frame': per(after.gpu - before.gpu),
      'page ms/frame': per(after.page - before.page),
      'cpu ms/s': Math.round(
        (after.gpu - before.gpu + after.page - before.page) / seconds),
    });
  };

  if (shots) fs.mkdirSync(shots, { recursive: true });
  await shot('home');
  await measure('idle home', () => wait(4000));
  await measure('scroll home', async () => {
    for (let i = 0; i < 4; i++) { await swipe(-300); await swipe(300); }
  });
  await wait(1000);
  await measure('switch tabs', async () => {
    for (const i of [1, 2, 0, 1, 2, 0]) { await tab(i); await wait(900); }
  });
  await tab(2);
  await wait(1500);
  await shot('settings');
  await measure('scroll settings', async () => {
    for (let i = 0; i < 4; i++) { await swipe(-300); await swipe(300); }
  });
  await tab(0);
  await wait(1500);
  await measure('open and close house', async () => {
    for (let i = 0; i < 3; i++) {
      await page.touchscreen.tap(195, 300);
      await wait(1100);
      if (i === 0) await shot('house');
      await page.touchscreen.tap(39, 37);
      await wait(1100);
    }
  });
  await page.touchscreen.tap(195, 300);
  await wait(1500);
  await measure('scroll house', async () => {
    for (let i = 0; i < 4; i++) { await swipe(-300); await swipe(300); }
  });
  await swipe(-300);
  await wait(500);
  await shot('house-map');
  await measure('idle house', () => wait(3000));
  await page.touchscreen.tap(39, 37);
  await wait(1100);
  await page.touchscreen.tap(195, 730);
  await wait(1200);
  await shot('search');
  await measure('search field focused', () => wait(4000));

  console.table(rows);
  await browser.close();
  server.close();
})().catch((error) => { console.error(error); process.exit(1); });
