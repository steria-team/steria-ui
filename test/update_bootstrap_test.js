// Run the actual inline bootstrap scripts without a network or Flutter engine.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const vm = require('node:vm');

const html = process.env.STERIA_BOOTSTRAP_HTML ??
  readFileSync(join(__dirname, '../web/index.html'), 'utf8');
const scripts = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)]
  .map((match) => match[1]);
assert.equal(scripts.length, 2);

function boot({ preferences = {}, update = false, blocked = false, ios = false, standalone = false } = {}) {
  const viewport = {content: 'width=device-width, initial-scale=1.0'};
  const listeners = new Map();
  const element = (textContent = '') => ({ textContent, dataset: {}, hidden: true });
  const root = element();
  const loader = { ...element(), dataset: { state: 'pending' }, removed: false,
    remove() { this.removed = true; } };
  const title = element('Загружаю Steria');
  const help = element('Готовлю приложение к запуску');
  let clicks = 0, callback, activeTimer, cleared = false, sessionConsumed = false;
  const retry = { ...element(), addEventListener(name, fn) {
    assert.equal(name, 'click'); this.click = fn;
  } };
  const elements = { loader, 'launch-title': title, 'launch-help': help, 'launch-retry': retry };
  const window = {
    navigator: { standalone: ios },
    matchMedia(query) { return {matches: standalone && query === '(display-mode: standalone)'}; },
    addEventListener(name, fn, options) { listeners.set(name, { fn, options }); },
    setTimeout(fn, delay) { assert.equal(delay, 25000); callback = fn; activeTimer = 5; return 5; },
    clearTimeout(id) { assert.equal(id, 5); activeTimer = null; cleared = true; },
    location: { reload() { clicks++; } },
  };
  const context = {
    window,
    document: { querySelector(selector) { assert.equal(selector, 'meta[name="viewport"]'); return viewport; }, documentElement: root, getElementById(id) { return elements[id]; } },
    localStorage: { getItem(key) {
      if (blocked) throw new Error('blocked');
      return Object.hasOwn(preferences, key) ? JSON.stringify(preferences[key]) : null;
    } },
    sessionStorage: {
      getItem(key) { assert.equal(key, 'steria.update.pending'); if (blocked) throw new Error('blocked'); return update ? '1' : null; },
      removeItem(key) { assert.equal(key, 'steria.update.pending'); sessionConsumed = true; },
    },
  };
  scripts.forEach((script) => vm.runInNewContext(script, context));
  return {
    root, loader, title, help, retry, viewport,
    slow() { if (activeTimer !== null) callback(); },
    firstFrame() { listeners.get('flutter-first-frame').fn(); },
    error(target) { listeners.get('error').fn({ target }); },
    get clicks() { return clicks; },
    get cleared() { return cleared; },
    get sessionConsumed() { return sessionConsumed; },
  };
}

test('bootstrap starts with an accessible local cat, no invented progress', () => {
  assert.match(html, /<svg class="launch-scene"[^>]*aria-hidden="true"/);
  assert.match(html, /role="status" aria-live="polite"/);
  assert.match(html, /#A9A6B4/);
  assert.match(html, /#F08A3C/);
  assert.match(html, /#F6C244/);
  assert.match(html, /prefers-reduced-motion: reduce/);
  assert.match(html, /data-launch-motion="reduce"/);
  assert.match(html, /prefers-color-scheme: dark/);
  assert.match(html, /data-launch-theme="dark"/);
  assert.match(html, /id="steria-flutter-bootstrap" src="flutter_bootstrap.js" async/);
  assert.doesNotMatch(html, /aria-valuenow|loader-spin|https?:\/\/[^" ]+\.(png|gif|svg|woff2)/);
  const state = boot();
  assert.equal(state.title.textContent, 'Загружаю Steria');
  assert.equal(state.retry.hidden, true);
  assert.equal(state.loader.dataset.state, 'pending');
  assert.equal(state.clicks, 0);
});

test('explicit update wording is consumed once; persisted light/dark and motion respected', () => {
  const state = boot({ update: true, preferences: {
    'flutter.appearance.themeMode': 'dark',
    'flutter.appearance.animations': false,
  } });
  assert.equal(state.title.textContent, 'Обновляю Steria');
  assert.equal(state.sessionConsumed, true);
  assert.equal(state.root.dataset.launchTheme, 'dark');
  assert.equal(state.root.dataset.launchMotion, 'reduce');
  const light = boot({ preferences: { 'flutter.appearance.themeMode': 'light' } });
  assert.equal(light.root.dataset.launchTheme, 'light');
  assert.equal(light.root.dataset.launchMotion, undefined);
});

test('blocked storage never prevents initial load', () => {
  const state = boot({ blocked: true });
  assert.equal(state.title.textContent, 'Загружаю Steria');
  assert.deepEqual(state.root.dataset, {});
  assert.equal(state.loader.removed, false);
  state.firstFrame();
  assert.equal(state.loader.removed, true);
  assert.equal(state.cleared, true);
});

test('slow load stays honest, retry is explicit; first frame removes overlay', () => {
  const state = boot();
  state.slow();
  assert.equal(state.loader.dataset.state, 'slow');
  assert.equal(state.title.textContent, 'Загрузка занимает больше времени');
  assert.equal(state.retry.hidden, false);
  assert.equal(state.clicks, 0);
  state.retry.click();
  assert.equal(state.clicks, 1);
  state.firstFrame();
  assert.equal(state.loader.removed, true);
  assert.equal(state.cleared, true);
  state.retry.click();
  assert.equal(state.clicks, 1);
});

test('only bootstrap resource failure shows an error; timeout cannot replace it', () => {
  const state = boot();
  state.error({ id: 'unrelated-image' });
  assert.equal(state.loader.dataset.state, 'pending');
  state.error({ id: 'steria-flutter-bootstrap' });
  assert.equal(state.loader.dataset.state, 'error');
  assert.equal(state.retry.hidden, false);
  assert.equal(state.cleared, true);
  state.slow();
  assert.equal(state.loader.dataset.state, 'error');
  assert.equal(state.clicks, 0);
  state.firstFrame();
  assert.equal(state.loader.removed, true);
});

test('installed Steria starts inside the deployment scope and forwards safe areas once', () => {
  const manifest = JSON.parse(readFileSync(join(__dirname, '../web/manifest.json'), 'utf8'));
  const url = new URL('https://example.org/steria-ui/manifest.json');
  assert.equal(manifest.name, 'Steria');
  assert.equal(manifest.display, 'standalone');
  for (const path of [manifest.start_url, manifest.scope]) {
    assert.equal(new URL(path, url).pathname, '/steria-ui/');
  }
  assert.match(html, /name="apple-mobile-web-app-capable" content="yes"/);
  assert.match(html, /name="apple-mobile-web-app-title" content="Steria"/);
  assert.doesNotMatch(boot().viewport.content, /viewport-fit/);
  for (const options of [{ios:true}, {standalone:true}, {ios:true, standalone:true, blocked:true}]) {
    assert.equal(boot(options).viewport.content, 'width=device-width, initial-scale=1.0, viewport-fit=cover');
  }
});
