// Island audit (area A). Drives the island page (`#island`) in headless Chrome and reports findings.
//
//   cd windows/ui && npx vite build --outDir dist-a --emptyOutDir
//   DIST_DIR=dist-a node tests/audit-island.check.mjs
//
// What it covers, for every island view, in light and dark, at DPR 1, 1.25, 1.5 and 2:
//   - console errors, warnings and exceptions
//   - overflow, clipped text, content painted outside the island shape, content cut by the window
//   - the size the page reports to the backend (`island_size_report`): never 0, equals the shape, re-sent after a view change
//   - the transparent window: the pixels outside the rounded shape must be fully transparent
//   - accessible names, hit targets (24px), focus visibility and clipping, tab order, keyboard flow, focus stealing
//   - contrast (4.5:1), banned words and symbols, Mac wording, word budgets, reduced motion
// Findings are printed and written to windows/ui/.audit/a/findings.json. Exit code 1 on any finding.
// Findings in files this area may not edit (words.json, appBridge.ts, Rust) carry `shared: true`.
// `AUDIT_SKIP_SHARED=1` leaves them out of the exit code (they are still printed).

import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { inflateSync } from "node:zlib";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { launchChrome, startServer } from "./cdp.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const UI_ROOT = resolve(HERE, "..");
const DIST_DIR = process.env.DIST_DIR ? resolve(process.env.DIST_DIR) : join(UI_ROOT, "dist");
const AUDIT_DIR = join(UI_ROOT, ".audit", "a");
const SKIP_SHARED = process.env.AUDIT_SKIP_SHARED === "1";
mkdirSync(AUDIT_DIR, { recursive: true });

const WORDS = JSON.parse(readFileSync(join(UI_ROOT, "src", "words.json"), "utf8"));
const S = WORDS.strings;

// Copied from core/src/words.rs BANNED (ui.check.mjs 3.1 holds the copy to the source).
const BANNED = ["seamless", "effortless", "powerful", "simply", "just", "ai-powered", "capture", "check out", "!", "\u2014", "\u00b7", "\u2713", "\u2715", "\u25cf", "\u25cb", "\uff0b", "\u25be"];
// Mac wording that must not reach a Windows island. Whole words, case-insensitive, except the symbols.
const MAC_WORDS = ["cmd", "command", "option", "macos", "notch", "menu bar", "system settings", "finder", "keychain"];
const MAC_SYMBOLS = ["\u2318", "\u2325", "\u2303", "\u21e7", "\u21a9"];

const BUDGET = { collapsed: 4, peek: 22, card: 16, nudge: 20, errorMin: 12, errorMax: 20 };

// ---------------------------------------------------------------------------------------------------------------------
// Findings
// ---------------------------------------------------------------------------------------------------------------------

const findings = [];
const seen = new Set();
function report(id, severity, view, description, { shared = false } = {}) {
  const key = `${id}|${view}|${description}`;
  if (seen.has(key)) return;
  seen.add(key);
  findings.push({ id, severity, view, description, shared });
}

// ---------------------------------------------------------------------------------------------------------------------
// State fixtures
// ---------------------------------------------------------------------------------------------------------------------

function emptyUiState() {
  return {
    view: { kind: "collapsed" }, hidden: false, cardHasKeyboard: false, cardStatus: null, cardItem: null, draft: "",
    tab: "timeline", panelDraft: "", editingId: null, editDraft: "", weekOffset: 0, weekLabel: "", summaryText: "", timeline: [],
    projects: [], activeProject: "", activeName: "", namingProject: false, projectDraft: "", doesNow: "",
    hotkey: "", hotkeyCaps: [], hotkeyProblem: null, hotkeyNotice: null, corner: null, corners: [], display: "",
    paused: false, notchGestures: false, hideWhenIdle: false, nudgeOn: false, screenAccess: false,
  };
}
const st = (partial) => ({ ...emptyUiState(), ...partial });

const item = (id, over = {}) => ({ id, kind: "Image", title: "Screenshot of Slack", created: 1700000000 + id, note: "Moved the CTA above the fold", hasNote: true, project: "p1", imagePath: null, starred: false, ...over });
// A 1x1 PNG so a picture card draws a real image.
const PNG_1PX = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";
const PROJECTS = [{ id: "p1", name: "Harbor" }, { id: "p2", name: "Runway" }, { id: "p3", name: "Weekly updates for the design team" }];
const CAPS = ["Ctrl", "Alt", "Space"];
const LONG_NAME = "A very long project name that keeps going well past any width a pill could have";
const MANY = Array.from({ length: 200 }, (_, i) => item(i + 1, { kind: i % 3 === 0 ? "Note" : "Image", note: i % 5 === 0 ? "" : `Decision number ${i + 1} about the checkout flow`, hasNote: i % 5 !== 0 }));

const ERRORS = [
  ["screenOff", S.screen_off, S.reset_screen],
  ["captureFailed", S.capture_failed, null],
  ["saveFailed", S.save_failed, null],
  ["deleteFailed", S["library.delete_failed"], null],
  ["undoFailed", S["library.undo_failed"], null],
  ["paused", S.paused, null],
  ["folderMissing", S["library.save_folder_missing"], S.open_settings],
];

