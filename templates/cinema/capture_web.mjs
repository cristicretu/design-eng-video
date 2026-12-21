#!/usr/bin/env node
/**
 * Captures real pages from a local web app or site at 2x Retina via headless Chrome.
 * Usage:
 *   BASE_URL=http://127.0.0.1:3000 COLOR_SCHEME=dark node capture_web.mjs
 */
import fs from 'node:fs';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';

const BASE_URL = process.env.BASE_URL ?? 'http://127.0.0.1:3000';
const COLOR_SCHEME = process.env.COLOR_SCHEME ?? 'dark'; // 'dark' | 'light'
const OUT = path.join(import.meta.dirname, 'captures', 'pages');
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
fs.mkdirSync(OUT, { recursive: true });

// [outputName, routePath, scrollY]
const ROUTES = [
  ['page_00_home',        '/',       0],
  ['page_01_home_scroll', '/',       900],
  ['page_02_docs',        '/docs/',  0],
];

const tmp = await mkdtemp(path.join(tmpdir(), 'cinema-cap-'));
const browser = spawn(CHROME, [
  '--headless=new', '--no-first-run', '--use-angle=metal', '--hide-scrollbars',
  `--blink-settings=preferredColorScheme=${COLOR_SCHEME === 'dark' ? 0 : 1}`,
  '--window-size=1280,800', '--remote-debugging-port=0', `--user-data-dir=${tmp}`, 'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe'] });

const wsBase = await new Promise((ok, fail) => {
  let buf = '';
  browser.stderr.on('data', c => { buf += c; const m = /ws:\/\/\S+/.exec(buf); if (m) ok(m[0]); });
  browser.on('exit', c => fail(new Error(`Chrome exited ${c}: ${buf}`)));
});
const tabs = await (await fetch(wsBase.replace('ws://', 'http://').replace(/\/devtools.*/, '/json'))).json();
const ws = new WebSocket(tabs.find(t => t.type === 'page').webSocketDebuggerUrl);
await new Promise(ok => ws.onopen = ok);

let id = 0;
const pending = new Map();
ws.onmessage = e => { const m = JSON.parse(e.data); if (m.id && pending.has(m.id)) { pending.get(m.id)(m.result); pending.delete(m.id); } };
const send = (method, params = {}) => new Promise(ok => { const mid = ++id; pending.set(mid, ok); ws.send(JSON.stringify({ id: mid, method, params })); });

// 2x deviceScaleFactor -> crisp 2560x1600 Retina PNGs!
await send('Emulation.setDeviceMetricsOverride', { width: 1280, height: 800, deviceScaleFactor: 2, mobile: false });
await send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: COLOR_SCHEME }] });

for (const [name, route, scrollY] of ROUTES) {
  await send('Page.navigate', { url: `${BASE_URL}${route}` });
  await new Promise(r => setTimeout(r, 950));
  if (scrollY > 0) {
    await send('Runtime.evaluate', { expression: `window.scrollTo(0, ${scrollY})` });
    await new Promise(r => setTimeout(r, 350));
  }
  const shot = await send('Page.captureScreenshot', { format: 'png' });
  await writeFile(path.join(OUT, `${name}.png`), Buffer.from(shot.data, 'base64'));
  console.log(`captured ${COLOR_SCHEME} 2x page: ${name}.png`);
}

ws.close();
browser.kill('SIGKILL');
await new Promise(r => setTimeout(r, 150));
await rm(tmp, { recursive: true, force: true, maxRetries: 5, retryDelay: 120 }).catch(() => {});
process.exit(0);
