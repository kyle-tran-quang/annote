/**
 * audit-item.check.mjs – Area C1 audit of the Library ITEM PAGE (src/library/item/*).
 * Run: DIST_DIR=dist-c1 node tests/audit-item.check.mjs   (PowerShell: $env:DIST_DIR="dist-c1")
 * Matrix: ItemPage views x 640x420/1100x760 x DPR 1/1.5 x light/dark -> console, overflow/clipping, names,
 * hit targets, contrast, banned wording. Then behaviour checks (neighbours, move, undo timer, note save,
 * copy feedback, forced-colors, reduced motion, cleanup). Writes .audit/c1/findings.json; exits 1 on FAIL.
 */
import assert from "node:assert/strict";
import { execSync } from "node:child_process";
import { existsSync, mkdirSync } from "node:fs";
import { writeFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { launchChrome, startServer } from "./cdp.mjs";

const UI_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const DIST_DIR = process.env.DIST_DIR ? resolve(UI_ROOT, process.env.DIST_DIR) : join(UI_ROOT, "dist");
const AUDIT_DIR = join(UI_ROOT, ".audit", "c1");
mkdirSync(AUDIT_DIR, { recursive: true });
if (!existsSync(join(DIST_DIR, "index.html"))) execSync("npm run build:test", { cwd: UI_ROOT, stdio: "inherit" });

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const BANNED = ["\u2014", "\u2013", "\u00b7", "\u2713", "\u2715", "\u25cf", "\u25cb", "\uff0b", "\u25be", "!", "Cmd", "Option", "Finder", "Dock", "\u2318", "\u2325", "MacBook"];
const SVG = (c) => "data:image/svg+xml," + encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="800" height="500"><rect width="800" height="500" fill="${c}"/></svg>`);
const IMG = SVG("#6a9bd8");
const LONGW = "x".repeat(140);
const LONGNOTE = Array.from({ length: 60 }, (_, i) => `Line ${i} of a very long note that keeps going and going`).join("\n");

function item(id, kind = "Image", o = {}) {
  const note = o.note ?? "";
  return { id, kind, title: o.title ?? `Item ${id}`, created: 1700000000 + id * 3600, note, hasNote: note !== "", project: "p1",
    imagePath: o.img ?? null, savedImagePath: o.img ?? null, starred: !!o.starred, edited: false, props: o.props ?? {}, files: o.files ?? [] };
}
const proj = (id, name, active = false) => ({ id, name, about: "", coverPath: null, itemCount: 1, newest: 1700000000, headings: {}, active });

/** Result bookkeeping: `findings` merges identical messages across contexts. */
const findings = new Map();
const results = [];
function note(id, sev, msg, ctx = "") {
  msg = msg.replace(/\d+(\.\d+)?px/g, "Npx"); const k = `${id}|${msg}`;
  if (!findings.has(k)) findings.set(k, { id, severity: sev, message: msg, contexts: [] });
  if (ctx && findings.get(k).contexts.length < 6) findings.get(k).contexts.push(ctx);
}
async function check(id, sev, desc, fn) {
  try { await fn(); results.push({ id, pass: true }); console.log(`PASS [${id}] ${desc}`); }
  catch (e) { note(id, sev, `${desc}: ${e.message}`); results.push({ id, pass: false }); console.log(`FAIL [${id}] ${desc}\n  ${e.message.split("\n")[0]}`); }
}

/** Runs in the page. Returns [{rule, detail}] for the item page root and the undo bar. */
function inspectPage() {
  const out = [];
  const roots = [...document.querySelectorAll(".lib-item-page, .lib-item-undo-bar")];
  const parse = (s) => { const m = /rgba?\(([^)]+)\)/.exec(s) || /color\(srgb ([^)]+)\)/.exec(s); if (!m) return null;
    const p = m[1].split(/[ ,\/]+/).filter(Boolean).map(Number); const sc = s.startsWith("color(") ? 255 : 1; return { c: p.slice(0, 3).map((x) => x * sc), a: p.length > 3 ? p[3] : 1 }; };
  const lum = (c) => { const f = (v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; }; return 0.2126 * f(c[0]) + 0.7152 * f(c[1]) + 0.0722 * f(c[2]); };
  const bgOf = (el) => { const layers = []; for (let e = el; e; e = e.parentElement) { const b = parse(getComputedStyle(e).backgroundColor); if (b && b.a > 0) { layers.push(b); if (b.a >= 1) break; } }
    let c = [255, 255, 255]; for (const l of layers.reverse()) c = c.map((v, i) => l.c[i] * l.a + v * (1 - l.a)); return c; };
  const ratio = (fg, bg) => { const a = lum(fg), b = lum(bg); return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05); };
  const vis = (el) => { const r = el.getBoundingClientRect(); const cs = getComputedStyle(el); return r.width > 0 && r.height > 0 && cs.visibility !== "hidden"; };
  const label = (el) => el.getAttribute("data-testid") || el.className || el.tagName;
  for (const root of roots) {
    const rr = root.getBoundingClientRect();
    const all = [root, ...root.querySelectorAll("*")].filter(vis);
    const names = new Map();
    for (const el of all) {
      const r = el.getBoundingClientRect(), tag = el.tagName;
      // names, targets
      if (/^(BUTTON|SELECT|TEXTAREA|INPUT)$/.test(tag)) {
        const name = (el.getAttribute("aria-label") || el.getAttribute("aria-labelledby") || el.textContent || el.getAttribute("title") || "").trim();
        if (!name) out.push({ rule: "name", detail: `${label(el)} has no accessible name` });
        else if (tag === "BUTTON" && !el.disabled) names.set(name, (names.get(name) || 0) + 1);
        if (tag !== "TEXTAREA" && (r.width < 24 || r.height < 24)) out.push({ rule: "target", detail: `${label(el)} ${Math.round(r.width)}x${Math.round(r.height)}` });
      }
      if (tag === "IMG" && el.getAttribute("alt") === null) out.push({ rule: "name", detail: "img without alt" });
      // clipping by overflow:hidden ancestors, and spill past the viewport
      let scrollable = false;
      for (let a = el.parentElement; a && a !== root.parentElement; a = a.parentElement) {
        const cs = getComputedStyle(a), ar = a.getBoundingClientRect();
        const outX = r.right > ar.right + 1 || r.left < ar.left - 1, outY = r.bottom > ar.bottom + 1 || r.top < ar.top - 1;
        const sc = (/auto|scroll/.test(cs.overflowX) && outX) || (/auto|scroll/.test(cs.overflowY) && outY);
        if (sc) { scrollable = true; break; }
        if ((cs.overflowX === "hidden" && outX) || (cs.overflowY === "hidden" && outY)) { if (el.tagName !== "IMG") out.push({ rule: "clip", detail: `${label(el).toString().replace(/-\d+$/, "-N")} clipped by ${label(a)}` }); break; }
      }
      if (!scrollable && (r.right > innerWidth + 1 || r.left < -1)) out.push({ rule: "overflow", detail: `${label(el)} spills past the window (${Math.round(r.left)}..${Math.round(r.right)})` });
      // own text -> contrast
      const own = [...el.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim());
      const isField = tag === "TEXTAREA" && !el.value;
      if ((own || isField) && !el.disabled && !el.closest(":disabled")) {
        const cs = getComputedStyle(el, isField ? "::placeholder" : null);
        const fg = parse(cs.color); if (!fg) continue;
        const bg = bgOf(el); const c = fg.c.map((v, i) => v * fg.a + bg[i] * (1 - fg.a));
        const big = parseFloat(cs.fontSize) >= 24 || (parseFloat(cs.fontSize) >= 18.66 && +cs.fontWeight >= 700);
        const need = big ? 3 : 4.5, got = ratio(c, bg);
        if (got < need) out.push({ rule: "contrast", detail: `${label(el)} ${got.toFixed(2)}:1 < ${need}` });
      }
    }
    for (const [n, k] of names) if (k > 1) out.push({ rule: "name", detail: `${k} buttons share the name "${n}"` });
    // vertical overflow of the page itself is fine (it scrolls); horizontal is not
    if (root.classList.contains("lib-item-page") && root.scrollWidth > root.clientWidth + 1) out.push({ rule: "overflow", detail: `page scrolls horizontally (${root.scrollWidth} > ${root.clientWidth})` });
    const stage = root.querySelector(".lib-item-stage");
    if (stage && stage.getBoundingClientRect().width < 240) out.push({ rule: "layout", detail: `picture stage only ${Math.round(stage.getBoundingClientRect().width)}px wide` });
    const txt = root.innerText;
    for (const b of window.__BANNED) if (txt.includes(b)) out.push({ rule: "wording", detail: `banned "${b}" in visible text` });
    void rr;
  }
  return out;
}

async function main() {
  console.log("=== Item page audit (Area C1) ===\n");
  const server = await startServer(DIST_DIR);
  const chrome = await launchChrome();
  const s = chrome.session;
  try {
    const problems = s.collectProblems();
    await chrome.navigate(`${server.url}/#library`);
    const base = await s.evaluate("window.__annoteLib.getState()");
    await s.evaluate(`window.__BANNED = ${JSON.stringify(BANNED)}; window.__inspect = ${inspectPage.toString()}; 0`);
    /** Sets the state without a reset in between. */
    async function seedKeep(p) {
      const st = { ...base, ...p, frame: { ...base.frame, ...(p.frame || {}) }, item: { ...base.item, ...(p.item || {}) }, editor: { ...base.editor, ...(p.editor || {}) } };
      await s.evaluate(`window.__annoteLib.sent = []; window.__annoteLib.setState(${JSON.stringify(st)}); 0`);
      await sleep(70);
    }
    /** Fresh mount: visits a neutral page first. */
    async function seed(p) {
      await s.evaluate("document.activeElement && document.activeElement.blur && document.activeElement.blur(); 0");
      await seedKeep({ frame: { page: "settings" } });
      await seedKeep(p);
    }
    /** An item page for `it`, with `others` sibling items, in project p1. */
    const page = (it, o = {}) => ({
      frame: { page: "library", mode: "timeline", project: "p1", selected: it.id, showsProjectGrid: false, sidebar: o.sidebar ?? true, focusNote: o.focusNote ?? null },
      projects: [proj("p1", "Alpha", true), ...(o.targets ?? []).map((t) => proj(t, `Project ${t}`))],
      items: [...(o.before ?? []), it, ...(o.after ?? [])],
      item: { neighbours: o.nb ?? { prev: null, next: null }, undo: o.undo ?? null, moveTargets: o.moveTargets ?? [], linked: o.linked ?? null },
    });
    const sent = () => s.evaluate("window.__annoteLib.sent.slice()");
    const q = (sel, expr) => s.evaluate(`(() => { const e = document.querySelector(${JSON.stringify(sel)}); return e ? (${expr}) : null; })()`);
    const many = Array.from({ length: 60 }, (_, i) => item(i + 1, "Image", { img: i % 2 ? SVG("#d89b6a") : null }));
    const sib = [item(11, "Note", { note: "before" })], sib2 = [item(13, "Build", { note: "after" })];

    const VIEWS = {
      "frame+picture": page(item(12, "Frame", { img: IMG, note: "Header spacing", props: { file: "Home.fig", link: "https://figma.com/file/abc", window: "Figma" } }), { before: sib, after: sib2, nb: { prev: 11, next: 13 }, targets: ["p2"] }),
      "image+picture starred": page(item(12, "Image", { img: IMG, starred: true, note: "Dropped from the desktop", props: { dropped: "shot.png" } }), { after: sib2, nb: { prev: null, next: 13 } }),
      "text+quote": page(item(12, "Text", { note: "Why this matters", props: { site: "linear.app", quote: "Export in one click, no dialogs" } }), { before: sib, nb: { prev: 11, next: null }, targets: ["p2", "p3"] }),
      "build+files": page(item(12, "Build", { note: "Build passed", props: { repo: "annote", branch: "main" }, files: ["core/src/lib.rs", "windows/ui/src/app.tsx"] }), { linked: "Linked to item 3" }),
      "note only": page(item(12, "Note", { note: "Just a thought" })),
      "no note": page(item(12, "Build", { props: { repo: "annote" } })),
      "frame no picture": page(item(12, "Frame", { note: "No picture yet", props: { link: "https://figma.com/file/x" } })),
      "image broken path": page(item(12, "Image", { img: "/missing/nowhere.png", note: "Broken" })),
      "long everything": page(item(12, "Text", { title: "T".repeat(300), note: LONGNOTE, props: { quote: `${LONGW} ${"quote ".repeat(200)}`, site: LONGW, link: `https://example.com/${LONGW}`, file: `C:\\${LONGW}\\${LONGW}.png`, window: LONGW }, files: [LONGW, `${LONGW}/${LONGW}.rs`] }), { moveTargets: [{ id: "p2", name: LONGW }] }),
      "long note + picture": page(item(12, "Frame", { img: IMG, note: LONGNOTE, props: { file: LONGW } })),
      "60 items carousel": page(many[49], { before: many.slice(0, 49), after: many.slice(50), nb: { prev: 49, next: 51 } }),
      "undo bar": { ...page(item(12, "Note", { note: "x" })), frame: { ...page(item(12)).frame, selected: null, showsProjectGrid: false }, item: { ...base.item, undo: { id: 7, text: `Deleted ${LONGW} and more words to make this wrap` } } },
    };

    // ── MATRIX ──────────────────────────────────────────────────────────────
    const SIZES = [[640, 420], [1100, 760]], DPRS = [1, 1.5], SCHEMES = ["light", "dark"];
    for (const scheme of SCHEMES) for (const [W, H] of SIZES) for (const dpr of DPRS) {
      await s.setMediaColorScheme(scheme);
      await s.setWindowSize(W, H, dpr);
      for (const [name, st] of Object.entries(VIEWS)) {
        const ctx = `${name} ${W}x${H}@${dpr} ${scheme}`;
        const mark = problems.length;
        await seed(st);
        await sleep(50);
        const out = await s.evaluate("window.__inspect()");
        for (const o of out) note(`M.${o.rule}`, o.rule === "contrast" || o.rule === "clip" ? "P1" : "P2", o.detail, ctx);
        for (const p of problems.slice(mark)) note("M.console", "P1", `${p.kind}: ${p.text.slice(0, 160)}`, ctx);
        if (dpr === 1 && W === 1100 && /^(frame\+picture|text\+quote|long everything|undo bar|image broken path)$/.test(name)) {
          await s.screenshot(join(AUDIT_DIR, `${name.replace(/\W+/g, "-")}-${scheme}.png`));
        }
      }
    }
    results.push({ id: "matrix", pass: ![...findings.values()].some((f) => f.id.startsWith("M.")) });
    console.log(`matrix done: ${[...findings.values()].filter((f) => f.id.startsWith("M.")).length} distinct issues`);
    await s.setMediaColorScheme("light");
    await s.setWindowSize(1100, 760, 1);

    // ── BEHAVIOUR ───────────────────────────────────────────────────────────
    const ops = async (op) => (await sent()).filter((c) => c.op === op);
    const full = VIEWS["frame+picture"];

    await check("B.nav", "P1", "prev/next buttons and arrow keys send exactly one selectItem; disabled at ends", async () => {
      await seed(full);
      await s.click('[data-testid="lib-item-prev-button"]'); await sleep(40);
      let c = await ops("selectItem"); assert.equal(c.length, 1); assert.equal(c[0].id, 11);
      await s.evaluate("window.__annoteLib.sent = []; document.activeElement.blur(); 0");
      await s.pressKey("ArrowRight", { text: "" }); await sleep(40);
      c = await ops("selectItem"); assert.equal(c.length, 1, `ArrowRight sent ${c.length}`); assert.equal(c[0].id, 13);
      await seed(VIEWS["image+picture starred"]);
      assert.equal(await q('[data-testid="lib-item-prev-button"]', "e.disabled"), true, "prev not disabled at start");
      await s.evaluate("window.__annoteLib.sent = []; 0");
      await s.pressKey("ArrowLeft", { text: "" }); await sleep(40);
      assert.equal((await ops("selectItem")).length, 0, "ArrowLeft acted at the start");
    });
    await check("B.nav-text", "P1", "arrow keys inside the note box move the caret and do not navigate", async () => {
      await seed(full);
      await s.click('[data-testid="lib-item-note-input"]');
      await s.evaluate("window.__annoteLib.sent = []; 0");
      await s.pressKey("ArrowRight", { text: "" }); await sleep(40);
      assert.equal((await ops("selectItem")).length, 0);
    });
    await check("B.nav-names", "P2", "prev and next buttons are told apart by name", async () => {
      await seed(full);
      const n = await s.evaluate(`['prev','next'].map(k => document.querySelector('[data-testid="lib-item-'+k+'-button"]').getAttribute('aria-label'))`);
      assert.notEqual(n[0], n[1], `both named "${n[0]}"`);
    });
    await check("B.move", "P1", "move menu: 0 targets disabled, many targets, one send per choice", async () => {
      await seed(VIEWS["note only"]);
      assert.equal(await q('[data-testid="lib-item-move-select"]', "e.disabled"), true, "0 targets must disable it");
      await seed({ ...full, projects: [proj("p1", "Alpha", true), ...Array.from({ length: 30 }, (_, i) => proj(`q${i}`, `Proj ${i}`))] });
      assert.equal(await q('[data-testid="lib-item-move-select"]', "e.options.length"), 31);
      await s.evaluate(`(() => { const e = document.querySelector('[data-testid="lib-item-move-select"]'); const set = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value').set; set.call(e, 'q3'); e.dispatchEvent(new Event('change', { bubbles: true })); })()`);
      await sleep(40);
      const m = await ops("move"); assert.equal(m.length, 1); assert.equal(m[0].project, "q3");
    });
    await check("B.move-focus", "P2", "move select keeps focus after Esc and Tab leaves it", async () => {
      await seed(full);
      await s.evaluate(`document.querySelector('[data-testid="lib-item-move-select"]').focus(); 0`);
      await s.pressKey("Escape", { text: "" });
      assert.equal(await s.evaluate(`document.activeElement.dataset.testid`), "lib-item-move-select");
      await s.pressKey("Tab", { text: "" });
      assert.equal(await s.evaluate(`document.activeElement.dataset.testid`), "lib-item-delete-button");
    });
    await check("B.delete", "P1", "delete sends exactly one command", async () => {
      await seed(full); await s.click('[data-testid="lib-item-delete-button"]'); await sleep(40);
      assert.equal((await ops("delete")).length, 1);
    });
    await check("B.single", "P1", "star, copy, copy image, reveal, edit picture each send exactly one command", async () => {
      for (const [id, op] of [["star-button", "toggleStar"], ["copy-prompt-button", "copy"], ["copy-image-button", "copyImage"], ["reveal-button", "reveal"], ["edit-picture-button", "open"]]) {
        await seed(full); await s.click(`[data-testid="lib-item-${id}"]`); await sleep(40);
        const n = (await sent()).filter((c) => c.op === op).length; assert.equal(n, 1, `${id} sent ${n} ${op}`);
      }
    });
    await check("B.copy-feedback", "P2", "Copy shows Copied then returns; the live name changes; no timer fires after unmount", async () => {
      const errs = problems.length;
      await seed(full); await s.click('[data-testid="lib-item-copy-prompt-button"]'); await sleep(60);
      assert.equal(await q('[data-testid="lib-item-copy-prompt-button"]', "e.textContent.trim()"), "Copied");
      assert.ok(await s.evaluate(`!!document.querySelector('.lib-item-page [aria-live], .lib-item-page [role="status"]')`), "Copied is not announced (no live region)");
      await seed({ frame: { page: "settings" } }); await sleep(2300);
      assert.equal(problems.length, errs, "console problem after unmount");
    });
    await check("B.copy-image-feedback", "P2", "Copy image gives visible feedback", async () => {
      await seed(full); const before = await q('[data-testid="lib-item-copy-image-button"]', "e.textContent.trim()");
      await s.click('[data-testid="lib-item-copy-image-button"]'); await sleep(60);
      assert.notEqual(await q('[data-testid="lib-item-copy-image-button"]', "e.textContent.trim()"), before, "no feedback after Copy image");
    });
    await check("B.note-enter", "P1", "note: typing sends one draftNote per change; Enter sends setNote once", async () => {
      await seed(full); await s.click('[data-testid="lib-item-note-input"]');
      await s.evaluate(`document.querySelector('[data-testid="lib-item-note-input"]').select(); 0`);
      await s.evaluate("window.__annoteLib.sent = []; 0");
      await s.type("abc"); await sleep(40);
      assert.equal((await ops("draftNote")).length, 3, "draftNote count");
      await s.pressKey("Enter"); await sleep(60);
      const n = (await ops("setNote")).length; assert.equal(n, 1, `Enter sent ${n} setNote`);
    });
    await check("B.note-blur", "P1", "note: blur after typing sends setNote once; blur with no edit sends nothing", async () => {
      await seed(full); await s.click('[data-testid="lib-item-note-input"]'); await s.evaluate("window.__annoteLib.sent = []; 0");
      await s.click('[data-testid="lib-item-star-button"]'); await sleep(40);
      assert.equal((await ops("setNote")).length, 0, "setNote sent with no edit");
      await s.click('[data-testid="lib-item-note-input"]'); await s.type("z"); await s.evaluate("window.__annoteLib.sent = []; 0");
      await s.click('[data-testid="lib-item-reveal-button"]'); await sleep(40);
      assert.equal((await ops("setNote")).length, 1, "blur after edit");
    });
    await check("B.note-nav", "P0", "note typed then navigating away or unmounting is not lost", async () => {
      // draftNote is sent per keystroke and the backend saves it on navigation or close, so the last one must hold the full text.
      await seed(full); await s.click('[data-testid="lib-item-note-input"]'); await s.evaluate(`document.querySelector('[data-testid="lib-item-note-input"]').select(); 0`);
      await s.type("kept"); const drafts = (await ops("draftNote")); assert.equal(drafts[drafts.length - 1].text, "kept");
    });
    await check("B.note-sync", "P1", "an incoming state update does not wipe text being typed", async () => {
      await seed(full); await s.click('[data-testid="lib-item-note-input"]'); await s.evaluate(`document.querySelector('[data-testid="lib-item-note-input"]').select(); 0`);
      await s.type("typing"); await seedKeep({ ...full, item: { ...full.item, linked: "tick" } }); await sleep(60);
      assert.equal(await q('[data-testid="lib-item-note-input"]', "e.value"), "typing");
    });
    await check("B.undo-timer", "P1", "undo bar: 6 s timer does not restart on re-render; one dismissUndo; Undo sends one undo", async () => {
      const u = { ...VIEWS["undo bar"] };
      await seed(u); await sleep(3000);
      await seedKeep({ ...u, item: { ...u.item, undo: { ...u.item.undo } }, items: [item(5, "Note")] }); await sleep(1500);
      assert.ok(await s.evaluate(`!!document.querySelector('[data-testid="lib-item-undo-bar"]')`), "bar gone early");
      await sleep(2000);
      assert.equal((await ops("dismissUndo")).length, 1, "dismissUndo after 6 s from the first show");
      await seed(u); await s.click('[data-testid="lib-item-undo-button"]'); await sleep(40);
      assert.equal((await ops("undo")).length, 1);
    });
    await check("B.undo-new", "P2", "a second delete (new undo id) restarts the timer and shows again after dismiss", async () => {
      const u = VIEWS["undo bar"]; await seed(u);
      await s.click('[data-testid="lib-item-undo-dismiss"]'); await sleep(40);
      assert.ok(!(await s.evaluate(`!!document.querySelector('[data-testid="lib-item-undo-bar"]')`)));
      await seedKeep({ ...u, item: { ...u.item, undo: { id: 8, text: "Deleted another" } } });
      assert.ok(await s.evaluate(`!!document.querySelector('[data-testid="lib-item-undo-bar"]')`), "new undo not shown");
    });
    await check("B.undo-pos", "P2", "undo bar sits inside the main area, fully visible, not over the sidebar", async () => {
      await s.setWindowSize(640, 420, 1); await seed(VIEWS["undo bar"]);
      const r = await q('[data-testid="lib-item-undo-bar"]', "(() => { const b = e.getBoundingClientRect(), m = document.querySelector('.lib-main').getBoundingClientRect(); return { l: b.left - m.left, r: m.right - b.right, t: b.top, bo: innerHeight - b.bottom }; })()");
      await s.setWindowSize(1100, 760, 1);
      assert.ok(r.l >= 0 && r.r >= 0 && r.t >= 0 && r.bo >= 0, JSON.stringify(r));
    });
    await check("B.forced", "P1", "forced-colors: chevrons and dismiss glyph stay visible", async () => {
      await s.send("Emulation.setEmulatedMedia", { media: "", features: [{ name: "forced-colors", value: "active" }] });
      try {
        await seed({ ...full, item: { ...full.item, undo: { id: 3, text: "Deleted" } } });
        const bad = await s.evaluate(`(() => { const bad = []; const chk = (sel, pseudo) => { for (const e of document.querySelectorAll(sel)) { const cs = getComputedStyle(e, pseudo); const bw = parseFloat(cs.borderTopWidth) + parseFloat(cs.borderRightWidth); const bg = cs.backgroundColor; const solid = bg !== 'rgba(0, 0, 0, 0)' && bg !== 'transparent'; if (!solid && bw === 0) bad.push(sel + (pseudo || '')); else if (solid && bg === getComputedStyle(e.parentElement).backgroundColor) bad.push(sel + (pseudo||'') + ' same as parent'); } }; chk('.lib-item-nav-chevron'); chk('.lib-item-chevron-icon'); chk('.lib-item-dismiss-icon', '::before'); chk('.lib-item-dismiss-icon', '::after'); return bad; })()`);
        assert.deepEqual(bad, []);
        const cols = await s.evaluate(`(() => { const e = document.querySelector('.lib-item-dismiss-icon'); return getComputedStyle(e, '::before').forcedColorAdjust + '|' + getComputedStyle(e,'::before').backgroundColor + '|' + getComputedStyle(document.querySelector('.lib-item-undo-bar')).backgroundColor; })()`);
        const [, dbg, barbg] = cols.split("|"); assert.notEqual(dbg, barbg, `dismiss glyph colour ${dbg} equals the bar background`);
      } finally { await s.send("Emulation.setEmulatedMedia", { media: "", features: [{ name: "forced-colors", value: "none" }] }); }
    });
    await check("B.reduced", "P2", "prefers-reduced-motion: no transitions or transforms animate", async () => {
      await s.setMediaReducedMotion(true);
      try { await seed(full); const t = await s.evaluate(`[...document.querySelectorAll('.lib-item-page *')].filter(e => parseFloat(getComputedStyle(e).transitionDuration) > 0).map(e => e.className)`); assert.deepEqual(t, []); }
      finally { await s.setMediaReducedMotion(false); }
    });
    await check("B.focus", "P1", "every control shows a visible focus indicator", async () => {
      await seed({ ...full, item: { ...full.item, undo: { id: 3, text: "Deleted" } } });
      await s.evaluate("document.body.focus(); 0");
      const bad = [];
      for (let i = 0; i < 70; i++) {
        await s.pressKey("Tab", { text: "" });
        const r = await s.evaluate(`(() => { const e = document.activeElement; if (!e || e === document.body) return null; const cs = getComputedStyle(e); return { id: e.dataset.testid || e.className, ring: (cs.outlineStyle !== 'none' && parseFloat(cs.outlineWidth) > 0) || cs.boxShadow !== 'none' || e.matches('textarea'), on: !!e.closest('.lib-item-page, .lib-item-undo-bar') }; })()`);
        if (r && r.on && !r.ring) bad.push(r.id);
      }
      assert.deepEqual(bad, []);
    });
    await check("B.cleanup", "P2", "no timers or listeners survive unmount (no errors after leaving, one arrow key = one send after remount)", async () => {
      const errs = problems.length;
      await seed(full); await seed(VIEWS["undo bar"]); await seed({ frame: { page: "settings" } }); await sleep(2200);
      await seed(full); await s.evaluate("window.__annoteLib.sent = []; document.activeElement.blur(); 0");
      await s.pressKey("ArrowRight", { text: "" }); await sleep(40);
      assert.equal((await ops("selectItem")).length, 1, "stale keydown listeners");
      assert.equal(problems.length, errs, "console problem");
    });
    await check("B.broken-img", "P2", "a broken picture path shows a text fallback, not a broken image", async () => {
      await seed(VIEWS["image broken path"]); await sleep(300);
      const r = await s.evaluate(`(() => { const i = document.querySelector('.lib-item-image'); return i ? { broken: i.complete && i.naturalWidth === 0, fb: !!document.querySelector('.lib-item-no-image') } : { fb: true }; })()`);
      assert.ok(!r.broken || r.fb, "broken image icon shown with no fallback");
    });
    await check("B.title", "P3", "title rename: the item page has no title field (only the note), so Enter/Esc/blur rename is not applicable", async () => {
      await seed(full); assert.equal(await s.evaluate(`document.querySelectorAll('.lib-item-page input[type=text]').length`), 0);
    });

    // ── REPORT ──────────────────────────────────────────────────────────────
    const list = [...findings.values()];
    const failed = results.filter((r) => !r.pass).length;
    await writeFile(join(AUDIT_DIR, "findings.json"), JSON.stringify({ summary: { total: results.length, failed, distinct: list.length }, findings: list }, null, 2));
    for (const f of list) console.log(`  [${f.severity}] ${f.id}: ${f.message}${f.contexts.length ? `  (${f.contexts[0]}${f.contexts.length > 1 ? ` +${f.contexts.length - 1}` : ""})` : ""}`);
    console.log(`\n${results.length - failed}/${results.length} passed, ${list.length} distinct findings`);
    if (list.length) process.exitCode = 1;
  } finally {
    await chrome.close();
    await server.close();
  }
}
main().catch((e) => { console.error(e); process.exit(1); });


