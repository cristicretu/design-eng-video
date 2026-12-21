#!/usr/bin/env node
/**
 * Resilient Headless Chrome Metal WebGL2 Renderer (1080p @ 60fps, X-ready BT.709 H.264 + AAC)
 *
 * Usage:
 *   node render.mjs --preview   # Fast 3-second key-shot visual QA into ./preview/
 *   node render.mjs             # Full chunked 60fps render muxed with ./score.wav -> ./out/launch-video.mp4
 *
 * Expects ./studio.html, ./node_modules/three/, ./captures/, and ./score.wav in the same folder.
 */
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { spawn, execFileSync } from 'node:child_process';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';

const DIR = import.meta.dirname;
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const TOTAL_FRAMES = Number(process.env.TOTAL_FRAMES ?? 2400); // 40.0s @ 60fps
const CHUNK_FRAMES = 240; // Recycle Chrome every 4.0s to prevent GPU compositor stalls
const CONCURRENCY = 2;    // Sweet spot on Apple Silicon Metal GPU
const AUDIO_WAV = process.env.AUDIO_WAV ?? path.join(DIR, 'score.wav');
const OUT_MP4 = process.env.OUT_MP4 ?? path.join(DIR, 'out', 'launch-video.mp4');
const PREVIEW = process.argv.includes('--preview');

const PREVIEW_FRAMES = [
  [120,  '01_opening_macro'],
  [360,  '02_drop_track'],
  [1140, '03_climax_arcs'],
  [1820, '04_light_mode'],
  [2220, '05_endcard'],
];

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.webp': 'image/webp',
  '.svg': 'image/svg+xml',
};

function startServer() {
  return new Promise((resolve) => {
    const srv = http.createServer((req, res) => {
      const urlPath = decodeURIComponent((req.url || '/').split('?')[0]);
      const abs = path.join(DIR, urlPath.replace(/^\/+/, ''));
      if (!abs.startsWith(DIR) || !fs.existsSync(abs) || fs.statSync(abs).isDirectory()) {
        res.writeHead(404); res.end('not found'); return;
      }
      res.writeHead(200, { 'Content-Type': MIME[path.extname(abs)] || 'application/octet-stream', 'Cache-Control': 'public, max-age=3600' });
      fs.createReadStream(abs).pipe(res);
    });
    srv.listen(0, '127.0.0.1', () => resolve({ srv, port: srv.address().port }));
  });
}

async function launchWorker(port, profileDir) {
  const browser = spawn(CHROME, [
    '--headless=new', '--no-first-run', '--no-default-browser-check',
    '--use-angle=metal', '--enable-webgl', '--ignore-gpu-blocklist',
    '--hide-scrollbars', '--window-size=1920,1080',
    '--remote-debugging-port=0', `--user-data-dir=${profileDir}`, 'about:blank',
  ], { stdio: ['ignore', 'ignore', 'pipe'] });

  const wsBase = await new Promise((ok, fail) => {
    let errBuf = '';
    const timer = setTimeout(() => fail(new Error('Chrome launch timeout: ' + errBuf)), 20000);
    browser.stderr.on('data', (chunk) => {
      const s = chunk.toString(); errBuf += s;
      const m = /ws:\/\/\S+/.exec(s);
      if (m) { clearTimeout(timer); ok(m[0]); }
    });
    browser.on('exit', (code) => { clearTimeout(timer); fail(new Error(`Chrome exited ${code}: ${errBuf}`)); });
  });

  const tabs = await (await fetch(wsBase.replace('ws://', 'http://').replace(/\/devtools.*/, '/json'))).json();
  const ws = new WebSocket(tabs.find(t => t.type === 'page').webSocketDebuggerUrl);
  await new Promise((ok, fail) => { ws.onopen = ok; ws.onerror = fail; });

  let id = 0;
  const pending = new Map();
  ws.onmessage = (ev) => {
    const msg = JSON.parse(ev.data);
    if (msg.id && pending.has(msg.id)) {
      const { ok, fail, timer } = pending.get(msg.id);
      clearTimeout(timer); pending.delete(msg.id);
      if (msg.error) fail(new Error(msg.error.message)); else ok(msg.result);
    }
  };
  const send = (method, params = {}, timeoutMs = 12000) => new Promise((ok, fail) => {
    const mid = ++id;
    const timer = setTimeout(() => { pending.delete(mid); fail(new Error(`CDP timeout on ${method}`)); }, timeoutMs);
    pending.set(mid, { ok, fail, timer });
    ws.send(JSON.stringify({ id: mid, method, params }));
  });

  await send('Emulation.setDeviceMetricsOverride', { width: 1920, height: 1080, deviceScaleFactor: 1, mobile: false });
  await send('Page.navigate', { url: `http://127.0.0.1:${port}/studio.html` });
  for (let i = 0; i < 120; i++) {
    const r = await send('Runtime.evaluate', { expression: 'Boolean(window.__ready)', returnByValue: true });
    if (r?.result?.value === true) break;
    await new Promise(r => setTimeout(r, 80));
  }
  const close = async () => { try { ws.close(); } catch {} try { browser.kill('SIGKILL'); } catch {} await new Promise(r => setTimeout(r, 150)); };
  return { send, close };
}

async function renderFrame(send, f, format = 'jpeg', quality = 96) {
  const ev = await send('Runtime.evaluate', { awaitPromise: true, expression: `window.__renderFrame(${f})`, returnByValue: true }, 12000);
  if (ev.exceptionDetails) throw new Error(`Frame ${f} JS error: ${ev.exceptionDetails.exception?.description || ev.exceptionDetails.text}`);
  const shot = await send('Page.captureScreenshot', format === 'png' ? { format: 'png' } : { format: 'jpeg', quality }, 10000);
  return Buffer.from(shot.data, 'base64');
}

