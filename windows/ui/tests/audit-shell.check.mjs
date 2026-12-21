// Area D2 audit: first run, notice window, main.tsx routing, bridges. Findings go to .audit/d2/findings.json.
//   cd windows/ui && npx vite build --outDir dist-d2 --emptyOutDir && $env:DIST_DIR="dist-d2"; node tests/audit-shell.check.mjs
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { launchChrome, startServer } from "./cdp.mjs";

const UI = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const DIST = process.env.DIST_DIR ? resolve(UI, process.env.DIST_DIR) : join(UI, "dist");
const OUT = join(UI, ".audit", "d2");
mkdirSync(OUT, { recursive: true });
const S = JSON.parse(readFileSync(join(UI, "src", "words.json"), "utf8")).strings;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const findings = [];
const seen = new Set();
function report(sev, where, desc) {
  const key = `${where}|${desc}`;
  if (seen.has(key)) return;
  seen.add(key);
  findings.push({ sev, where, desc });
}

// Sizes: Mac FirstRun.size(for:) (Sources/AnnoteApp/Settings/FirstRun.swift) except allow/try/notice, which need 270/256/216 high on Windows. No Windows window for #firstrun or #notice exists in shell.rs yet.
const SURFACES = [
  { id: "fr-welcome", hash: "#firstrun", step: "welcome", w: 560, h: 624 },
  { id: "fr-allow", hash: "#firstrun", step: "allow", w: 380, h: 270 },
  { id: "fr-model", hash: "#firstrun", step: "model", w: 380, h: 340 },
  { id: "fr-try", hash: "#firstrun", step: "try", w: 380, h: 256 },
  { id: "notice", hash: "#notice", w: 380, h: 216 },
  { id: "notice-long", hash: "#notice", w: 380, h: 216, notice: "x ".repeat(120).trim() + " Pick a different shortcut. " + "Long words ".repeat(20) },
];
const NEXT = { welcome: "start", allow: "continue-allow", model: "continue-model" };
const ORDER = ["welcome", "allow", "model", "try"];

const CONTRAST = String.raw`(() => {
  const p = (c) => { const m = c.match(/[\d.]+/g).map(Number); return { r: m[0], g: m[1], b: m[2], a: m.length > 3 ? m[3] : 1 }; };
  const over = (f, b) => ({ r: f.r * f.a + b.r * (1 - f.a), g: f.g * f.a + b.g * (1 - f.a), b: f.b * f.a + b.b * (1 - f.a), a: 1 });
  const lum = (c) => { const f = (v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }; return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b); };
  const bgOf = (el) => { const st = []; for (let e = el; e; e = e.parentElement) { const c = p(getComputedStyle(e).backgroundColor); if (c.a > 0) st.push(c); if (c.a === 1) break; } let b = { r: 255, g: 255, b: 255, a: 1 }; for (const c of st.reverse()) b = over(c, b); return b; };
  const bad = [];
  for (const el of document.querySelectorAll("body *")) {
    if (![...el.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim())) continue;
    const cs = getComputedStyle(el); const bg = bgOf(el); const fg = over(p(cs.color), bg);
    const a = lum(fg), b = lum(bg); const cr = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
    const big = parseFloat(cs.fontSize) >= 24 || (parseFloat(cs.fontSize) >= 18.66 && +cs.fontWeight >= 700);
    if (cr < (big ? 3 : 4.5)) bad.push((el.className || el.tagName) + " " + cr.toFixed(2) + " '" + el.textContent.trim().slice(0, 18) + "'");
  }
  return bad;
})()`;

