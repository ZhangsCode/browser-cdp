#!/usr/bin/env node
'use strict';
const path = require('node:path');
const { spawn } = require('node:child_process');
const { config, create } = require('./lib');
const output = value => console.log(typeof value === 'string' ? value : JSON.stringify(value, null, 2));

function describe(err) {
  if (err.cause?.code === 'ECONNREFUSED') return 'CDP is offline. Start serve for the selected browser.';
  return err.message;
}

async function serve(lib, url) {
  const cfg = lib.CONFIG;
  const args = lib.launchArgs(url);
  try {
    const existing = await lib.version();
    output({ mode: 'existing', endpoint: lib.endpoint(), browser: existing.Browser, navigated: false });
    return;
  } catch (err) {
    // Only launch if the port has no listener. Never take over an unrelated service.
    if (err.cause?.code !== 'ECONNREFUSED') throw err;
  }
  if (!cfg.exe) throw new Error(cfg.brand + ' was not found. Set ' + cfg.name.toUpperCase() + '_EXE.');
  const child = spawn(cfg.exe, args, { stdio: 'ignore' });
  let spawnError;
  child.on('error', err => { spawnError = err; });
  const deadline = Date.now() + 20000;
  let ready;
  while (!ready && Date.now() < deadline) {
    await lib.sleep(300);
    if (spawnError) throw spawnError;
    try { ready = await lib.version(1500); } catch (err) {
      if (err.cause?.code !== 'ECONNREFUSED' && err.name !== 'TimeoutError') throw err;
    }
  }
  if (!ready) throw new Error('No CDP endpoint at ' + lib.endpoint() + '. Check the window, profile lock and browser policies.');
  output({ mode: 'serve', pid: child.pid, endpoint: lib.endpoint(), browser: ready.Browser, profile: cfg.profile });
  // Keep the command alive even if the initial process hands off to a different PID.
  let misses = 0;
  while (misses < 3) {
    await lib.sleep(3000);
    try { await lib.version(); misses = 0; } catch { misses++; }
  }
}

async function main(args) {
  let name = process.env.CDP_BROWSER || 'edge';
  const index = args.indexOf('--browser');
  if (index >= 0) {
    if (!args[index + 1]) throw new Error('Missing browser name.');
    name = args.splice(index, 2)[1];
  }
  const [cmd = 'help', arg, ...rest] = args;
  if (['help', '-h', '--help'].includes(cmd)) {
    output(`Browser CDP for Windows
node scripts/browser.js [--browser edge|chrome] <command> [argument]
  doctor [--all]          Check installed browsers, Node and playwright-core
  serve [url]             Start a dedicated window or report the existing endpoint
  status [--all] | check  List tabs without query strings or fragments in URLs
  tabs                    List full URLs only when safe to display
  url | snapshot | text [limit] | dialogs
  shot <file.png> | run <action.cjs>
Default: Edge 9222, Chrome 9223. PAGE_KEYWORD selects one tab by URL.`);
    return;
  }
  if (rest.length || (arg && !['serve','shot','run','text'].includes(cmd) && arg !== '--all')) throw new Error('Unexpected argument. Run help.');
  if (arg === '--all') {
    if (index >= 0 || !['doctor','status'].includes(cmd)) throw new Error('Use doctor --all or status --all without --browser.');
    const env = { ...process.env, CDP_PORT: '' };
    const result = {};
    for (const key of ['edge', 'chrome']) {
      try {
        const lib = create(config(key, env));
        result[key] = cmd === 'doctor' ? lib.doctor() : await lib.status();
      } catch (err) { result[key] = { ok: false, error: describe(err) }; }
    }
    output(result);
    if (Object.values(result).every(item => item.ok === false)) process.exitCode = 1;
    return;
  }
  const lib = create(config(name));
  if (cmd === 'doctor') {
    const result = lib.doctor();
    output(result);
    if (!result.ok) process.exitCode = 1;
  } else if (cmd === 'serve') {
    await serve(lib, arg);
  } else if (['status','check','tabs'].includes(cmd)) {
    output(await lib.status(cmd === 'tabs'));
  } else {
    if (!['url','snapshot','text','shot','dialogs','run'].includes(cmd)) throw new Error('Unknown command. Run help.');
    if (['shot','run'].includes(cmd) && !arg) throw new Error(cmd + ' requires a file path.');
    if (cmd === 'text' && arg && !/^[1-9]\d*$/.test(arg)) throw new Error('Expected a positive text limit.');
    const { browser, page, pages } = await lib.connect();
    if (cmd === 'url') output({ title: await page.title(), url: page.url() });
    if (cmd === 'snapshot') output(await page.locator('body').ariaSnapshot());
    if (cmd === 'dialogs') output(await lib.dialogs(page));
    if (cmd === 'text') output(await lib.bodyText(page, Number(arg || 800)));
    if (cmd === 'shot') output(await lib.shot(page, arg));
    if (cmd === 'run') {
      const action = require(path.resolve(arg));
      const fn = typeof action === 'function' ? action : action.default;
      if (typeof fn !== 'function') throw new Error('Export an async function from the action file.');
      await fn(page, lib, { browser, pages });
    }
    // Flush output and exit this client without closing the shared browser.
    process.stdout.write('', () => process.exit(process.exitCode || 0));
  }
}

main(process.argv.slice(2)).catch(err => {
  process.stderr.write('ERROR: ' + describe(err) + '\n', () => process.exit(1));
});