async function runPreview(port) {
  const outDir = path.join(DIR, 'preview');
  fs.mkdirSync(outDir, { recursive: true });
  const tmp = await mkdtemp(path.join(tmpdir(), 'cinema-prev-'));
  const w = await launchWorker(port, path.join(tmp, 'p'));
  for (const [f, name] of PREVIEW_FRAMES) {
    await writeFile(path.join(outDir, `${name}.png`), await renderFrame(w.send, f, 'png'));
    console.log(`preview: ${name}.png (f=${f}, t=${(f / 60).toFixed(2)}s)`);
  }
  await w.close();
  await rm(tmp, { recursive: true, force: true, maxRetries: 5, retryDelay: 120 }).catch(() => {});
}

async function renderChunkOnce(port, segIdx, startFrame, endFrame, outPath, tmpRoot) {
  const prof = path.join(tmpRoot, `c-${segIdx}-${Date.now()}`);
  const w = await launchWorker(port, prof);
  const tmpMp4 = outPath + '.part.mp4';
  const ff = spawn('ffmpeg', [
    '-y', '-loglevel', 'error',
    '-f', 'image2pipe', '-vcodec', 'mjpeg', '-framerate', '60', '-i', '-',
    '-vf', 'scale=in_range=full:out_range=tv,format=yuv420p',
    '-c:v', 'libx264', '-preset', 'medium', '-crf', '17', '-maxrate', '22M', '-bufsize', '44M',
    '-profile:v', 'high', '-level:v', '4.2',
    '-pix_fmt', 'yuv420p', '-color_range', 'tv', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-colorspace', 'bt709',
    tmpMp4,
  ], { stdio: ['pipe', 'inherit', 'inherit'] });

  const ffDone = new Promise((ok, fail) => ff.on('close', c => c === 0 ? ok() : fail(new Error(`ffmpeg seg ${segIdx} exited ${c}`))));
  const t0 = Date.now();
  try {
    for (let f = startFrame; f < endFrame; f++) {
      const jpg = await renderFrame(w.send, f, 'jpeg', 96);
      if (!ff.stdin.write(jpg)) await new Promise(ok => ff.stdin.once('drain', ok));
    }
    ff.stdin.end();
    await ffDone;
    fs.renameSync(tmpMp4, outPath);
    console.log(`[chunk ${String(segIdx).padStart(2, '0')}] ${startFrame}..${endFrame - 1} (${((endFrame - startFrame) / ((Date.now() - t0) / 1000)).toFixed(1)} fps)`);
  } catch (err) {
    try { ff.kill('SIGKILL'); } catch {}
    throw err;
  } finally {
    await w.close();
    await rm(prof, { recursive: true, force: true, maxRetries: 4, retryDelay: 100 }).catch(() => {});
  }
}

async function runFull(port) {
  const outDir = path.dirname(OUT_MP4);
  const segDir = path.join(outDir, '_segments');
  fs.mkdirSync(segDir, { recursive: true });
  const tmp = await mkdtemp(path.join(tmpdir(), 'cinema-render-'));
  const t0 = Date.now();

  const jobs = [];
  for (let s = 0, idx = 0; s < TOTAL_FRAMES; s += CHUNK_FRAMES, idx++) {
    jobs.push({ idx, s, e: Math.min(TOTAL_FRAMES, s + CHUNK_FRAMES), path: path.join(segDir, `seg-${String(idx).padStart(2, '0')}.mp4`) });
  }
  let cursor = 0;
  await Promise.all(Array.from({ length: CONCURRENCY }, async () => {
    while (cursor < jobs.length) {
      const j = jobs[cursor++];
      if (fs.existsSync(j.path) && fs.statSync(j.path).size > 20000) continue;
      for (let a = 1; a <= 3; a++) {
        try { await renderChunkOnce(port, j.idx, j.s, j.e, j.path, tmp); break; }
        catch (err) { console.error(`[chunk ${j.idx}] try ${a}: ${err.message}`); if (a === 3) throw err; }
      }
    }
  }));

  const listPath = path.join(tmp, 'concat.txt');
  await writeFile(listPath, jobs.map(j => `file '${j.path}'`).join('\n'));

  const ffArgs = ['-y', '-loglevel', 'error', '-f', 'concat', '-safe', '0', '-i', listPath];
  if (fs.existsSync(AUDIO_WAV)) {
    ffArgs.push('-i', AUDIO_WAV, '-c:v', 'copy', '-c:a', 'aac', '-b:a', '320k', '-ar', '48000', '-shortest');
  } else {
    ffArgs.push('-c:v', 'copy');
  }
  ffArgs.push('-movflags', '+faststart', OUT_MP4);
  execFileSync('ffmpeg', ffArgs, { stdio: 'inherit' });

  await rm(tmp, { recursive: true, force: true, maxRetries: 5, retryDelay: 120 }).catch(() => {});
  await rm(segDir, { recursive: true, force: true }).catch(() => {});
  console.log(`DONE: ${OUT_MP4} (${(fs.statSync(OUT_MP4).size / 1048576).toFixed(1)} MB) in ${((Date.now() - t0) / 1000).toFixed(1)}s`);
}

const { srv, port } = await startServer();
try {
  if (PREVIEW) await runPreview(port);
  else await runFull(port);
} finally {
  srv.close();
}
process.exit(0);