const PAGE_CHECKS = String.raw`(() => {
  const out = {};
  const page = document.querySelector(".firstrun-page, .notice-page");
  out.docOverflow = document.documentElement.scrollWidth > innerWidth + 1 || document.documentElement.scrollHeight > innerHeight + 1;
  out.docSize = [document.documentElement.scrollWidth, document.documentElement.scrollHeight, innerWidth, innerHeight];
  out.clipped = page ? page.scrollHeight > page.clientHeight + 1 || page.scrollWidth > page.clientWidth + 1 : null;
  out.need = page ? [page.scrollWidth, page.scrollHeight] : null;
  out.outside = [...document.querySelectorAll("body *")].filter((e) => { const r = e.getBoundingClientRect(); return r.width && (r.right > innerWidth + 1 || r.bottom > innerHeight + 1 || r.left < -1 || r.top < -1); }).map((e) => (e.className || e.tagName).toString().slice(0, 30));
  const btns = [...document.querySelectorAll("button, a[href], input, select, textarea, [tabindex]")];
  out.unnamed = btns.filter((b) => !(b.getAttribute("aria-label") || b.textContent || "").trim()).map((b) => b.tagName);
  out.small = btns.filter((b) => { const r = b.getBoundingClientRect(); return r.width < 24 || r.height < 24; }).map((b) => b.textContent.trim().slice(0, 20) + " " + Math.round(b.getBoundingClientRect().width) + "x" + Math.round(b.getBoundingClientRect().height));
  out.h1 = document.querySelectorAll("h1").length;
  out.lang = document.documentElement.lang;
  out.title = document.title;
  out.bodyMargin = getComputedStyle(document.body).marginLeft;
  out.words = (page ? page.innerText : "").split(/\s+/).filter(Boolean).length;
  out.text = page ? page.innerText : "";
  return out;
})()`;

