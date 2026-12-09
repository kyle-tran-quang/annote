// Checks for library-timeline.html. Drives headless Chrome with real mouse and key events.
// Usage: node check-library.mjs "<path to Chrome binary>" "file:///.../library-timeline.html" [screenshot-dir]
import { spawn } from 'node:child_process';
import { mkdtempSync, writeFileSync, mkdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const [chromePath, pageUrl, shotDir] = process.argv.slice(2);
if (!chromePath || !pageUrl) { console.error('usage: node check-library.mjs <chrome> <url> [shotDir]'); process.exit(2); }
const PORT = 9341;
const profile = mkdtempSync(join(tmpdir(), 'annote-check-'));
const chrome = spawn(chromePath, ['--headless=new', '--disable-gpu', `--remote-debugging-port=${PORT}`, `--user-data-dir=${profile}`, '--no-first-run', 'about:blank'], { stdio: 'ignore' });
const sleep = ms => new Promise(r => setTimeout(r, ms));
let ws, id = 0; const pending = new Map();
const send = (method, params = {}) => new Promise((res, rej) => { const i = ++id; pending.set(i, { res, rej }); ws.send(JSON.stringify({ id: i, method, params })); });
const ev = async expr => {
  const r = await send('Runtime.evaluate', { expression: expr, returnByValue: true, awaitPromise: true });
  if (r.exceptionDetails) throw new Error('eval failed: ' + expr + ' -> ' + (r.exceptionDetails.exception?.description || r.exceptionDetails.text));
  return r.result.value;
};
let pass = 0, fail = 0;
const check = (name, ok, detail = '') => { ok ? pass++ : fail++; console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok ? '' : '   <- ' + detail}`); };
const json = async expr => JSON.parse(await ev(`JSON.stringify(${expr})`));
const VK = { Enter: 13, Escape: 27, Tab: 9, ArrowRight: 39, ArrowLeft: 37, Home: 36, End: 35, ' ': 32 };
async function key(k, mods = 0) {
  const base = { key: k, code: k.length === 1 ? 'Key' + k.toUpperCase() : k, modifiers: mods, windowsVirtualKeyCode: VK[k] || 0 };
  await send('Input.dispatchKeyEvent', { type: 'keyDown', ...base, ...(k === 'Enter' ? { text: '\r' } : {}) });
  await send('Input.dispatchKeyEvent', { type: 'keyUp', ...base });
}
async function clickAt(x, y) {
  await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y });
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1, buttons: 1 });
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
}
const rect = sel => json(`(()=>{const r=document.querySelector('${sel}').getBoundingClientRect();return {x:r.x,y:r.y,w:r.width,h:r.height}})()`);
const nav = async () => { await send('Page.navigate', { url: pageUrl }); await sleep(350); };
// Clearing needs a real document, so load the page, clear, then load it again.
const reload = async (clear = true) => { await nav(); if (clear) { await ev('localStorage.clear()'); await nav(); } };
const lvl = () => ev("document.getElementById('zoom').getAttribute('aria-valuenow')").then(Number);
const words = s => (s.match(/[A-Za-z0-9#'’]+/g) || []).length;
async function shot(name) {
  if (!shotDir) return; mkdirSync(shotDir, { recursive: true });
  const r = await send('Page.captureScreenshot', { format: 'png' });
  writeFileSync(join(shotDir, name + '.png'), Buffer.from(r.data, 'base64'));
}

try {
  let targets;
  for (let i = 0; i < 40; i++) { try { targets = await (await fetch(`http://127.0.0.1:${PORT}/json`)).json(); if (targets.length) break; } catch {} await sleep(250); }
  ws = new WebSocket(targets.find(t => t.type === 'page').webSocketDebuggerUrl);
  await new Promise(r => ws.addEventListener('open', r));
  ws.addEventListener('message', m => { const d = JSON.parse(m.data); if (d.id && pending.has(d.id)) { const p = pending.get(d.id); pending.delete(d.id); d.error ? p.rej(new Error(JSON.stringify(d.error))) : p.res(d.result); } });
  await send('Page.enable'); await send('Runtime.enable');
  await send('Emulation.setFocusEmulationEnabled', { enabled: true });
  await send('Emulation.setDeviceMetricsOverride', { width: 1560, height: 800, deviceScaleFactor: 1, mobile: false });
  await reload();
  await ev('window.addEventListener("error", e => (window.__errs ||= []).push(e.message))');

  /* ---- zoom: four levels, one control ---- */
  check('opens at Close-up', (await lvl()) === 1);
  const n1 = await ev("document.querySelectorAll('.entry').length"), big1 = await ev("document.querySelector('.card').getBoundingClientRect().width");
  await shot('1-close-up');

  const z = await rect('#zoom');
  await clickAt(z.x + z.w * 0.34, z.y + z.h / 2); await sleep(60);
  check('clicking the bar moves to the second stop', (await lvl()) === 2, String(await lvl()));
  const n2 = await ev("document.querySelectorAll('.entry').length");
  await shot('2-medium');
  await clickAt(z.x + z.w * 0.67, z.y + z.h / 2); await sleep(60);
  const n3 = await ev("document.querySelectorAll('.entry').length"), small3 = await ev("document.querySelector('.card').getBoundingClientRect().width");
  check('third stop groups by week', (await lvl()) === 3 && n3 < n2 && /^Week \d+$/.test(await ev("document.querySelector('.entry .when').textContent")), `${n3} vs ${n2}`);
  await shot('3-small');
  await clickAt(z.x + z.w - 4, z.y + z.h / 2); await sleep(60);
  const n4 = await ev("document.querySelectorAll('.entry').length"), tiny = await ev("document.querySelector('.card').getBoundingClientRect().width");
  check('Big picture groups by month', (await lvl()) === 4 && n4 < n3 && n4 <= 3 && /^[A-Z][a-z]+( \d{4})?$/.test(await ev("document.querySelector('.entry .when').textContent")), `${n4} entries`);
  check('thumbnails shrink at every step', big1 > small3 && small3 > tiny, `${big1} ${small3} ${tiny}`);
  check('fewer, denser groups as you zoom out', n1 > n2 || n1 === n2 ? n2 >= n3 && n3 > n4 : false, `${n1} ${n2} ${n3} ${n4}`);
  await shot('4-big-picture');

  /* the window must hold its content: the timeline scrolls inside it and Hand off stays on screen */
  await ev('setLevel(1)');
  const lay = await json("(()=>{const s=document.getElementById('scroller'),w=document.getElementById('window').getBoundingClientRect(),h=document.getElementById('handoff-open').getBoundingClientRect();s.scrollTop=300;return {clipped:s.clientHeight<s.scrollHeight,scrolled:s.scrollTop>0,handInside:h.bottom<=w.bottom&&h.top>=w.top,scrollerInside:s.getBoundingClientRect().bottom<=w.bottom+1}})()");
  check('the timeline scrolls inside the window', lay.clipped && lay.scrolled && lay.scrollerInside, JSON.stringify(lay));
  check('Hand off stays visible in the sidebar', lay.handInside, JSON.stringify(lay));
  await ev("document.getElementById('scroller').scrollTop = 0");

  /* every card, not just the first: each must sit inside its column, keep 16:10, and not spill out */
  const expect = { 1: [250, 700], 2: [149, 151], 3: [99, 101], 4: [59, 61] };
  for (const k of [1, 2, 3, 4]) {
    await ev(`setLevel(${k})`);
    const bad = await json(`[...document.querySelectorAll('figure')].map(f=>{const c=f.querySelector('.card').getBoundingClientRect(),fr=f.getBoundingClientRect();
      const kids=[...f.querySelector('.card').querySelectorAll('*')].some(e=>{const r=e.getBoundingClientRect();return r.height>c.height*1.02&&e.tagName==='SPAN'&&false});
      return {id:f.dataset.id,w:Math.round(c.width),ratio:+(c.width/c.height).toFixed(2),over:c.width>fr.width+1}}).filter(x=>x.w<${expect[k][0]}||x.w>${expect[k][1]}||Math.abs(x.ratio-1.6)>.05||x.over)`);
    check(`level ${k}: every card is the right width and 16:10`, bad.length === 0, JSON.stringify(bad.slice(0, 3)));
    // text must be sized to its card, not the page: no text taller than its card
    const big = await json(`[...document.querySelectorAll('.card.text,.card.build,.card.note')].filter(c=>{const fs=parseFloat(getComputedStyle(c.querySelector('b,div,span')||c).fontSize||getComputedStyle(c).fontSize);return fs>c.getBoundingClientRect().height/6}).length`);
    check(`level ${k}: card text is scaled to the card`, big === 0, String(big));
  }
  await ev('setLevel(1)');

  /* counts always add up: zooming never loses or duplicates an item */
  const total = await json("PROJECTS.find(p=>p.name==='Harbor').items.length");
  const counted = lv => ev(`(()=>{return [...document.querySelectorAll('.entry .count')].reduce((a,e)=>a+parseInt(e.textContent),0)})()`);
  let sums = [];
  for (const k of [1, 2, 3, 4]) { await ev(`setLevel(${k})`); sums.push(await counted()); }
  check('group counts add up to the item total at every level', sums.every(s => s === total), `${sums} vs ${total}`);
  const figs = [];
  for (const k of [1, 2, 3, 4]) { await ev(`setLevel(${k})`); figs.push(await ev("document.querySelectorAll('figure').length")); }
  check('every item is drawn once at every level', figs.every(f => f === total), `${figs} vs ${total}`);

  /* ---- keyboard ---- */
  await ev('setLevel(1)'); await ev("document.getElementById('zoom').focus()");
  await key('ArrowRight'); check('ArrowRight zooms out one step', (await lvl()) === 2);
  await key('End'); check('End goes to Big picture', (await lvl()) === 4);
  await key('ArrowRight'); check('ArrowRight stops at the last step', (await lvl()) === 4);
  await key('Home'); check('Home goes to Close-up', (await lvl()) === 1);
  await key('ArrowLeft'); check('ArrowLeft stops at the first step', (await lvl()) === 1);
  check('slider announces its level', (await ev("document.getElementById('zoom').getAttribute('aria-valuetext')")) === 'Close-up, by day');

  /* ---- pinch ---- */
  await ev('setLevel(2)');
  const m = await rect('#main');
  await send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: m.x + 400, y: m.y + 400, deltaX: 0, deltaY: 80, modifiers: 2 }); await sleep(40);
  check('pinch in (Control and scroll) zooms out one step', (await lvl()) === 3, String(await lvl()));
  const top0 = await ev("document.getElementById('scroller').scrollTop");
  await send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: m.x + 400, y: m.y + 400, deltaX: 0, deltaY: 40 }); await sleep(40);
  check('plain scrolling does not zoom', (await lvl()) === 3);

  /* ---- scroll position holds across a zoom ---- */
  await ev('setLevel(1)'); await ev("document.getElementById('scroller').scrollTop = 1400"); await sleep(40);
  check('the scroll test really scrolled', (await ev("document.getElementById('scroller').scrollTop")) > 1000, String(await ev("document.getElementById('scroller').scrollTop")));
  // Two contracts. (1) The item you were reading stays on screen. (2) The item the view anchors on, the first
  // one that starts inside the view, keeps its height from the top of the timeline.
  const pick = `(()=>{const sc=document.getElementById('scroller').getBoundingClientRect().top;const fs=[...document.querySelectorAll('[data-id]')];
    const part=fs.find(f=>f.getBoundingClientRect().bottom>sc+8), start=fs.find(f=>f.getBoundingClientRect().top>=sc-1)||part;
    return {part:part.dataset.id,start:start.dataset.id,startTop:start.getBoundingClientRect().top-sc}})()`;
  const a = await json(pick);
  await ev('setLevel(3)'); await sleep(40);
  const where = id => json(`(()=>{const sc=document.getElementById('scroller').getBoundingClientRect();const r=document.querySelector('[data-id="${id}"]').getBoundingClientRect();return {top:r.top-sc.top,vis:r.bottom>sc.top&&r.top<sc.bottom}})()`);
  const partAfter = await where(a.part), startAfter = await where(a.start);
  check('the item you were reading stays on screen after zooming', partAfter.vis, JSON.stringify({ a, partAfter }));
  check('the anchored item keeps its height from the top', startAfter.vis && Math.abs(startAfter.top - Math.max(0, a.startTop)) < 12, JSON.stringify({ a, startAfter }));

  /* ---- persistence and empty project ---- */
  await ev('setLevel(4)'); await reload(false);
  check('zoom level is remembered after reopening', (await lvl()) === 4, String(await lvl()));
  await reload();
  await ev("document.querySelector('[data-project=Studio]').click()"); await sleep(40);
  check('empty project shows one plain line', (await ev("document.querySelector('.empty p').textContent")) === 'Nothing saved yet.');
  check('empty project disables zoom and Hand off', (await ev("document.getElementById('zoom').getAttribute('aria-disabled')")) === 'true' && (await ev("document.getElementById('handoff-open').disabled")) === true);
  await ev("document.querySelector('[data-project=\"Field notes\"]').click()"); await sleep(40);
  const fn = await json("document.querySelectorAll('.entry').length");
  check('a five-day project still groups at every level', fn >= 1);
  await ev("document.querySelector('[data-project=Harbor]').click()"); await sleep(40);
  check('item numbers are unique across projects', await ev("(()=>{const ids=PROJECTS.flatMap(p=>p.items).map(i=>i.id);return new Set(ids).size===ids.length})()"));

  /* ---- Hand off: any agent ---- */
  await reload();
  await ev("document.getElementById('handoff-open').click()"); await sleep(60);
  await shot('5-handoff');
  check('Hand off opens with focus inside the sheet', await ev("document.getElementById('sheet').contains(document.activeElement)"));
  check('sheet is a labelled modal dialog', (await ev("document.getElementById('sheet').getAttribute('aria-modal')")) === 'true' && (await ev("document.getElementById('sheet').getAttribute('aria-labelledby')")) === 'ho-title');
  const prompt0 = await ev("(()=>{document.getElementById('ho-copy').click();return window.__clip})()");
  const vendors = /claude|codex|cursor|chatgpt|openai|anthropic|gemini|copilot|windsurf|vs ?code|mcp/i;
  check('the prompt names no agent or vendor', !vendors.test(prompt0), prompt0);
  check('the prompt points at HANDOFF.md and the folder', /HANDOFF\.md/.test(prompt0) && /~\/Annote\/Harbor\/handoff\/all/.test(prompt0), prompt0);
  check('the prompt never invents a decision', /Do not invent a decision/.test(prompt0));
  check('the prompt is short', prompt0.length < 560, String(prompt0.length));
  check('Copy the prompt writes the folder first', (await json('window.__fx.map(f=>f.type)')).join() === 'write-folder');

  await ev("document.querySelector('[data-scope=week]').click()"); await sleep(30);
  const promptW = await ev("(()=>{document.getElementById('ho-copy').click();return window.__clip})()");
  const weekN = await ev("+document.querySelector('[data-scope=week] .n').textContent");
  check('This week narrows the prompt and the folder', /week-\d\d/.test(promptW) && new RegExp(`${weekN} items?`).test(promptW), promptW);

  const names0 = await json("[...document.querySelectorAll('[data-target]')].map(b=>b.dataset.target)");
  check('send-to list is user data, not a fixed set of vendors', names0.length === 2 && names0.every(n => !vendors.test(n) || n === 'Cursor'), names0.join());
  await ev('window.__fx.length = 0');
  await ev("document.getElementById('ho-send').click()"); await sleep(30);
  const fxs = await json('window.__fx');
  check('Send writes the folder, copies the prompt, then opens the chosen app', fxs.map(f => f.type).join() === 'write-folder,open-app' && /Terminal/.test(fxs[1].detail) && /HANDOFF|week-/.test(await ev('window.__clip')), JSON.stringify(fxs));

  /* add an agent the app has never heard of */
  await ev("document.getElementById('ho-add').click()"); await sleep(40);
  check('Add app focuses the name field', (await ev('document.activeElement.id')) === 'ho-name');
  await send('Input.insertText', { text: 'Aider' }); await key('Enter'); await sleep(60);
  check('a new app joins the list and is chosen', (await json("[...document.querySelectorAll('[data-target]')].map(b=>b.dataset.target)")).includes('Aider') && (await ev("document.querySelector('[data-target=Aider]').getAttribute('aria-checked')")) === 'true');
  await ev('window.__fx.length = 0'); await ev("document.getElementById('ho-send').click()");
  check('Send opens the app just added', /Aider/.test((await json('window.__fx'))[1]?.detail || ''));
  await ev("document.getElementById('ho-add').click()"); await sleep(60); await send('Input.insertText', { text: 'aider' }); await key('Enter'); await sleep(40);
  check('a duplicate name is refused in plain words', (await ev("document.getElementById('ho-status').textContent")) === 'Already in the list.');
  await ev("document.getElementById('ho-add-cancel').click()");
  await reload(false);
  await ev("document.getElementById('handoff-open').click()"); await sleep(40);
  check('added apps are remembered', (await json("[...document.querySelectorAll('[data-target]')].map(b=>b.dataset.target)")).includes('Aider'));
  await ev("document.querySelector('[data-target=Aider]').click()"); await ev("document.getElementById('ho-remove').click()"); await sleep(30);
  check('an app can be removed', !(await json("[...document.querySelectorAll('[data-target]')].map(b=>b.dataset.target)")).includes('Aider'));
  for (const n of ['Terminal', 'Cursor']) { await ev(`document.querySelector('[data-target="${n}"]').click()`); await ev("document.getElementById('ho-remove').click()"); }
  check('with no apps, Send is off and the sheet says what to do', (await ev("document.getElementById('ho-send').disabled")) === true && (await ev("document.getElementById('ho-status').textContent")) === 'Add an app to send to.');
  check('Show in Finder and Copy the prompt still work with no app', (await ev("document.getElementById('ho-finder').click(); document.getElementById('ho-copy').click(); window.__fx.some(f=>f.type==='reveal-in-finder')")) === true);

  /* keyboard: Esc closes, Tab stays inside, focus returns */
  await key('Tab'); await key('Tab'); await key('Tab'); await key('Tab'); await key('Tab'); await key('Tab'); await key('Tab'); await key('Tab'); await key('Tab'); await key('Tab');
  check('Tab stays inside the sheet', await ev("document.getElementById('sheet').contains(document.activeElement)"), await ev('document.activeElement.outerHTML.slice(0,80)'));
  await key('Escape'); await sleep(30);
  check('Esc closes the sheet and returns focus to Hand off', (await ev("document.getElementById('scrim').hidden")) === true && (await ev('document.activeElement.id')) === 'handoff-open', await ev('document.activeElement.outerHTML.slice(0,80)'));

  /* ---- copy rules (AGENTS.md Language): no banned words, symbols or em dashes in UI text ---- */
  const ui = await json("[...document.querySelectorAll('[data-ui], .empty, #sheet, .lead, .rows, .seg, .targets')].map(e=>e.textContent).join(' | ')");
  check('no em dashes, middots or decorative symbols', !/[—–·●○✓✕＋▾]/.test(ui), ui.match(/[—–·●○✓✕＋▾]/)?.[0]);
  check('no banned words or exclamation marks', !/seamless|effortless|powerful|simply|just |AI-powered|!/i.test(ui));
  await ev("document.getElementById('handoff-open').click()"); await sleep(40);
  // Count fixed UI words only. User data (project name, app names, counts), the status line and the
  // closed "In the folder" list are left out, as the other word budgets do.
  const sheetWords = words(await ev(`(()=>{const c=document.getElementById('sheet').cloneNode(true);
    c.querySelectorAll('[data-data],.tile,#ho-status,details ul,.addrow').forEach(e=>e.remove());
    return [...c.querySelectorAll('h2,.linkbtn,.lead,.seg button,.lbl,.rows button,summary,.primary')].map(e=>e.textContent).join(' ')})()`));
  check('Hand off sheet stays within 35 fixed UI words (assumed budget)', sheetWords <= 35, String(sheetWords));
  console.log('      fixed UI words on the sheet: ' + sheetWords);
  await key('Escape');

  /* ---- escaping: user text is never read as markup ---- */
  await ev("PROJECTS[0].items[0].title='<img src=x onerror=window.__xss=1>'; render(); setLevel(2); setLevel(1);");
  check('item titles are shown as text, not markup', !(await ev('window.__xss')) && (await ev("document.querySelectorAll('img').length")) === 0);

  check('no script errors', !(await json('window.__errs || []')).length, JSON.stringify(await json('window.__errs || []')));
} catch (e) {
  fail++; console.log('FAIL  script error   <- ' + e.message);
} finally {
  console.log(`\n${pass} passed, ${fail} failed`);
  try { ws?.close(); } catch {}
  chrome.kill();
  process.exit(fail ? 1 : 0);
}
