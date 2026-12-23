'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { setTimeout: sleep } = require('node:timers/promises');

const specs = {
  edge: { brand: 'Microsoft Edge', product: 'Edg', dir: ['Microsoft', 'Edge'], file: 'msedge.exe', profile: 'EdgeAIProfile', port: 9222 },
  chrome: { brand: 'Google Chrome', product: 'Chrome', dir: ['Google', 'Chrome'], file: 'chrome.exe', profile: 'ChromeAIProfile', port: 9223 }
};

function config(name = 'edge', env = process.env) {
  if (!Object.hasOwn(specs, name)) throw new Error('Choose --browser edge or --browser chrome.');
  const spec = specs[name];
  const prefix = name.toUpperCase();
  const local = env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local');
  const system = [env.ProgramFiles, env['ProgramFiles(x86)']].filter(Boolean);
  if (name === 'edge') system.reverse();
  const override = env[prefix + '_EXE'];
  const files = override ? [override] : [...system, local].map(root => path.join(root, ...spec.dir, 'Application', spec.file));
  const exe = files.find(file => fs.statSync(file, { throwIfNoEntry: false })?.isFile()) || null;
  const profile = path.resolve(env[prefix + '_AI_PROFILE'] || path.join(local, spec.profile));
  for (const other of Object.values(specs)) {
    const ordinary = path.resolve(local, ...other.dir, 'User Data').toLowerCase();
    if (profile.toLowerCase() === ordinary || profile.toLowerCase().startsWith(ordinary + path.sep)) {
      throw new Error('Choose a dedicated profile outside the regular browser User Data directory.');
    }
  }
  const value = env[prefix + '_CDP_PORT'] || env.CDP_PORT || String(spec.port);
  if (!/^\d+$/.test(value) || +value < 1 || +value > 65535) throw new Error('CDP port must be an integer from 1 to 65535.');
  return { name, ...spec, exe, profile, host: '127.0.0.1', port: +value };
}

function validateVersion(data, cfg) {
  if (!data?.Browser?.startsWith(cfg.product + '/')) {
    throw new Error('Port ' + cfg.port + ' is not serving ' + cfg.brand + '. Check the browser and port.');
  }
  const socket = new URL(data.webSocketDebuggerUrl);
  if (socket.protocol !== 'ws:' || socket.hostname !== cfg.host || Number(socket.port || 80) !== cfg.port ||
      socket.username || socket.password || !socket.pathname.startsWith('/devtools/browser/')) {
    throw new Error('Unexpected browser WebSocket address. Check the local endpoint.');
  }
  return data;
}

function selectPage(pages, keyword) {
  const found = keyword ? pages.filter(page => page.url().includes(keyword)) : pages;
  if (found.length !== 1) throw new Error('Matched ' + found.length + ' tabs. Run status, then set PAGE_KEYWORD to a unique URL substring.');
  return found[0];
}

function create(cfg) {
  const endpoint = () => 'http://' + cfg.host + ':' + cfg.port;
  function launchArgs(url = 'about:blank') {
    if (url !== 'about:blank' && !/^(https?:\/\/|file:\/\/)/i.test(url)) {
      throw new Error('Expected about:blank, http(s):// or file:// URL.');
    }
    new URL(url);
    return [
      '--user-data-dir=' + cfg.profile, '--remote-debugging-address=' + cfg.host,
      '--remote-debugging-port=' + cfg.port, '--no-first-run', '--no-default-browser-check',
      ...(cfg.name === 'edge' ? ['--disable-features=msEdgeFirstRunExperience'] : []),
      '--new-window', url
    ];
  }
  function doctor() {
    let playwright = null;
    try {
      if (typeof require('playwright-core').chromium.connectOverCDP === 'function') {
        playwright = require('playwright-core/package.json').version;
      }
    } catch {}
    const ok = !!cfg.exe && !!playwright && +process.versions.node.split('.')[0] >= 20;
    return { ok, browser: cfg.brand, executable: cfg.exe || 'Set ' + cfg.name.toUpperCase() + '_EXE',
      node: process.version, playwright: playwright || 'Run npm ci --ignore-scripts in the skill directory',
      profile: cfg.profile, endpoint: endpoint() };
  }
  async function read(route, ms = 2500) {
    const response = await fetch(endpoint() + route, { signal: AbortSignal.timeout(ms), redirect: 'error' });
    if (!response.ok) throw new Error('Local CDP returned HTTP ' + response.status);
    return response.json();
  }
  async function version(ms) {
    return validateVersion(await read('/json/version', ms), cfg);
  }
  async function status(full = false) {
    const { Browser } = await version();
    const tabs = (await read('/json/list')).filter(t => t.type === 'page').map(({ title, url }) => {
      if (full) return { title, url };
      try {
        const u = new URL(url);
        if (['http:', 'https:'].includes(u.protocol)) return { title, origin: u.origin, path: u.pathname };
        return { title, protocol: u.protocol };
      } catch { return { title }; }
    });
    return { endpoint: endpoint(), browser: Browser, tabs };
  }
  async function connect({ keyword = process.env.PAGE_KEYWORD } = {}) {
    const info = await version();
    const { chromium } = require('playwright-core');
    const browser = await chromium.connectOverCDP(info.webSocketDebuggerUrl, { timeout: 10000 });
    const pages = browser.contexts().flatMap(context => context.pages());
    const page = selectPage(pages, keyword);
    page.setDefaultTimeout(10000);
    return { browser, pages, page };
  }
  async function bodyText(page, limit = 800) {
    return (await page.locator('body').innerText()).slice(0, limit);
  }
  async function shot(page, file) {
    const target = path.resolve(file);
    fs.mkdirSync(path.dirname(target), { recursive: true });
    await page.screenshot({ path: target, fullPage: false });
    return target;
  }
  async function dialogs(page) {
    return page.locator('[role="dialog"]:visible, dialog:visible, .el-dialog:visible, .el-message-box:visible')
      .evaluateAll(items => items.map(item => ({ tag: item.tagName, role: item.getAttribute('role'), text: (item.innerText || '').slice(0, 500) })));
  }
  return { CONFIG: cfg, endpoint, launchArgs, doctor, version, status, connect, bodyText, shot, dialogs, sleep };
}

module.exports = { config, create, validateVersion, selectPage };