async function main() {
  if (!existsSync(join(DIST, "index.html"))) throw new Error(`dist not found at ${DIST}: build first`);
  const server = await startServer(DIST);
  const chrome = await launchChrome();
  const session = chrome.session;
  const problems = session.collectProblems();
  await session.send("Emulation.setFocusEmulationEnabled", { enabled: true });
  let n = 0;
  const load = async (hash) => { await chrome.navigate(`${server.url}/?r=${++n}${hash}`); await sleep(120); };
  const seed = async (partial) => { await session.evaluate(`window.__annote.setState({ ...window.__annote.getState(), ...${JSON.stringify(partial)} })`); await sleep(60); };
  const click = async (id) => { await session.click(`[data-testid="firstrun-btn-${id}"]`); await sleep(80); };
  async function open(sf) {
    await load(sf.hash);
    if (sf.notice) await seed({ hotkeyNotice: sf.notice });
    if (sf.step) for (const st of ORDER) { if (st === sf.step || (st === "model" && sf.step === "try")) { if (sf.step === "try") { await session.pressKey("Tab", { code: "Tab", modifiers: 8 }); await session.pressKey("Enter", { code: "Enter", text: "\r" }); await sleep(80); } break; } await session.pressKey("Enter", { code: "Enter", text: "\r" }); await sleep(80); }
  }
  try {
    // ---- Matrix: every surface, DPR 1/1.5/2, light and dark ----
    for (const sf of SURFACES) {
      for (const dpr of [1, 1.5, 2]) {
        for (const scheme of ["light", "dark"]) {
          const where = `${sf.id} dpr${dpr} ${scheme}`;
          await session.setWindowSize(sf.w, sf.h, dpr);
          await session.setMediaColorScheme(scheme);
          await open(sf);
          const before = problems.length;
          const r = await session.evaluate(PAGE_CHECKS);
          if (problems.length > before) report("P1", where, `console problem: ${JSON.stringify(problems.slice(before))}`);
          if (r.docOverflow) report("P2", where, `document scrolls: ${r.docSize}, body margin ${r.bodyMargin}`);
          if (r.clipped) report("P2", where, `content clipped by overflow:hidden at ${sf.w}x${sf.h}: needs ${r.need} (footer or message cut off)`);
          if (r.outside.length) report("P2", where, `outside the window: ${r.outside.slice(0, 4)}`);
          if (r.unnamed.length) report("P2", where, `unnamed controls: ${r.unnamed}`);
          if (r.small.length) report("P3", where, `hit target under 24px: ${r.small}`);
          const bad = await session.evaluate(CONTRAST);
          if (bad.length) report("P1", where, `contrast under AA: ${bad.slice(0, 4).join("; ")}`);
          const f0 = await session.evaluate(`document.activeElement !== document.body`);
          if (!f0) report("P2", where, "no control has focus on open");
          const f = await session.evaluate(`(() => { const e = document.activeElement; e.matches(":focus-visible"); if (!e || e === document.body) return null; const c = getComputedStyle(e); return { tag: e.tagName, ring: (c.outlineStyle !== "none" && parseFloat(c.outlineWidth) > 0) || c.boxShadow !== "none" }; })()`);
          if (!f) report("P2", where, "no control has focus");
          else if (!f.ring) report("P2", where, "focused control has no visible focus ring");
          if (dpr !== 1.5) await session.screenshot(join(OUT, `${sf.id}-${dpr}-${scheme}.png`));
        }
      }
    }
    // ---- Content: word budgets, Mac wording, keys that reach the page ----
    const MAC = /\b(mac|macos|macbook|system settings|notch|screen recording|speech recognition|cmd|command key|finder|dock)\b|\u2318|\u2325/i;
    const used = new Set();
    for (const f of ["firstrun/FirstRunApp.tsx", "notice/NoticeApp.tsx"]) for (const m of readFileSync(join(UI, "src", f), "utf8").matchAll(/\bw\("([^"]+)"\)/g)) used.add(m[1]);
    for (const k of used) if (MAC.test(S[k] || "")) report("P1", `words.json ${k}`, `Mac wording reaches the page: "${S[k]}"`);
    const extra = ["welcome_video_label", "open_system_settings", "perm_screen_why", "perm_voice_why"].filter((k) => MAC.test(S[k] || "") && !used.has(k));
    if (extra.length) report("P3", "words.json", `Mac wording in keys not reaching these pages yet (fix before use): ${extra}`);
    await session.setWindowSize(560, 624, 1);
    for (const [step, budget] of [["welcome", 70], ["model", 42]]) {
      await open({ hash: "#firstrun", step });
      const r = await session.evaluate(PAGE_CHECKS);
      if (r.words > budget) report("P2", `fr-${step}`, `${r.words} words, budget ${budget}`);
      if (MAC.test(r.text)) report("P1", `fr-${step}`, `Mac wording in visible text: ${r.text.match(MAC)[0]}`);
      if (r.h1 !== 1) report("P3", `fr-${step}`, `${r.h1} h1 elements`);
    }
    // Permissions: the buttons only show when a permission is not granted. The page keeps this in local state that starts granted and no state field feeds it.
    await open({ hash: "#firstrun", step: "allow" });
    const perm = await session.evaluate(`({ buttons: document.querySelectorAll('[data-testid^="firstrun-btn-allow-"]').length, sent: window.__annote.sent.length })`);
    if (perm.buttons === 0) report("P1", "fr-allow", "permission buttons never render: both rows start granted (local state) and send no command; UiState has no first-run field");
    // Video: the page has none.
    await open({ hash: "#firstrun", step: "welcome" });
    const vid = await session.evaluate(`({ video: document.querySelectorAll("video").length, img: document.querySelectorAll("img").length })`);
    if (!vid.video) report("P3", "fr-welcome", "no demo video element (words.json welcome_video_label unused). Not a defect while the asset does not exist");
    // Keyboard flow: Tab to the primary button, Enter goes on, focus must not fall to body.
    await open({ hash: "#firstrun", step: "welcome" });
    await session.pressKey("Enter", { code: "Enter", text: "\r" });
    await sleep(80);
    const kf = await session.evaluate(`({ step: !!document.querySelector('[data-testid="firstrun-step-allow"]'), active: document.activeElement === document.body ? "body" : document.activeElement.tagName })`);
    if (!kf.step) report("P2", "fr-welcome", "Enter on the opening step does not advance");
    else if (kf.active === "body") report("P2", "fr-allow", "after the step changes focus is lost to <body>: keyboard users must Tab again and screen readers hear nothing");
    await session.pressKey("Escape", { code: "Escape" });
    // Notice: Close, long message, ms-settings button wording
    await session.setWindowSize(380, 216, 1);
    await open(SURFACES[4]);
    await session.evaluate(`window.__closed = 0; window.close = () => { window.__closed++; }; window.__opened = []; window.open = (u) => { window.__opened.push(u); }`);
    await session.click('[data-testid="notice-btn-close"]');
    // The old button called window.open("ms-settings:keyboard"), which a Tauri webview does not hand to Windows. A shortcut another app holds gets no settings button (AGENTS.md), so it was removed.
    if (await session.evaluate(`!!document.querySelector('[data-testid="notice-btn-settings-ms"]')`)) report("P2", "notice", "a Keyboard Shortcuts button is back: Windows has no page for another app's shortcut");
    const nb = await session.evaluate(`({ closed: window.__closed, sent: window.__annote.sent.map((c) => c.type), opened: window.__opened })`);
    if (nb.closed !== 1 || nb.sent.filter((t) => t === "closeHotkeyNotice").length !== 1) report("P2", "notice", `Close: closed ${nb.closed} times, sent ${nb.sent}`);
    if (nb.opened.length) report("P2", "notice", `the notice opened ${nb.opened} from the page`);
    // ---- Routing ----
    for (const [hash, expect] of [["#island", "island"], ["#library", "lib"], ["#firstrun", "firstrun-page"], ["#notice", "notice-page"], ["", "lib"], ["#nonsense", "lib"], ["#lab", "lab"]]) {
      await load(hash);
      const got = await session.evaluate(`document.querySelector('[data-testid="${expect}"], .${expect}, [class*="${expect}"]') ? 1 : 0`);
      if (!got) report("P2", `route ${hash || "(empty)"}`, `expected ${expect}, root: ${await session.evaluate(`document.getElementById("root").innerHTML.slice(0, 80)`)}`);
    }
    await load("#firstrun");
    await session.evaluate(`location.hash = "#notice"`); await sleep(120);
    if (!(await session.evaluate(`!!document.querySelector('[data-testid="notice-page"]')`))) report("P2", "routing", "hashchange does not swap the page");
    // ---- Render error: must not leave a blank transparent window ----
    await load("#island");
    await session.evaluate(`window.__annote.setState({ ...window.__annote.getState(), view: null })`); await sleep(100);
    const blank = await session.evaluate(`document.getElementById("root").innerHTML === ""`);
    if (blank) report("P1", "main.tsx", "a thrown render error unmounts the whole tree: empty root on a transparent window, no ErrorBoundary, no recovery");
    // ---- Hooks in the production bundle ----
    const hooks = await session.evaluate(`({ annote: typeof window.__annote, lib: typeof window.__annoteLib })`);
    report("P3", "bundle", `window.__annote is ${hooks.annote} and window.__annoteLib is ${hooks.lib} in this production build (only set outside Tauri; #lab ProtoLab also ships)`);
    // ---- Reduced motion, forced colors, scheme at runtime ----
    await open(SURFACES[0]);
    await session.setMediaReducedMotion(true);
    const anim = await session.evaluate(`[...document.querySelectorAll("*")].filter((e) => parseFloat(getComputedStyle(e).transitionDuration) > 0).length`);
    if (anim) report("P3", "firstrun", `${anim} element(s) keep a transition under prefers-reduced-motion (firstrun.css .firstrun-btn 0.15s)`);
    await session.setMediaReducedMotion(false);
    const before = await session.evaluate(`getComputedStyle(document.querySelector(".firstrun-page")).backgroundColor`);
    await session.setMediaColorScheme("light");
    const after = await session.evaluate(`getComputedStyle(document.querySelector(".firstrun-page")).backgroundColor`);
    if (before === after) report("P3", "firstrun/notice", "pages ignore the system light scheme (fixed dark surface); the Library and Mac window follow it");
    // ---- Bridge inside a fake Tauri: failures, listener cleanup, stale replies ----
    const EMPTY = await session.evaluate(`window.__annote.getState()`);
    const FAKE = `(() => { const st = ${JSON.stringify(EMPTY)}; window.__st = st; window.__calls = []; window.__cbs = {}; window.__ids = 0; window.__held = []; window.__unreg = 0; window.__mode = "ok";
      window.__TAURI_INTERNALS__ = { transformCallback: (cb) => { const id = ++window.__ids; window.__cbs[id] = cb; return id; }, unregisterCallback: () => { window.__unreg++; },
        invoke: (c, a) => { window.__calls.push({ c, event: a && a.event, id: a && a.eventId });
          if (c === "plugin:event|listen") { (window.__ls = window.__ls || {})[a.event] = a.handler; return Promise.resolve(++window.__ids); }
          if (c === "app_command" && window.__mode === "fail") return Promise.reject("boom");
          if (c === "app_command" && window.__mode === "hold") return new Promise((res) => window.__held.push(res));
          if (c === "app_state" && window.__mode === "fail") return Promise.reject("boom");
          if (c === "app_state" && window.__stateDelay) return new Promise((res) => setTimeout(() => res(JSON.stringify(window.__st)), window.__stateDelay));
          return Promise.resolve(JSON.stringify(window.__st)); } }; })()`;
    const hookId = (await session.send("Page.addScriptToEvaluateOnNewDocument", { source: FAKE })).identifier;
    const tauriLoad = async (hash) => { await session.send("Page.navigate", { url: `${server.url}/?t=${++n}${hash}` }); await sleep(400); };
    await tauriLoad("#island");
    const mark = problems.length;
    await session.evaluate(`window.__mode = "fail"`);
    await session.click('[data-testid="island"]'); await sleep(150);
    if (problems.length > mark) report("P1", "useAppState/appBridge", `invoke rejection leaves an unhandled error: ${JSON.stringify(problems.slice(mark)).slice(0, 160)}`);
    await session.evaluate(`window.__mode = "hold"`);
    await session.click('[data-testid="island"]'); await sleep(100);
    await session.evaluate(`window.__cbs[window.__ls["app://state"]]({ payload: JSON.stringify({ ...window.__st, view: { kind: "panel" } }) })`); await sleep(100);
    await session.evaluate(`window.__held.forEach((r) => r(JSON.stringify(window.__st)))`); await sleep(120);
    const view = await session.evaluate(`document.querySelector('[data-testid="island"]')?.getAttribute("data-view") ?? "none"`);
    if (view !== "panel") report("P1", "useAppState.ts", `a late reply to an older command overwrote a newer pushed state (view ${view}, expected panel)`);
    await session.evaluate(`location.hash = "#notice"`); await sleep(150);
    // The notice page is still mounted and listens to app://state itself, so exactly one listener is alive. The island's must be gone.
    const lc = await session.evaluate(`({ listen: window.__calls.filter((x) => x.c === "plugin:event|listen").length, unlisten: window.__calls.filter((x) => x.c === "plugin:event|unlisten").length, unreg: window.__unreg })`);
    if (lc.listen - lc.unlisten !== 1 || lc.unreg < lc.unlisten) report("P2", "appBridge.ts", `listeners leak on unmount: ${JSON.stringify(lc)}`);
    // Startup: with the backend state held back, the island draws nothing. When it arrives, the island is drawn.
    await session.send("Page.addScriptToEvaluateOnNewDocument", { source: "window.__stateDelay = 700;" });
    await tauriLoad("#island");
    const early = await session.evaluate(`document.querySelector('[data-testid="island"], [data-testid="island-hidden"]') ? "island shown before backend state" : "none"`);
    if (early !== "none") report("P3", "useAppState.ts", `startup: ${early} (initial state is emptyUiState; backend state arrives one invoke later)`);
    await sleep(900);
    const late = await session.evaluate(`document.querySelector('[data-testid="island"], [data-testid="island-hidden"]') ? "shown" : "none"`);
    if (late !== "shown") report("P1", "useAppState.ts", "island never drawn after the backend state arrived");
    await session.send("Page.removeScriptToEvaluateOnNewDocument", { identifier: hookId });
  } finally {
    mkdirSync(OUT, { recursive: true });
    writeFileSync(join(OUT, "findings.json"), JSON.stringify(findings, null, 2));
    await chrome.close();
    await server.close();
  }
  for (const f of findings) console.log(`${f.sev} [${f.where}] ${f.desc}`);
  console.log(`\n${findings.length} finding(s)`);
  process.exit(findings.length ? 1 : 0);
}
main().catch((e) => { console.error(e); process.exit(2); });


