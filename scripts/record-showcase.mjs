/**
 * record-showcase.mjs
 * Records the Annote showcase from showcase-stage.html using Playwright.
 *
 * The stage page handles all animation logic (MacBook frame, zoom-into-notch,
 * note card, hand-off sheet). This script just captures frames and stitches video.
 *
 * Usage:  node scripts/record-showcase.mjs
 * Output: assets/showcase.webm  assets/showcase.mp4
 */

import { chromium } from 'playwright';
import { execSync }  from 'child_process';
import { mkdirSync, rmSync, existsSync } from 'fs';
import { resolve, dirname } from 'path';
import { fileURLToPath } from 'url';

const __dir  = dirname(fileURLToPath(import.meta.url));
const ROOT   = resolve(__dir, '..');
const FRAMES = resolve(ROOT, 'scripts', '_frames');
const ASSETS = resolve(ROOT, 'assets');

// Match the stage page exactly: 1600×1000 CSS px × 2 DPR = 3200×2000 output
const W   = 1600;
const H   = 1000;
const DPR = 2;
const FPS = 30;
const MS  = 1000 / FPS;

// Total duration to capture (seconds) — stage loops at 14.5s + 0.4s pause
const DURATION_S = 14.9;

async function run() {
  if (existsSync(FRAMES)) rmSync(FRAMES, { recursive: true });
  mkdirSync(FRAMES, { recursive: true });
  if (!existsSync(ASSETS)) mkdirSync(ASSETS, { recursive: true });

  const browser = await chromium.launch({
    headless: true,
    args: ['--disable-web-security', '--allow-file-access-from-files'],
  });
  const ctx = await browser.newContext({
    viewport: { width: W, height: H },
    deviceScaleFactor: DPR,
  });
  const page = await ctx.newPage();

  // Signal to the stage that we are driving time externally
  await page.addInitScript(() => { window.__recorderDriven = true; });

  // Load the stage page (which iframes the prototype)
  const stageURL = `file://${ROOT}/scripts/showcase-stage.html`;
  await page.goto(stageURL, { waitUntil: 'domcontentloaded' });

  // Wait for the iframe to load
  console.log('Waiting for iframe…');
  await page.waitForTimeout(3000);

  // Verify renderFrame is available
  const hasRender = await page.evaluate(() => typeof window.renderFrame === 'function');
  if (!hasRender) throw new Error('renderFrame not found on stage page');

  // Drive time frame-by-frame
  const totalFrames = Math.ceil(DURATION_S * FPS);
  console.log(`Capturing ${totalFrames} frames @ ${FPS}fps (${DURATION_S}s)…`);

  for (let f = 0; f < totalFrames; f++) {
    const t = f / FPS;
    // Advance the animation to exactly this timestamp
    await page.evaluate((time) => window.renderFrame(time), t);
    // Small wait for CSS transitions / DOM paint to settle
    await page.waitForTimeout(16);
    await page.screenshot({
      path: `${FRAMES}/${String(f).padStart(5,'0')}.png`,
      type: 'png',
    });
    if (f % 30 === 0) process.stdout.write(`  frame ${f}/${totalFrames} (t=${t.toFixed(2)}s)\r`);
  }
  console.log(`\nCapture complete (${totalFrames} frames).`);

  await browser.close();

  // ── ffmpeg stitch ────────────────────────────────────────────────────────
  const inp = `${FRAMES}/%05d.png`;
  const ow  = W * DPR;   // 3200
  const oh  = H * DPR;   // 2000

  console.log(`Encoding WebM…`);
  execSync(
    `ffmpeg -y -framerate ${FPS} -i "${inp}" ` +
    `-c:v libvpx-vp9 -crf 28 -b:v 0 -pix_fmt yuv420p ` +
    `-vf "scale=${ow}:${oh}" "${ASSETS}/showcase.webm"`,
    { stdio: 'inherit' }
  );

  console.log(`Encoding MP4…`);
  execSync(
    `ffmpeg -y -framerate ${FPS} -i "${inp}" ` +
    `-c:v libx264 -crf 16 -preset fast -pix_fmt yuv420p ` +
    `-vf "scale=${ow}:${oh}" "${ASSETS}/showcase.mp4"`,
    { stdio: 'inherit' }
  );

  rmSync(FRAMES, { recursive: true });

  const dur = DURATION_S.toFixed(1);
  console.log(`\nDone.`);
  console.log(`  assets/showcase.webm`);
  console.log(`  assets/showcase.mp4`);
  console.log(`  ${dur}s · ${totalFrames} frames · ${FPS}fps · ${ow}×${oh}`);
}

run().catch(e => { console.error(e); process.exit(1); });
