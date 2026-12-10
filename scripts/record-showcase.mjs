/**
 * record-showcase.mjs
 * Renders the landing page video from scripts/showcase-stage.html.
 *
 * The stage is a pure function of time (window.render(t)), so this script steps t one frame at a time,
 * screenshots each step, and hands the frames to ffmpeg. Every run gives the same video.
 *
 *   node scripts/record-showcase.mjs                   writes assets/showcase.mp4 and assets/showcase.webm
 *   node scripts/record-showcase.mjs --stills 0,1.5,4  writes one PNG per time (seconds) to /tmp/annote-stills, no video
 *
 * Needs Playwright (resolved from any parent node_modules), Chromium installed for it, and ffmpeg on the PATH.
 */

import { chromium } from 'playwright';
import { execFileSync } from 'child_process';
import { mkdirSync, mkdtempSync, rmSync } from 'fs';
import { tmpdir } from 'os';
import { resolve, dirname, join } from 'path';
import { fileURLToPath } from 'url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const ASSETS = resolve(ROOT, 'assets');
const STAGE = `file://${ROOT}/scripts/showcase-stage.html?record`;

const W = 1920, H = 1200, FPS = 30;

const args = process.argv.slice(2);
const si = args.indexOf('--stills');
const stills = si >= 0 ? (args[si + 1] || '').split(',').map(Number).filter(Number.isFinite) : null;

const browser = await chromium.launch({ headless: true });
const page = await (await browser.newContext({ viewport: { width: W, height: H }, deviceScaleFactor: 1 })).newPage();
await page.goto(STAGE, { waitUntil: 'load' });
await page.evaluate(() => document.fonts.ready);
if (!(await page.evaluate(() => typeof window.render === 'function'))) throw new Error('stage has no render()');
const total = await page.evaluate(() => window.TOTAL);

if (stills) {
  const out = '/tmp/annote-stills';
  mkdirSync(out, { recursive: true });
  for (const t of stills) {
    await page.evaluate((x) => window.render(x), t);
    await page.screenshot({ path: `${out}/t${t.toFixed(2).padStart(5, '0')}.png` });
    console.log(`${out}/t${t.toFixed(2).padStart(5, '0')}.png`);
  }
  await browser.close();
  process.exit(0);
}

const frames = mkdtempSync(join(tmpdir(), 'annote-frames-'));
const n = Math.round(total * FPS);
console.log(`Rendering ${n} frames (${total.toFixed(2)}s at ${FPS} fps, ${W}x${H})`);
for (let f = 0; f < n; f++) {
  await page.evaluate((t) => window.render(t), f / FPS);
  await page.screenshot({ path: `${frames}/${String(f).padStart(5, '0')}.png` });
  if (f % 30 === 0) process.stdout.write(`  ${f}/${n}\r`);
}
await browser.close();

mkdirSync(ASSETS, { recursive: true });
const src = ['-y', '-v', 'error', '-framerate', String(FPS), '-i', `${frames}/%05d.png`];
try {
  console.log('\nEncoding MP4');
  execFileSync('ffmpeg', [...src, '-c:v', 'libx264', '-crf', '19', '-preset', 'slow', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', '-an', `${ASSETS}/showcase.mp4`], { stdio: 'inherit' });
  console.log('Encoding WebM');
  execFileSync('ffmpeg', [...src, '-c:v', 'libvpx-vp9', '-crf', '30', '-b:v', '0', '-row-mt', '1', '-pix_fmt', 'yuv420p', '-an', `${ASSETS}/showcase.webm`], { stdio: 'inherit' });
} finally {
  rmSync(frames, { recursive: true, force: true });
}
console.log(`Done. assets/showcase.mp4 and assets/showcase.webm, ${total.toFixed(2)}s.`);