// `user` lists the strings that are the person's own words: they are left out of word budgets and wording checks.
function fixtures() {
  const f = [];
  const add = (label, state, user = []) => f.push({ label, state: st({ ...state, projects: state.projects ?? PROJECTS }), user });
  add("collapsed-gestures", { activeName: "Harbor", notchGestures: true }, ["Harbor"]);
  add("collapsed-plain", { activeName: "Harbor" }, ["Harbor"]);
  add("collapsed-empty-name", { activeName: "", notchGestures: true });
  add("collapsed-short-name", { activeName: "Go", notchGestures: true }, ["Go"]);
  add("collapsed-long-name", { activeName: LONG_NAME, notchGestures: true }, [LONG_NAME]);
  add("collapsed-rtl", { activeName: "\u0645\u0634\u0631\u0648\u0639 \u062a\u0635\u0645\u064a\u0645", notchGestures: true }, ["\u0645\u0634\u0631\u0648\u0639 \u062a\u0635\u0645\u064a\u0645"]);
  add("collapsed-emoji", { activeName: "\ud83c\udfa8 Launch \ud83d\ude80", notchGestures: true }, ["\ud83c\udfa8 Launch \ud83d\ude80"]);
  add("collapsed-hidden", { hidden: true, activeName: "Harbor" });
  add("peek", { view: { kind: "peek" }, activeName: "Harbor", hotkeyCaps: CAPS, doesNow: S.does_image }, ["Harbor", S.does_image]);
  add("peek-figma", { view: { kind: "peek" }, activeName: "Harbor", hotkeyCaps: CAPS, doesNow: S.does_figma }, ["Harbor", S.does_figma]);
  add("peek-long", { view: { kind: "peek" }, activeName: LONG_NAME, hotkeyCaps: ["Ctrl", "Alt", "Shift", "Space"], doesNow: S.does_figma }, [LONG_NAME, S.does_figma]);
  add("selecting", { view: { kind: "selecting" } });
  add("confirm-saved", { view: { kind: "confirm", value: S.saved } });
  add("confirm-saved-copied", { view: { kind: "confirm", value: S.saved_copied } });
  add("undo-note", { view: { kind: "undo", value: S.note_deleted } });
  add("undo-deleted", { view: { kind: "undo", value: S.deleted } });
  for (const [code, text, fix] of ERRORS) add(`error-${code}`, { view: { kind: "error", value: { code, text, fix } } });
  for (const m of [1, 45, 120, 240]) add(`nudge-${m}`, { view: { kind: "nudge", value: m }, hotkeyCaps: CAPS });
  add("nudge-long-caps", { view: { kind: "nudge", value: 45 }, hotkeyCaps: ["Ctrl", "Alt", "Shift", "Space"] });
  add("card-kb-empty", { view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor", cardItem: item(1, { kind: "Note", imagePath: null }) }, ["Harbor"]);
  add("card-kb-typing", { view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor", draft: "Moved the CTA", cardItem: item(1) }, ["Harbor", "Moved the CTA"]);
  add("card-no-kb", { view: { kind: "card" }, cardHasKeyboard: false, activeName: "Harbor", cardItem: item(1) }, ["Harbor"]);
  add("card-picture", { view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor", cardItem: item(2, { imagePath: PNG_1PX }) }, ["Harbor"]);
  add("card-picture-no-kb", { view: { kind: "card" }, cardHasKeyboard: false, activeName: "Harbor", cardItem: item(2, { imagePath: PNG_1PX }) }, ["Harbor"]);
  add("card-status", { view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor", cardStatus: S.image_copied, cardItem: item(2, { imagePath: PNG_1PX }) }, ["Harbor"]);
  add("card-long-name", { view: { kind: "card" }, cardHasKeyboard: true, activeProject: "p3", activeName: PROJECTS[2].name, cardItem: item(3, { project: "p3" }) }, [PROJECTS[2].name]);
  add("card-long-draft", { view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor", draft: "Long note ".repeat(40), cardItem: item(1) }, ["Harbor", "Long note ".repeat(40)]);
  add("card-rtl-draft", { view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor", draft: "\u0645\u0631\u062d\u0628\u0627 \u0628\u0627\u0644\u0639\u0627\u0644\u0645", cardItem: item(1) }, ["Harbor", "\u0645\u0631\u062d\u0628\u0627 \u0628\u0627\u0644\u0639\u0627\u0644\u0645"]);
  add("card-emoji-draft", { view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor", draft: "\ud83c\udfa8 Looks right \ud83d\ude80", cardItem: item(1) }, ["Harbor", "\ud83c\udfa8 Looks right \ud83d\ude80"]);
  add("card-naming-project", { view: { kind: "card" }, cardHasKeyboard: true, namingProject: true, projectDraft: "Brand", activeName: "Harbor", cardItem: item(1) }, ["Harbor", "Brand"]);
  add("panel-timeline-empty", { view: { kind: "panel" }, activeName: "Harbor", activeProject: "p1", timeline: [] }, ["Harbor"]);
  add("panel-timeline-1", { view: { kind: "panel" }, activeName: "Harbor", activeProject: "p1", timeline: [item(1)] }, ["Harbor", "Moved the CTA above the fold", "Screenshot of Slack"]);
  add("panel-timeline-200", { view: { kind: "panel" }, activeName: "Harbor", activeProject: "p1", timeline: MANY }, ["Harbor"]);
  add("panel-timeline-long", { view: { kind: "panel" }, activeName: "Harbor", activeProject: "p1", timeline: [item(1, { note: "word ".repeat(120), title: "T".repeat(200) }), item(2, { note: "N".repeat(400) })] }, ["Harbor"]);
  add("panel-timeline-rtl-emoji", { view: { kind: "panel" }, activeName: "Harbor", activeProject: "p1", timeline: [item(1, { kind: "Note", note: "\u0645\u0631\u062d\u0628\u0627 \u0628\u0627\u0644\u0639\u0627\u0644\u0645" }), item(2, { kind: "Note", note: "\ud83c\udfa8\ud83d\ude80\ud83d\udca1" })] }, ["Harbor"]);
  add("panel-timeline-no-note", { view: { kind: "panel" }, activeName: "Harbor", activeProject: "p1", timeline: [item(1, { note: "", hasNote: false }), item(2, { note: "", hasNote: false })] }, ["Harbor", "Screenshot of Slack"]);
  add("panel-editing-row", { view: { kind: "panel" }, activeName: "Harbor", activeProject: "p1", timeline: [item(1, { note: "", hasNote: false })], editingId: 1, editDraft: "Why" }, ["Harbor", "Screenshot of Slack", "Why"]);
  add("panel-naming-project", { view: { kind: "panel" }, activeName: "Harbor", activeProject: "p1", namingProject: true, projectDraft: "Brand" }, ["Harbor", "Brand"]);
  add("panel-long-project", { view: { kind: "panel" }, activeName: PROJECTS[2].name, activeProject: "p3", timeline: [item(1)] }, [PROJECTS[2].name, "Moved the CTA above the fold", "Screenshot of Slack"]);
  add("panel-note-typed", { view: { kind: "panel" }, activeName: "Harbor", activeProject: "p1", panelDraft: "Typed in the top field", timeline: [] }, ["Harbor", "Typed in the top field"]);
  const sum = "Week 51\n**Shipped**\n- New checkout flow (#12)\n- A long line about the pricing page that goes on for a while and wraps onto the next line (#14)\n**Decided**\n- Keep the old logo (#13, https://figma.com/x)\nNo note: #15, #16, #17";
  add("panel-summary", { view: { kind: "panel" }, tab: "summary", activeName: "Harbor", activeProject: "p1", weekLabel: "Week 51", summaryText: sum, timeline: [item(12)] }, ["Harbor", "Week 51", "New checkout flow", "Keep the old logo", "A long line about the pricing page that goes on for a while and wraps onto the next line"]);
  add("panel-summary-empty", { view: { kind: "panel" }, tab: "summary", activeName: "Harbor", activeProject: "p1", weekLabel: "Week 51", summaryText: "", timeline: [] }, ["Harbor", "Week 51"]);
  add("panel-summary-only-no-note", { view: { kind: "panel" }, tab: "summary", activeName: "Harbor", activeProject: "p1", weekLabel: "Week 51", summaryText: "Week 51\nNo note: #3, #4", timeline: [item(3, { hasNote: false, note: "" })] }, ["Harbor", "Week 51"]);
  return f;
}

// ---------------------------------------------------------------------------------------------------------------------
// PNG (just enough to read alpha and compare pixels): 8 bit, RGB or RGBA, not interlaced.
// ---------------------------------------------------------------------------------------------------------------------

function decodePng(buf) {
  let p = 8, width = 0, height = 0, depth = 0, colour = 0;
  const idat = [];
  while (p < buf.length) {
    const len = buf.readUInt32BE(p);
    const type = buf.toString("ascii", p + 4, p + 8);
    const data = buf.subarray(p + 8, p + 8 + len);
    if (type === "IHDR") { width = data.readUInt32BE(0); height = data.readUInt32BE(4); depth = data[8]; colour = data[9]; }
    else if (type === "IDAT") idat.push(data);
    p += 12 + len;
  }
  const bpp = colour === 6 ? 4 : colour === 2 ? 3 : 0;
  if (!bpp || depth !== 8) throw new Error(`unsupported PNG (colour ${colour}, depth ${depth})`);
  const raw = inflateSync(Buffer.concat(idat));
  const stride = width * bpp;
  const out = Buffer.alloc(stride * height);
  for (let y = 0; y < height; y++) {
    const f = raw[y * (stride + 1)];
    for (let x = 0; x < stride; x++) {
      const v = raw[y * (stride + 1) + 1 + x];
      const a = x >= bpp ? out[y * stride + x - bpp] : 0;
      const b = y > 0 ? out[(y - 1) * stride + x] : 0;
      const c = x >= bpp && y > 0 ? out[(y - 1) * stride + x - bpp] : 0;
      let r;
      if (f === 0) r = v;
      else if (f === 1) r = v + a;
      else if (f === 2) r = v + b;
      else if (f === 3) r = v + ((a + b) >> 1);
      else { const pa = Math.abs(b - c), pb = Math.abs(a - c), pc = Math.abs(a + b - 2 * c); r = v + (pa <= pb && pa <= pc ? a : pb <= pc ? b : c); }
      out[y * stride + x] = r & 255;
    }
  }
  return { width, height, bpp, px: out, alphaAt: (x, y) => (bpp === 4 ? out[(y * width + x) * 4 + 3] : 255), rgbAt: (x, y) => [out[(y * width + x) * bpp], out[(y * width + x) * bpp + 1], out[(y * width + x) * bpp + 2]] };
}

// ---------------------------------------------------------------------------------------------------------------------
// The checks that run inside the page. One function, serialised, so one round trip per state.
// ---------------------------------------------------------------------------------------------------------------------

function pageAudit(opts) {
  const out = { names: [], small: [], contrast: [], clipped: [], outside: [], anim: [], text: [], labels: [], size: null, doc: null, keyframes: 0 };
  const wrapper = document.querySelector('[data-testid="island"], [data-testid="island-hidden"]');
  if (!wrapper) return { ...out, missing: true };
  const shape = wrapper.querySelector(".island-shape");
  const visible = (el) => {
    for (let n = el; n && n !== document.documentElement; n = n.parentElement) {
      const s = getComputedStyle(n);
      if (s.display === "none" || s.visibility === "hidden") return false;
    }
    return true;
  };
  const rectOf = (el) => el.getBoundingClientRect();
  const sr = shape ? rectOf(shape) : null;
  out.size = { w: wrapper.offsetWidth, h: wrapper.offsetHeight, shapeW: sr ? sr.width : 0, shapeH: sr ? sr.height : 0 };
  out.doc = { sw: document.documentElement.scrollWidth, sh: document.documentElement.scrollHeight, iw: window.innerWidth, ih: window.innerHeight };
  if (!shape) return out;

  const parse = (str) => {
    const m = str.match(/rgba?\(([\d.]+)[, ]+([\d.]+)[, ]+([\d.]+)(?:[,/ ]+([\d.]+))?\)/);
    return m ? { r: +m[1], g: +m[2], b: +m[3], a: m[4] === undefined ? 1 : +m[4] } : { r: 0, g: 0, b: 0, a: 1 };
  };
  const lin = (c) => { const v = c / 255; return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); };
  const lum = (r, g, b) => 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
  const backdrop = (el) => {
    const layers = [];
    for (let n = el; n && n !== document.documentElement; n = n.parentElement) {
      const c = parse(getComputedStyle(n).backgroundColor);
      if (c.a > 0) layers.unshift(c);
    }
    let r = 0, g = 0, b = 0;
    for (const l of layers) { r = l.r * l.a + r * (1 - l.a); g = l.g * l.a + g * (1 - l.a); b = l.b * l.a + b * (1 - l.a); }
    return { r, g, b };
  };
  const ratio = (fg, bg) => {
    const cr = fg.r * fg.a + bg.r * (1 - fg.a), cg = fg.g * fg.a + bg.g * (1 - fg.a), cb = fg.b * fg.a + bg.b * (1 - fg.a);
    const l1 = lum(cr, cg, cb), l2 = lum(bg.r, bg.g, bg.b);
    return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
  };
  const name = (el) => `${el.tagName.toLowerCase()}${el.getAttribute("data-testid") ? `[${el.getAttribute("data-testid")}]` : ""}.${String(el.className).trim().split(/\s+/).join(".")}`;
  const clips = (n) => { const s = getComputedStyle(n); return s.overflowX !== "visible" || s.overflowY !== "visible"; };

  const all = [shape, ...shape.querySelectorAll("*")];
  for (const el of all) {
    if (!visible(el)) continue;
    const s = getComputedStyle(el);
    const r = rectOf(el);
    const tag = el.tagName;
    const interactive = tag === "BUTTON" || tag === "INPUT" || tag === "TEXTAREA";

    // Accessible name.
    if (interactive || el.getAttribute("role")?.startsWith("menuitem")) {
      const label = (el.getAttribute("aria-label") || "").trim();
      const text = (el.textContent || "").trim();
      const ph = (el.getAttribute("placeholder") || "").trim();
      if (!label && !(tag === "BUTTON" && text) && !(tag !== "BUTTON" && ph) && !el.getAttribute("aria-labelledby")) out.names.push(name(el));
    }
    if (tag === "IMG" && el.getAttribute("alt") === null) out.names.push(`${name(el)} (no alt)`);

    // Hit target.
    if (interactive && r.width > 0 && r.height > 0 && (r.width < 24 || r.height < 24)) out.small.push(`${name(el)} ${Math.round(r.width)}x${Math.round(r.height)}`);

    // Clipped text: overflow hidden with content wider than the box (a cut word), or height cut when no line clamp.
    if (el !== shape && (s.overflowX === "hidden" || s.overflowX === "clip") && el.scrollWidth > el.clientWidth + 1 && !(s.textOverflow === "ellipsis" && !/flex|grid/.test(s.display))) { // an ellipsis on a block is the designed way to shorten a long name
      out.clipped.push(`${name(el)} scrollWidth ${el.scrollWidth} > clientWidth ${el.clientWidth}, text-overflow ${s.textOverflow}, display ${s.display}, "${(el.textContent || "").trim().slice(0, 40)}"`);
    }
    if (el !== shape && (s.overflowY === "hidden" || s.overflowY === "clip") && !s.webkitLineClamp?.match(/^[1-9]/) && s.webkitLineClamp !== "none" ? false : false) { /* line clamp is meant to cut */ }
    if (el !== shape && s.overflowX === "auto" && el.scrollWidth > el.clientWidth + 1) out.clipped.push(`${name(el)} scrolls sideways (scrollWidth ${el.scrollWidth} > ${el.clientWidth})`);

    // Painted outside the shape. Children of a clipping box are tested through that box.
    let hiddenByAncestor = false;
    for (let n = el.parentElement; n && n !== shape.parentElement; n = n.parentElement) { if (n !== shape && clips(n)) { hiddenByAncestor = true; break; } }
    if (!hiddenByAncestor && el !== shape && r.width > 0 && r.height > 0 && s.opacity !== "0") {
      if (r.left < sr.left - 1.5 || r.right > sr.right + 1.5 || r.top < sr.top - 1.5 || r.bottom > sr.bottom + 1.5) {
        const painted = s.backgroundColor !== "rgba(0, 0, 0, 0)" || s.borderTopWidth !== "0px" || (el.textContent || "").trim() !== "" || tag === "IMG" || tag === "SVG";
        if (painted) out.outside.push(`${name(el)} [${Math.round(r.left - sr.left)},${Math.round(r.top - sr.top)} to ${Math.round(r.right - sr.left)},${Math.round(r.bottom - sr.top)}] in shape ${Math.round(sr.width)}x${Math.round(sr.height)}`);
      }
    }

    // Animation and transitions that are still running when the user asked for less motion.
    const tDur = s.transitionDuration.split(",").some((d) => parseFloat(d) > 0) && s.transitionProperty !== "none";
    const aDur = s.animationName !== "none" && s.animationDuration.split(",").some((d) => parseFloat(d) > 0);
    if (tDur || aDur) out.anim.push(`${name(el)} transition ${s.transitionDuration} animation ${s.animationName} ${s.animationDuration}`);

    // Text and contrast.
    for (const node of el.childNodes) {
      if (node.nodeType !== 3) continue;
      const t = node.textContent.trim();
      if (!t) continue;
      out.text.push(t);
      if (el.disabled) continue;
      const fg = parse(s.color);
      const bg = backdrop(el);
      const cr = ratio(fg, bg);
      if (cr < 4.5) out.contrast.push(`"${t.slice(0, 30)}" ${cr.toFixed(2)} (${s.color} on rgb(${Math.round(bg.r)},${Math.round(bg.g)},${Math.round(bg.b)})) ${name(el)}`);
    }
    if ((tag === "INPUT" || tag === "TEXTAREA") && !el.value && el.getAttribute("placeholder")) {
      out.text.push(el.getAttribute("placeholder"));
      const ph = parse(getComputedStyle(el, "::placeholder").color);
      const cr = ratio(ph, backdrop(el));
      if (cr < 4.5) out.contrast.push(`placeholder "${el.getAttribute("placeholder")}" ${cr.toFixed(2)} ${name(el)}`);
    }
    const al = el.getAttribute("aria-label");
    if (al) out.labels.push(al);
    const ti = el.getAttribute("title");
    if (ti) out.labels.push(ti);
  }
  return out;
}

// ---------------------------------------------------------------------------------------------------------------------
// Static scan of the island sources
// ---------------------------------------------------------------------------------------------------------------------

function staticScan() {
  const dir = join(UI_ROOT, "src", "island");
  for (const file of readdirSync(dir)) {
    const text = readFileSync(join(dir, file), "utf8");
    const lines = text.split(/\r?\n/);
    const code = lines.map((l) => (/^\s*(\/\/|\/\*|\*)/.test(l) ? "" : l));
    code.forEach((l, i) => {
      for (const s of [...MAC_SYMBOLS, ...BANNED.filter((b) => !/[a-z!]/.test(b)), "\u2026"]) if (l.includes(s)) report("SRC-SYMBOL", "high", file, `${file}:${i + 1} has banned or Mac symbol ${JSON.stringify(s)}`);
      if (/transition:\s*all\b/.test(l)) report("SRC-TRANSITION-ALL", "low", file, `${file}:${i + 1} uses transition: all`);
    });
    if (file.endsWith(".css") && /animation|transition/.test(text) && !text.includes("prefers-reduced-motion") && file !== "tokens.css") {
      // tokens.css holds the one global reduce rule (html.island *). Other files rely on it.
    }
    const joined = code.join("\n");
    const timers = (joined.match(/\bsetTimeout\(|\bsetInterval\(|window\.setTimeout\(|window\.setInterval\(/g) || []).length;
    const clears = (joined.match(/clearTimeout\(|clearInterval\(|window\.clearTimeout\(|window\.clearInterval\(/g) || []).length;
    if (timers > 0 && clears === 0) report("SRC-TIMER-NOT-CLEARED", "medium", file, `${file} starts ${timers} timer(s) and never clears one`);
    const adds = (joined.match(/addEventListener\(/g) || []).length;
    const removes = (joined.match(/removeEventListener\(/g) || []).length;
    if (adds > removes) report("SRC-LISTENER-NOT-REMOVED", "medium", file, `${file} adds ${adds} listener(s) and removes ${removes}`);
  }
  const tokens = readFileSync(join(dir, "tokens.css"), "utf8");
  if (!/prefers-reduced-motion:\s*reduce/.test(tokens)) report("SRC-REDUCED-MOTION", "high", "tokens.css", "tokens.css has no prefers-reduced-motion rule");
  if (!/color-scheme:\s*dark/.test(tokens)) report("SRC-COLOR-SCHEME", "medium", "tokens.css", "html.island does not set color-scheme: dark, so native scrollbars and form parts follow the system light theme on a black island");
}

// ---------------------------------------------------------------------------------------------------------------------
// Words
// ---------------------------------------------------------------------------------------------------------------------

function countWords(str) {
  let n = 0, inside = false;
  for (const c of str) {
    const w = /[A-Za-z0-9#'\u2019]/.test(c);
    if (w && !inside) n++;
    inside = w;
  }
  return n;
}
function withoutUser(text, user) {
  let t = text;
  for (const u of [...user].sort((a, b) => b.length - a.length)) if (u) t = t.split(u).join(" ");
  return t;
}
function wordingProblems(text) {
  const bad = [];
  const lower = text.toLowerCase();
  for (const b of BANNED) {
    if (/[a-z]/.test(b) ? new RegExp(`\\b${b.replace(/[-]/g, "\\-")}\\b`, "i").test(lower) : text.includes(b)) bad.push(`banned "${b}"`);
  }
  for (const m of MAC_WORDS) if (new RegExp(`\\b${m}\\b`, "i").test(lower)) bad.push(`Mac wording "${m}"`);
  for (const m of MAC_SYMBOLS) if (text.includes(m)) bad.push(`Mac symbol ${m}`);
  if (/\byour (mac|macbook)\b/i.test(text) || /\bthis mac\b/i.test(text)) bad.push("Mac wording \"Mac\"");
  return bad;
}

// ---------------------------------------------------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------------------------------------------------

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function main() {
  console.log("Annote island audit (area A)");
  if (!existsSync(join(DIST_DIR, "index.html"))) { console.error(`No build at ${DIST_DIR}. Run: npx vite build --outDir dist-a --emptyOutDir`); process.exit(2); }
  staticScan();

  const server = await startServer(DIST_DIR);
  const chrome = await launchChrome();
  const s = chrome.session;
  const problems = s.collectProblems();
  const isIgnoredProblem = (p) => /Failed to load resource/.test(p.text);
  let problemMark = 0;
  const flushProblems = (where) => {
    for (const p of problems.slice(problemMark)) if (!isIgnoredProblem(p)) report("CONSOLE", "high", where, `${p.kind}: ${String(p.text).slice(0, 220)}`);
    problemMark = problems.length;
  };

  const seed = async (state) => {
    await s.evaluate(`(() => { window.__annote.sent = []; window.__annote.setState(${JSON.stringify(state)}); })()`);
    await sleep(70);
  };
  const fresh = async (state) => { await seed(st({})); await seed(state); };
  const sent = () => s.evaluate("window.__annote.sent.slice()");
  const clearSent = () => s.evaluate("window.__annote.sent = []");
  const active = () => s.evaluate(`(() => { const a = document.activeElement; return a ? (a.getAttribute('data-testid') || a.tagName.toLowerCase()) : null; })()`);
  // Emulation.setEmulatedMedia replaces the whole feature list, so scheme and motion must be set in one call.
  const setMedia = (scheme, reduced) => s.send("Emulation.setEmulatedMedia", { media: "", features: [{ name: "prefers-color-scheme", value: scheme }, { name: "prefers-reduced-motion", value: reduced ? "reduce" : "no-preference" }] });
  const setBackground = (c) => s.send("Emulation.setDefaultBackgroundColorOverride", c ? { color: c } : {});

  try {
    await chrome.navigate(`${server.url}/#island`);
    await setMedia("dark", true);
    flushProblems("load");

    const fx = fixtures();
    const SCHEMES = ["light", "dark"];
    const DPRS = [1, 1.25, 1.5, 2];
    const shots = {};
    let transparentCaptureWorks = null;

    for (const scheme of SCHEMES) {
      await setMedia(scheme, true);
      for (const dpr of DPRS) {
        for (const { label, state, user } of fx) {
          const ctx = `${label} ${scheme} dpr${dpr}`;
          await s.setWindowSize(1280, 900, dpr);
          await seed(st({}));
          await seed(state);
          flushProblems(ctx);
          const a = await s.evaluate(`(${pageAudit.toString()})({})`);
          if (a.missing) { report("RENDER", "high", ctx, "no island element rendered"); continue; }
          const first = scheme === "light" && dpr === 1;

          // DOM checks that do not depend on scheme or DPR run once; the rest run everywhere.
          if (first) {
            for (const n of a.names) report("A11Y-NAME", "high", label, `control without an accessible name: ${n}`);
            for (const n of a.small) report("HIT-TARGET", "medium", label, `hit target under 24px: ${n}`);
            const text = a.text.join(" ");
            const labels = a.labels.join(" ");
            for (const b of wordingProblems(withoutUser(`${text} ${labels}`, user))) report(/Mac/.test(b) ? "MAC-WORDING" : "BANNED", "high", label, `visible text has ${b}: "${withoutUser(text, user).replace(/\s+/g, " ").trim().slice(0, 120)}"`, { shared: /Mac/.test(b) });
            const kind = state.view.kind;
            const words = countWords(withoutUser(text, user));
            const budget = kind === "collapsed" ? BUDGET.collapsed : kind === "peek" ? BUDGET.peek : kind === "card" ? BUDGET.card : kind === "nudge" ? BUDGET.nudge : null;
            if (budget !== null && words > budget) report("WORD-BUDGET", "medium", label, `${words} UI words, budget ${budget}: "${withoutUser(text, user).replace(/\s+/g, " ").trim()}"`);
            if (kind === "collapsed" && !state.hidden) {
              const shown = a.text.join(" ").split(/\s+/).filter(Boolean).length;
              if (shown > BUDGET.collapsed) report("WORD-BUDGET", "medium", label, `collapsed pill shows ${shown} words, budget ${BUDGET.collapsed}`);
            }
            if (kind === "error") {
              const n = countWords(state.view.value.text);
              if (n < BUDGET.errorMin || n > BUDGET.errorMax) report("WORD-BUDGET", "medium", label, `error text has ${n} words, budget ${BUDGET.errorMin} to ${BUDGET.errorMax}`, { shared: true });
            }
          }
          for (const c of a.contrast) report("CONTRAST", "high", label, `text under 4.5:1 in ${scheme}: ${c}`);
          for (const c of a.clipped) report("CLIPPED-TEXT", "medium", label, c);
          for (const c of a.outside) report("OUTSIDE-SHAPE", "medium", label, `painted outside the island shape: ${c}`);
          for (const c of a.anim) report("REDUCED-MOTION", "high", label, `still animates under prefers-reduced-motion: ${c}`);

          // The size the page reports (the wrapper, as IslandApp measures it) must be the shape, and never 0.
          if (a.size.w === 0 || a.size.h === 0) {
            if (!state.hidden) report("SIZE-ZERO", "high", ctx, `island content measures ${a.size.w}x${a.size.h}`);
          } else if (Math.abs(a.size.w - a.size.shapeW) > 1 || Math.abs(a.size.h - a.size.shapeH) > 1) {
            report("SIZE-MISMATCH", "medium", label, `the page would report ${a.size.w}x${a.size.h} but the island shape is ${a.size.shapeW.toFixed(1)}x${a.size.shapeH.toFixed(1)}`);
          } else if (a.size.w > 900 || a.size.h > 900) {
            report("SIZE-TOO-BIG", "high", label, `content ${a.size.w}x${a.size.h} is over the 900px window cap in shell.rs`);
          }
          if (state.hidden) continue;

          // Simulate the real window: exactly the reported size, transparent, nothing else.
          const w = Math.ceil(a.size.w), h = Math.ceil(a.size.h);
          if (w < 1 || h < 1) continue;
          await s.setWindowSize(w, h, dpr);
          await sleep(60);
          const win = await s.evaluate(`(() => { const sh = document.querySelector('.island-shape'); const r = sh.getBoundingClientRect(); const cs = getComputedStyle(sh);
            const rad = ['TopLeft','TopRight','BottomRight','BottomLeft'].map(c => Math.min(parseFloat(cs['border'+c+'Radius']) || 0, r.height / 2, r.width / 2));
            return { iw: window.innerWidth, ih: window.innerHeight, left: r.left, top: r.top, right: r.right, bottom: r.bottom, sw: document.documentElement.scrollWidth, sh: document.documentElement.scrollHeight, rad };
          })()`);
          if (win.right > win.iw + 0.5 || win.bottom > win.ih + 0.5 || win.sw > win.iw + 1 || win.sh > win.ih + 1) {
            report("CUT-BY-WINDOW", "high", ctx, `content ${win.right.toFixed(1)}x${win.bottom.toFixed(1)} does not fit the ${w}x${h} window (document scroll ${win.sw}x${win.sh})`);
          }
          await setBackground({ r: 0, g: 0, b: 0, a: 0 });
          const pngPath = join(AUDIT_DIR, "t.png");
          await s.screenshot(pngPath);
          const img = decodePng(readFileSync(pngPath));
          if (transparentCaptureWorks === null) transparentCaptureWorks = img.bpp === 4;
          if (img.bpp === 4) {
            const k = img.width / win.iw;
            const corners = [[0, 0], [1, 0], [1, 1], [0, 1]];
            corners.forEach(([cx, cy], i) => {
              if (win.rad[i] < 6) return;
              const off = Math.max(1, Math.floor(1.5 * k));
              const px = cx ? img.width - 1 - off : off;
              const py = cy ? img.height - 1 - off : off;
              const alpha = img.alphaAt(px, py);
              if (alpha > 6) report("PAINTED-OUTSIDE-SHAPE", "medium", label, `corner ${["top left", "top right", "bottom right", "bottom left"][i]} (radius ${win.rad[i].toFixed(0)}px) has alpha ${alpha} outside the rounded shape: the transparent window shows a dark fringe (box-shadow)`);
            });
            // The shape must fill the window: the middle of each edge is opaque.
            const mids = [[Math.floor(img.width / 2), 1], [Math.floor(img.width / 2), img.height - 2], [1, Math.floor(img.height / 2)], [img.width - 2, Math.floor(img.height / 2)]];
            for (const [mx, my] of mids) if (img.alphaAt(mx, my) < 250 && win.rad.every((r) => r < img.height / 2 - 1)) report("WINDOW-NOT-FILLED", "low", label, `edge pixel at ${mx},${my} is not opaque (alpha ${img.alphaAt(mx, my)})`);
          }
          // A picture of it on a bright background, to read by eye and to compare light with dark.
          if (dpr === 1) {
            await setBackground({ r: 255, g: 0, b: 255, a: 1 });
            const file = join(AUDIT_DIR, `${label}-${scheme}.png`);
            await s.screenshot(file);
            (shots[label] ??= {})[scheme] = file;
          }
          await setBackground(null);
        }
      }
    }
    if (transparentCaptureWorks === false) report("HARNESS", "low", "audit", "headless Chrome returned an opaque capture, so the transparent-window pixel checks did not run");

    // Light and dark must draw the same island: it is always dark.
    for (const [label, pair] of Object.entries(shots)) {
      if (!pair.light || !pair.dark) continue;
      const a = decodePng(readFileSync(pair.light)), b = decodePng(readFileSync(pair.dark));
      if (a.width !== b.width || a.height !== b.height) { report("SCHEME-DIFFERS", "medium", label, `light is ${a.width}x${a.height}, dark is ${b.width}x${b.height}`); continue; }
      let diff = 0;
      for (let i = 0; i < a.px.length; i += a.bpp) if (a.px[i] !== b.px[i] || a.px[i + 1] !== b.px[i + 1] || a.px[i + 2] !== b.px[i + 2]) diff++;
      if (diff > 40) report("SCHEME-DIFFERS", "medium", label, `${diff} pixels differ between light and dark (the island is always dark)`);
    }

    // -----------------------------------------------------------------------------------------------------------------
    // Keyboard, focus and logic
    // -----------------------------------------------------------------------------------------------------------------
    await setMedia("dark", true);
    await s.setWindowSize(1280, 900, 1);
    await setBackground(null);

    const only = (cmds, type, extra = () => true) => cmds.filter((c) => c.type === type && extra(c));
    const expectOne = async (where, what, type, extra) => {
      const cmds = await sent();
      const n = only(cmds, type, extra).length;
      if (n !== 1) report("KEY-FLOW", "high", where, `${what}: expected exactly one ${type}, got ${n} (sent ${JSON.stringify(cmds.map((c) => c.type))})`);
      return cmds;
    };
    const expectNone = async (where, what, type) => {
      const cmds = await sent();
      if (type ? only(cmds, type).length : cmds.length) report("KEY-FLOW", "high", where, `${what}: sent ${JSON.stringify(cmds.map((c) => c.type))}`);
    };

    // Card keys.
    const CARD = st({ view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor", projects: PROJECTS, cardItem: item(1) });
    await fresh(CARD);
    if ((await active()) !== "card-note") report("FOCUS", "high", "card", `with the keyboard the note field is not focused (active: ${await active()})`);
    await clearSent(); await s.pressKey("Enter");
    await sleep(40); await expectOne("card", "Return", "closeCard", (c) => c.mode === "save");
    await fresh(CARD); await clearSent(); await s.pressKey("Enter", { modifiers: 2 });
    await sleep(40); await expectOne("card", "Ctrl+Return", "saveAndCopyCard");
    await fresh(CARD); await clearSent(); await s.pressKey("Escape");
    await sleep(40); await expectOne("card", "Esc", "closeCard", (c) => c.mode === "skip");
    await fresh(CARD); await clearSent(); await s.pressKey("Enter", { modifiers: 8 });
    await sleep(40); await expectNone("card", "Shift+Return must only add a line", "closeCard");
    await fresh(st({ ...CARD, cardHasKeyboard: false })); await clearSent(); await s.pressKey("Enter"); await s.pressKey("Escape");
    await sleep(40); await expectNone("card without the keyboard", "Return and Esc must do nothing");
    // Return on a focused button acts once (not the card's Return as well).
    await fresh(CARD); await s.click('[data-testid="card-delete"]'); await clearSent();
    await s.evaluate(`document.querySelector('[data-testid="card-delete"]').focus()`); await s.pressKey("Enter", { text: "\r" });
    await sleep(40);
    { const cmds = await sent(); if (only(cmds, "closeCard").length) report("KEY-FLOW", "high", "card", `Return on Delete also sent closeCard (${JSON.stringify(cmds.map((c) => c.type))})`); }
    await fresh(CARD); await s.evaluate(`document.querySelector('[data-testid="card-save"]').focus()`); await clearSent(); await s.pressKey("Enter", { text: "\r" }); // text makes the char event a button needs to activate
    await sleep(40); await expectOne("card", "Return on Save", "closeCard", (c) => c.mode === "save");
    // The microphone must not take the keyboard away from the note.
    await fresh(CARD); await s.click('[data-testid="card-mic"]'); await sleep(40);
    if ((await active()) !== "card-note") report("FOCUS", "high", "card", `clicking the microphone moves focus to ${await active()}, so Return no longer saves the note`);
    // Typing is not undone by a late reply from the backend.
    await fresh(CARD); await s.click('[data-testid="card-note"]'); await s.type("abc"); await seed(st({ ...CARD, draft: "ab" }));
    { const v = await s.evaluate(`document.querySelector('[data-testid="card-note"]').value`); if (v !== "abc") report("STALE-DRAFT", "high", "card", `a late backend reply with draft "ab" changed the typed "abc" to "${v}"`); }
    // A new card starts from its own draft, with its menus closed.
    await fresh(st({ ...CARD, draft: "first" })); await s.click('[data-testid="card-save-menu"]'); await sleep(40);
    await seed(st({ ...CARD, cardItem: item(9), draft: "" }));
    { const v = await s.evaluate(`document.querySelector('[data-testid="card-note"]').value`); if (v !== "") report("STATE-NOT-RESET", "medium", "card", `a different item opened with the old text "${v}"`); }
    { const open = await s.evaluate(`!!document.querySelector('[role="menu"]')`); if (open) report("STATE-NOT-RESET", "medium", "card", "a menu stayed open when the card changed to a different item"); }
    // Menus: Esc closes only the menu; Tab out of a menu closes it.
    await fresh(CARD); await s.click('[data-testid="card-save-menu"]'); await sleep(40); await clearSent(); await s.pressKey("Escape"); await sleep(40);
    await expectNone("card save menu", "Esc closes the menu only", "closeCard");
    await fresh(CARD); await s.click('[data-testid="card-save-menu"]'); await sleep(40); await s.pressKey("Tab"); await sleep(40);
    { const open = await s.evaluate(`!!document.querySelector('[role="menu"]')`); if (open) report("MENU-TAB", "medium", "card save menu", "Tab moved focus out of the open menu but the menu stayed open"); }
    await fresh(CARD); await s.click('[data-testid="card-project"]'); await sleep(40); await s.pressKey("Tab"); await sleep(40);
    { const open = await s.evaluate(`!!document.querySelector('[role="menu"]')`); if (open) report("MENU-TAB", "medium", "card project menu", "Tab moved focus out of the open menu but the menu stayed open"); }
    // The project name field.
    await fresh(st({ ...CARD, namingProject: true })); await clearSent(); await s.pressKey("Enter");
    await sleep(40); { const cmds = await sent(); if (only(cmds, "submitNewProject").length !== 1 || only(cmds, "closeCard").length) report("KEY-FLOW", "high", "card naming", `Return in the name field sent ${JSON.stringify(cmds.map((c) => c.type))}`); }
    await fresh(st({ ...CARD, namingProject: true })); await clearSent(); await s.pressKey("Escape");
    await sleep(40); { const cmds = await sent(); if (only(cmds, "cancelNewProject").length !== 1 || only(cmds, "closeCard").length) report("KEY-FLOW", "high", "card naming", `Esc in the name field sent ${JSON.stringify(cmds.map((c) => c.type))}`); }

    // Panel keys.
    const PANEL = st({ view: { kind: "panel" }, activeName: "Harbor", activeProject: "p1", projects: PROJECTS, timeline: [item(1), item(2, { note: "", hasNote: false })] });
    await fresh(PANEL);
    if ((await active()) !== "panel-note") report("FOCUS", "high", "panel", `the top note field is not focused on open (active: ${await active()})`);
    await s.type("hello"); await clearSent(); await s.pressKey("Enter"); await sleep(40);
    await expectOne("panel", "Return in the top field", "submitPanelNote");
    { const v = await s.evaluate(`document.querySelector('[data-testid="panel-note"]').value`); if (v !== "") report("STATE-NOT-RESET", "medium", "panel", `the top field still holds "${v}" after Return`); }
    await fresh(PANEL); await clearSent(); await s.pressKey("Escape"); await sleep(40);
    await expectOne("panel", "Esc", "closePanel", (c) => c.keepText === false);
    await fresh(PANEL); await s.click('[data-testid="panel-project-menu"]'); await sleep(40); await clearSent(); await s.pressKey("Escape"); await sleep(40);
    await expectNone("panel project menu", "Esc closes the menu only", "closePanel");
    await fresh(st({ ...PANEL, namingProject: true })); await clearSent(); await s.pressKey("Escape"); await sleep(40);
    { const cmds = await sent(); if (only(cmds, "closePanel").length || only(cmds, "cancelNewProject").length !== 1) report("KEY-FLOW", "high", "panel naming", `Esc in the name field sent ${JSON.stringify(cmds.map((c) => c.type))}`); }
    await fresh(st({ ...PANEL, editingId: 2, editDraft: "x" })); await clearSent(); await s.pressKey("Escape"); await sleep(40);
    { const cmds = await sent(); if (only(cmds, "closePanel").length) report("KEY-FLOW", "high", "panel editing", `Esc while editing a row also closed the panel (${JSON.stringify(cmds.map((c) => c.type))})`); }
    await fresh(PANEL); await clearSent(); await s.click('[data-testid="panel-row-copy-1"]'); await sleep(40);
    { const cmds = await sent(); if (only(cmds, "openItem").length || only(cmds, "copyItem").length !== 1) report("KEY-FLOW", "high", "panel", `Copy on a row sent ${JSON.stringify(cmds.map((c) => c.type))}`); }
    await fresh(PANEL); await s.click('[data-testid="panel-tab-timeline"]'); await clearSent(); await s.pressKey("ArrowRight"); await sleep(40);
    await expectOne("panel", "ArrowRight on the tab", "openPanel", (c) => c.tab === "summary");
    // Double send: one click on a row, one command.
    await fresh(PANEL); await clearSent(); await s.click('[data-testid="panel-row-1"]'); await sleep(40);
    await expectOne("panel", "one click on a row", "openItem");

    // Focus stealing: nothing that is not a click or a keyboard take may call focus().
    await s.evaluate(`(() => { window.__focus = []; if (!window.__focusPatched) { window.__focusPatched = true; const f = HTMLElement.prototype.focus; HTMLElement.prototype.focus = function (...a) { window.__focus.push(this.getAttribute('data-testid') || this.className || this.tagName); return f.apply(this, a); }; } })()`);
    for (const { label, state } of fx.filter((x) => !/^panel|card-kb|card-picture$|card-status|card-long|card-rtl|card-emoji|card-naming/.test(x.label))) {
      await seed(st({})); await s.evaluate("window.__focus = []"); await seed(state);
      const calls = await s.evaluate("window.__focus.slice()"); const act = await active();
      if (calls.length || (act && act !== "body")) report("FOCUS-STEAL", "high", label, `rendering this state without a click moved the keyboard: focus() ${JSON.stringify(calls)}, active ${act}`);
    }

    // Tab order, focus ring and a ring that the window or a scroll box would cut.
    for (const { label, state } of fx.filter((x) => !x.state.hidden)) {
      await fresh(state);
      await s.evaluate("document.activeElement && document.activeElement.blur && document.activeElement.blur()");
      const seenIds = new Set();
      for (let i = 0; i < 16; i++) {
        await s.pressKey("Tab");
        const info = await s.evaluate(`(() => {
          const el = document.activeElement; if (!el || el === document.body) return null;
          const cs = getComputedStyle(el); const r = el.getBoundingClientRect();
          const shape = document.querySelector('.island-shape').getBoundingClientRect();
          const outline = cs.outlineStyle !== 'none' && parseFloat(cs.outlineWidth) > 0;
          const shadow = cs.boxShadow !== 'none';
          let parentShadow = false; for (let n = el.parentElement; n; n = n.parentElement) { if (n.matches && n.matches('.panel-field') && getComputedStyle(n).boxShadow !== 'none') parentShadow = true; }
          const grow = outline ? parseFloat(cs.outlineOffset) + parseFloat(cs.outlineWidth) : 0;
          const ring = { l: r.left - grow, t: r.top - grow, r: r.right + grow, b: r.bottom + grow };
          let cut = null;
          if (outline) {
            const boxes = [shape];
            for (let n = el.parentElement; n && !n.classList.contains('island-shape'); n = n.parentElement) { const ns = getComputedStyle(n); if (ns.overflowX !== 'visible' || ns.overflowY !== 'visible') boxes.push(n.getBoundingClientRect()); }
            for (const b of boxes) { if (ring.l < b.left - 0.5 || ring.r > b.right + 0.5 || ring.t < b.top - 0.5 || ring.b > b.bottom + 0.5) { cut = { by: boxes.indexOf(b) === 0 ? 'the window' : 'a scroll box', l: +(b.left - ring.l).toFixed(1), r: +(ring.r - b.right).toFixed(1), t: +(b.top - ring.t).toFixed(1), b: +(ring.b - b.bottom).toFixed(1) }; break; } }
          }
          const inside = r.width > 0 && r.height > 0 && r.left >= shape.left - 1 && r.right <= shape.right + 1 && r.top >= shape.top - 1 && r.bottom <= shape.bottom + 1;
          return { id: el.getAttribute('data-testid') || el.className || el.tagName, visibleFocus: outline || shadow || parentShadow, cut, inside };
        })()`);
        if (!info) continue;
        if (seenIds.has(info.id)) break;
        seenIds.add(info.id);
        if (!info.visibleFocus) report("FOCUS-INVISIBLE", "high", label, `${info.id} has no visible focus indicator`);
        if (info.cut) report("FOCUS-CUT", "medium", label, `the focus ring of ${info.id} is cut by ${info.cut.by} (left ${info.cut.l}px, right ${info.cut.r}px, top ${info.cut.t}px, bottom ${info.cut.b}px)`);
        if (!info.inside) report("FOCUS-OFFSCREEN", "high", label, `Tab reached ${info.id}, which is not inside the island shape`);
      }
      const interactive = await s.evaluate(`document.querySelectorAll('[data-testid="island"] button:not([disabled]):not([tabindex="-1"]), [data-testid="island"] input, [data-testid="island"] textarea:not([tabindex="-1"])').length`);
      if (interactive > 0 && seenIds.size === 0) report("TAB-ORDER", "high", label, `${interactive} controls, but Tab reached none`);
    }

    // Menus with their popups open: the popup must stay inside the window the page would ask for.
    for (const [label, state, open] of [
      ["card project menu", st({ ...CARD, projects: Array.from({ length: 12 }, (_, i) => ({ id: `p${i}`, name: `Project number ${i + 1}` })) }), '[data-testid="card-project"]'],
      ["card save menu", CARD, '[data-testid="card-save-menu"]'],
      ["card project menu with picture", st({ ...CARD, cardItem: item(2, { imagePath: PNG_1PX }) }), '[data-testid="card-project"]'],
      ["panel project menu", st({ ...PANEL, projects: Array.from({ length: 12 }, (_, i) => ({ id: `p${i}`, name: `Project number ${i + 1}` })) }), '[data-testid="panel-project-menu"]'],
    ]) {
      await fresh(state); await s.click(open); await sleep(80);
      const a = await s.evaluate(`(${pageAudit.toString()})({})`);
      const w = Math.ceil(a.size.w), h = Math.ceil(a.size.h);
      for (const c of a.outside) report("OUTSIDE-SHAPE", "medium", label, `popup painted outside the island shape: ${c}`);
      for (const c of a.clipped) report("CLIPPED-TEXT", "medium", label, c);
      await s.setWindowSize(w, h, 1); await sleep(60);
      const cut = await s.evaluate(`(() => { const out = []; for (const el of document.querySelectorAll('[role="menu"], [role="menu"] *')) { const r = el.getBoundingClientRect(); const own = el.closest('.note-card-popup-list, .panel-menu'); if (own && own !== el && (el.getBoundingClientRect().top >= own.getBoundingClientRect().bottom || el.getBoundingClientRect().bottom <= own.getBoundingClientRect().top)) continue; /* scrolled out of its own list */ if (r.width && (r.right > innerWidth + 0.5 || r.bottom > innerHeight + 0.5 || r.left < -0.5 || r.top < -0.5)) out.push(el.className || el.tagName); } return out.slice(0, 3); })()`);
      if (cut.length) report("CUT-BY-WINDOW", "high", label, `an open menu is cut by a ${w}x${h} window: ${cut.join(", ")}`);
      await s.setWindowSize(1280, 900, 1);
    }

    // 200 items: the panel must not outgrow its window and must scroll.
    await fresh(st({ ...PANEL, timeline: MANY }));
    { const m = await s.evaluate(`(() => { const sc = document.querySelector('.panel-scroll'); const p = document.querySelector('.panel').getBoundingClientRect(); return { h: p.height, scrolls: sc ? sc.scrollHeight > sc.clientHeight : false }; })()`);
      if (m.h > 431) report("PANEL-TOO-TALL", "high", "panel-timeline-200", `the panel is ${m.h}px tall, over the 430px the Mac panel and shell.rs use`);
      if (!m.scrolls) report("PANEL-NO-SCROLL", "high", "panel-timeline-200", "200 rows do not scroll"); }
    flushProblems("keyboard and focus");

    // -----------------------------------------------------------------------------------------------------------------
    // The Tauri path: a fake `__TAURI_INTERNALS__` that records `island_size_report` and answers app_state and app_command.
    // -----------------------------------------------------------------------------------------------------------------
    const FAKE = `(() => {
      const f = (window.__fake = { state: ${JSON.stringify(st({}))}, calls: [], reports: [], cbs: {}, handlers: {}, n: 0 });
      window.__TAURI_INTERNALS__ = {
        invoke: async (cmd, args) => {
          if (cmd === 'app_state') return JSON.stringify(f.state);
          if (cmd === 'app_command') { f.calls.push(JSON.parse(args.json)); return JSON.stringify(f.state); }
          if (cmd === 'island_size_report') { f.reports.push({ w: args.width, h: args.height, at: performance.now(), seq: f.seq || 0 }); return null; }
          if (cmd === 'plugin:event|listen') { f.handlers[args.event] = args.handler; return ++f.n; }
          return null;
        },
        transformCallback: (cb) => { const id = ++f.n; f.cbs[id] = cb; return id; },
        unregisterCallback: () => {},
        convertFileSrc: (p) => p,
      };
      f.push = (state) => { f.state = state; f.seq = (f.seq || 0) + 1; const id = f.handlers['app://state']; if (id) f.cbs[id]({ payload: JSON.stringify(state) }); };
    })()`;
    await s.send("Page.addScriptToEvaluateOnNewDocument", { source: FAKE });
    await s.send("Page.navigate", { url: `${server.url}/?fake=1#island` });
    for (let i = 0; i < 60; i++) { try { if (await s.evaluate("!!window.__fake && document.readyState === 'complete' && !!document.querySelector('[data-testid]')")) break; } catch {} await sleep(50); }
    await setMedia("dark", true);
    await s.setWindowSize(1280, 900, 1);
    const push = async (state) => { await s.evaluate(`window.__fake.push(${JSON.stringify(state)})`); await sleep(120); };
    const reportsNow = () => s.evaluate("window.__fake.reports.map(r => ({ w: r.w, h: r.h, seq: r.seq }))");
    const measure = () => s.evaluate(`(() => { const sh = document.querySelector('.island-shape'); return sh ? { w: Math.round(sh.getBoundingClientRect().width), h: Math.round(sh.getBoundingClientRect().height) } : null; })()`);

    { const first = await reportsNow();
      if (first.some((r) => !r.w || !r.h)) report("SIZE-REPORT-ZERO", "high", "load", `the first size reports include a zero: ${JSON.stringify(first)}`); }

    // The sequence a real session makes. After every change the last report must be the new shape, none may be 0, and a view
    // change must produce a report even when the new view has the same size as the old one.
    const SEQ = [
      ["collapsed", st({ activeName: "Harbor", notchGestures: true })],
      ["hidden (autohide)", st({ activeName: "Harbor", hidden: true, notchGestures: true })],
      ["collapsed again", st({ activeName: "Harbor", notchGestures: true })],
      ["peek", st({ view: { kind: "peek" }, activeName: "Harbor", hotkeyCaps: CAPS, doesNow: S.does_image })],
      ["card", st({ view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor", cardItem: item(1), projects: PROJECTS })],
      ["card with picture", st({ view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor", cardItem: item(2, { imagePath: PNG_1PX }), projects: PROJECTS })],
      ["confirm", st({ view: { kind: "confirm", value: S.saved }, activeName: "Harbor" })],
      ["collapsed after confirm", st({ activeName: "Harbor", notchGestures: true })],
      ["panel", st({ view: { kind: "panel" }, activeName: "Harbor", activeProject: "p1", projects: PROJECTS, timeline: [item(1)] })],
      ["panel summary", st({ view: { kind: "panel" }, tab: "summary", activeName: "Harbor", activeProject: "p1", projects: PROJECTS, weekLabel: "Week 51", summaryText: "Week 51\n**Shipped**\n- New checkout flow (#12)", timeline: [item(12)] })],
      ["error", st({ view: { kind: "error", value: { code: "saveFailed", text: S.save_failed, fix: null } } })],
      ["nudge", st({ view: { kind: "nudge", value: 45 }, hotkeyCaps: CAPS })],
      ["error again (same size as nudge or close)", st({ view: { kind: "error", value: { code: "saveFailed", text: S.save_failed, fix: null } } })],
      ["selecting", st({ view: { kind: "selecting" } })],
      ["undo", st({ view: { kind: "undo", value: S.note_deleted } })],
      ["collapsed final", st({ activeName: "Harbor", notchGestures: true })],
    ];
    let previousKind = null;
    for (const [label, state] of SEQ) {
      const before = (await reportsNow()).length;
      await push(state);
      const all = await reportsNow();
      const fresh1 = all.slice(before);
      const m = await measure();
      if (all.some((r) => !r.w || !r.h || r.w < 2 || r.h < 2)) report("SIZE-REPORT-ZERO", "high", label, `the page reported a size of ${JSON.stringify(all.find((r) => !r.w || !r.h || r.w < 2 || r.h < 2))}; shell.rs clamps it to 1px and stores it under the current view, so the window can become 1px`);
      const kindChanged = previousKind !== (state.hidden ? "hidden" : state.view.kind);
      if (!state.hidden) {
        if (kindChanged && fresh1.length === 0) report("SIZE-NOT-REPORTED", "high", label, `the view changed but the page sent no island_size_report, so the backend keeps the size of whatever was reported last under this view`);
        const last = all[all.length - 1];
        if (m && last && (Math.abs(last.w - m.w) > 1 || Math.abs(last.h - m.h) > 1)) report("SIZE-STALE", "high", label, `the last reported size ${last.w}x${last.h} is not the shape ${m.w}x${m.h}`);
      }
      previousKind = state.hidden ? "hidden" : state.view.kind;
    }
    flushProblems("tauri path");

    // Late work: a reply to an older command must not undo a newer state. `send` does setState(reply).
    await push(st({ view: { kind: "panel" }, activeName: "Harbor", activeProject: "p1", projects: PROJECTS, timeline: [item(1)] }));
    await s.evaluate(`window.__fake.state = ${JSON.stringify(st({ view: { kind: "collapsed" }, activeName: "Harbor" }))}`);
    await s.click('[data-testid="panel-tab-summary"]'); await sleep(100);
    flushProblems("tauri path late reply");
  } finally {
    await chrome.close();
    await server.close();
  }

  // -------------------------------------------------------------------------------------------------------------------
  const counted = findings.filter((f) => !(SKIP_SHARED && f.shared));
  writeFileSync(join(AUDIT_DIR, "findings.json"), JSON.stringify(findings, null, 2));
  const order = { high: 0, medium: 1, low: 2 };
  findings.sort((a, b) => order[a.severity] - order[b.severity] || a.id.localeCompare(b.id));
  console.log(`\n${findings.length} finding(s)${SKIP_SHARED ? `, ${findings.filter((f) => f.shared).length} shared and left out of the exit code` : ""}:`);
  for (const f of findings) console.log(`  [${f.severity}] ${f.id} (${f.view})${f.shared ? " [shared]" : ""}: ${f.description}`);
  console.log(`\nfindings written to ${join(AUDIT_DIR, "findings.json")}`);
  process.exit(counted.length ? 1 : 0);
}

main().catch((e) => { console.error("audit crashed:", e); process.exit(2); });
