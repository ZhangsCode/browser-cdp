'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { config, create, validateVersion, selectPage } = require('../scripts/lib');

const env = { LOCALAPPDATA: path.resolve('local') };

test('Edge and Chrome use distinct profiles, ports and arguments', () => {
  const edge = create(config('edge', env));
  const chrome = create(config('chrome', env));
  assert.equal(edge.endpoint(), 'http://127.0.0.1:9222');
  assert.equal(chrome.endpoint(), 'http://127.0.0.1:9223');
  assert.equal(edge.CONFIG.profile, path.join(env.LOCALAPPDATA, 'EdgeAIProfile'));
  assert.equal(chrome.CONFIG.profile, path.join(env.LOCALAPPDATA, 'ChromeAIProfile'));
  for (const lib of [edge, chrome]) {
    const args = lib.launchArgs();
    assert.ok(args.includes('--remote-debugging-address=127.0.0.1'));
    assert.ok(args.includes('--user-data-dir=' + lib.CONFIG.profile));
    assert.ok(args.includes('--remote-debugging-port=' + lib.CONFIG.port));
    assert.equal(args.at(-1), 'about:blank');
    assert.equal(args.some(arg => arg.includes('msEdge')), lib === edge);
  }
});

test('per-browser overrides take priority over CDP_PORT', () => {
  const settings = { ...env, CDP_PORT: '9422', CHROME_CDP_PORT: '9423', CHROME_EXE: process.execPath,
    CHROME_AI_PROFILE: path.resolve('other') };
  assert.equal(config('edge', settings).port, 9422);
  const chrome = config('chrome', settings);
  assert.equal(chrome.port, 9423);
  assert.equal(chrome.profile, settings.CHROME_AI_PROFILE);
  assert.equal(chrome.exe, process.execPath);
});

test('invalid settings, default user profiles and launch switches fail early', () => {
  for (const port of ['0', '-1', '80.1', '65536', 'NaN']) {
    assert.throws(() => config('edge', { ...env, CDP_PORT: port }), /port/);
  }
  assert.throws(() => config('other', env), /browser/);
  const ordinary = path.join(env.LOCALAPPDATA, 'Google', 'Chrome', 'User Data');
  assert.throws(() => config('chrome', { ...env, CHROME_AI_PROFILE: ordinary }), /dedicated/);
  assert.throws(() => create(config('edge', env)).launchArgs('--other-switch'), /Expected/);
});

test('reject a different browser or a non-local WebSocket', () => {
  const cfg = config('edge', env);
  const data = { Browser: 'Edg/159.0', webSocketDebuggerUrl: 'ws://127.0.0.1:9222/devtools/browser/example' };
  assert.equal(validateVersion(data, cfg), data);
  assert.throws(() => validateVersion({ ...data, Browser: 'Chrome/159.0' }, cfg), /not serving/);
  for (const host of ['example.com:9222', '127.0.0.1:9223']) {
    assert.throws(() => validateVersion({ ...data, webSocketDebuggerUrl: 'ws://' + host + '/devtools/browser/test' }, cfg), /address/);
  }
});

test('require one unambiguous tab and avoid disclosing URLs on errors', () => {
  const pages = ['alpha', 'beta'].map(id => ({ url: () => 'https://example.org/' + id }));
  assert.equal(selectPage(pages, 'beta'), pages[1]);
  for (const key of ['', 'missing', 'example']) {
    assert.throws(() => selectPage(pages, key), err => /Matched/.test(err.message) && !err.message.includes('example.org'));
  }
});
