// Static audit of windows/ui: pure Node, no browser. Scans src/**, src/words.json and a fresh vite build.
// Run: node tests/audit-static.check.mjs [--no-build] [--verbose]. Writes .audit/e/findings.json, exits 1 on any HIGH.
import { readFileSync, readdirSync, statSync, existsSync, mkdirSync, writeFileSync, rmSync } from "node:fs";
import { join, dirname, relative, extname } from "node:path";
import { fileURLToPath } from "node:url";
import { execSync } from "node:child_process";
import { gzipSync } from "node:zlib";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const args = process.argv.slice(2);
const F = [];
const add = (id, sev, file, line, msg) => F.push({ id, sev, file, line, msg });
const walk = (d) => readdirSync(d).flatMap((n) => { const p = join(d, n); return statSync(p).isDirectory() ? walk(p) : [p]; });
const rel = (p) => relative(ROOT, p).replace(/\\/g, "/");
const ln = (s, i) => s.slice(0, i).split("\n").length;
const blank = (s) => s.replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, " ")).replace(/(^|[^:\\"'`])\/\/[^\n]*/g, (m, p) => p + " ".repeat(m.length - p.length));
const files = walk(join(ROOT, "src")).filter((p) => !p.endsWith("words.json") && !/\.check\.mjs$/.test(p));
const src = Object.fromEntries(files.map((p) => [rel(p), readFileSync(p, "utf8")]));
const tsx = Object.keys(src).filter((f) => /\.tsx?$/.test(f) && f !== "src/words.ts");
const css = Object.keys(src).filter((f) => f.endsWith(".css"));
const top = (f) => f.split("/")[1];
const tokensOf = (f) => src[`src/${top(f)}/tokens.css`] ?? "";

function callArgs(s, open) {
  let d = 0, a = [], cur = "", q = null;
  for (let i = open; i < s.length; i++) {
    const c = s[i];
    if (q) { cur += c; if (c === "\\") { cur += s[++i]; continue; } if (c === q) q = null; continue; }
    if (c === '"' || c === "'" || c === "`") { q = c; cur += c; continue; }
    if ("([{".includes(c)) { if (d++ > 0) cur += c; continue; }
    if (")]}".includes(c)) { if (--d === 0) { a.push(cur.trim()); return a; } cur += c; continue; }
    if (c === "," && d === 1) { a.push(cur.trim()); cur = ""; continue; }
    cur += c;
  }
  return a;
}

// ---- (1) word keys ----
const words = JSON.parse(readFileSync(join(ROOT, "src/words.json"), "utf8"));
const S = words.strings, T = words.templates;
const usedLit = new Set();
for (const f of tsx) {
  const s = blank(src[f]);
  for (const m of s.matchAll(/["'`]((?:library\.)?[a-z][a-z0-9_]*(?:\.[a-z0-9_]+)*)["'`]/g)) usedLit.add(m[1]);
  for (const m of s.matchAll(/(?<![\w.$])(w|t)\(/g)) {
    const kind = m[1], a = callArgs(s, m.index + m[0].length - 1), line = ln(s, m.index), k = a[0] ?? "";
    const lits = [...k.matchAll(/^["']([^"']+)["']$|[?:]\s*["']([^"']+)["']/g)].map((x) => x[1] ?? x[2]);
    if (!/^["'][^"']+["']$/.test(k) && !(lits.length && /\?/.test(k))) { add("W2", "LOW", f, line, `dynamic ${kind}(${k.slice(0, 40)}): key not statically checkable`); continue; }
    for (const key of lits) {
      const table = kind === "w" ? S : T, other = kind === "w" ? T : S;
      if (table[key] === undefined) add("W1", "HIGH", f, line, `${kind}("${key}") ${other[key] !== undefined ? `exists only as a ${kind === "w" ? "template (use t)" : "string (use w)"}` : "not in words.json"}: throws at runtime`);
      else if (kind === "t" && lits.length === 1) {
        const holes = (T[key].match(/\{\}/g) || []).length, n = a.length - 1;
        if (!a.some((x) => x.startsWith("...")) && holes !== n) add("W3", "MED", f, line, `t("${key}") has ${holes} {} but ${n} argument(s)`);
      }
    }
  }
}
// dynamic keys held in data tables: property names word/key/label with a snake_case value that is not a known word
for (const f of tsx) for (const m of blank(src[f]).matchAll(/\b(\w*(?:word|Key|key|label)\w*)\s*:\s*"((?:library\.)?[a-z][a-z0-9_.]*)"/g))
  if (S[m[2]] === undefined && T[m[2]] === undefined && /[._]/.test(m[2])) add("W2", "LOW", f, ln(src[f], m.index), `property ${m[1]}: "${m[2]}" is not in words.json (check if passed to w())`);
const unused = [...Object.keys(S), ...Object.keys(T)].filter((k) => !usedLit.has(k));
add("W4", "INFO", "src/words.json", 1, `${unused.length} keys never referenced as a string literal (may be dynamic): ${unused.slice(0, 12).join(", ")}`);

// ---- (2) banned content in words.json ----
const MAC = [[/macOS/i, "Windows"], [/\bMac\b/i, "Windows"], [/System Settings/i, "Windows Settings"], [/Finder/i, "File Explorer"], [/Keychain/i, "Credential Manager"], [/notch/i, "top of the screen"], [/menu bar/i, "taskbar or system tray"], [/\bCmd\b|[âŒ˜âŒ¥âŒƒ]/, "Ctrl / Alt"], [/\bOption\b/i, "Alt"], [/\bDock\b/i, "taskbar"], [/Screen Recording/i, "screen capture (no permission prompt on Windows)"], [/Spotlight/i, "Start menu search"], [/Login Items/i, "Startup apps"]];
const BAN = [["em dash", /\u2014/, "write two sentences or use a colon"], ["middot", /\u00B7/, "use words or a comma"], ["decorative symbol", /[âœ“âœ•â—â—‹ï¼‹â–¾]/, "use a word or a real button"], ["exclamation mark", /!/, "end with a period or no punctuation"], ["emoji", /\p{Extended_Pictographic}/u, "remove"], ["hype word", /\b(seamless(ly)?|effortless(ly)?|powerful|simply|just)\b/i, "delete the word"], ["AI-powered", /AI-powered/i, "delete"]];
const users = (k) => Object.keys(src).filter((f) => f !== "src/words.ts" && new RegExp(`["'\`]${k.replace(/\./g, "\\.")}["'\`]`).test(src[f]));
for (const [kind, tbl] of [["strings", S], ["templates", T]]) for (const [k, v] of Object.entries(tbl)) {
  const used = users(k), where = used.length ? `used in ${used.join(", ")}` : "no literal use (dynamic or unused)";
  for (const [name, re, fix] of BAN) if (re.test(v)) add("B1", used.length ? "HIGH" : "MED", "src/words.json", 0, `${kind}.${k}=${JSON.stringify(v)} has ${name}; ${where}; fix in core/src/words.rs: ${fix}`);
  for (const [re, fix] of MAC) if (re.test(v)) add("B2", "MED", "src/words.json", 0, `${kind}.${k}=${JSON.stringify(v)} Mac wording (${re.exec(v)[0]}); ${where}; Windows wording: ${fix}`);
}

// ---- (3)(4) JSX text, attributes, a11y ----
const ROLES = new Set("button link menu menuitem menuitemcheckbox menuitemradio menubar tab tablist tabpanel dialog alertdialog alert status tooltip listbox option radio radiogroup checkbox switch slider spinbutton separator list listitem img presentation none group region navigation toolbar grid gridcell row rowgroup columnheader rowheader progressbar combobox textbox searchbox search main banner contentinfo complementary form article heading figure tree treeitem application log timer scrollbar meter cell table feed term definition note directory document".split(" "));
const NEEDS = { tab: "aria-selected", checkbox: "aria-checked", switch: "aria-checked", slider: "aria-valuenow", option: "aria-selected", menuitemcheckbox: "aria-checked", combobox: "aria-expanded", radio: "aria-checked" };
const TAG = /<([A-Za-z][\w.]*)((?:[^<>{}"'`]|\{(?:[^{}]|\{(?:[^{}]|\{[^{}]*\})*\})*\}|"[^"]*"|'[^']*')*)>/g;
const has = (a, n) => new RegExp(`\\s${n}(?=[=\\s/]|$)`).test(a);
const attr = (a, n) => (a.match(new RegExp(`\\s${n}=(?:"([^"]*)"|\\{([^}]*)\\})`)) || [])[1] ?? (a.match(new RegExp(`\\s${n}=\\{([^}]*)\\}`)) || [])[1];
for (const f of tsx.filter((x) => x.endsWith(".tsx"))) {
  const s = blank(src[f]), lab = f.endsWith("ProtoLab.tsx"), sv = (x) => (lab && x !== "HIGH" ? "LOW" : x), ids = {};
  for (const m of s.matchAll(/>([^<>{}=;&|()]*?[A-Za-z]{2}[^<>{}=;&|()]*)</g)) {
    const prev = s[m.index - 1], txt = m[1].trim();
    if (prev === "=" || prev === "-" || !txt || /^[\w$.]+$/.test(txt) && /[a-z][A-Z]/.test(txt)) continue;
    add("H1", sv("MED"), f, ln(s, m.index + 1 + m[1].search(/\S/)), `hard-coded JSX text "${txt.slice(0, 50)}": add to core/src/words.rs`);
  }
  for (const m of s.matchAll(/\b(aria-label|aria-description|aria-placeholder|title|placeholder|alt)="([^"]*[A-Za-z]{2}[^"]*)"/g)) add("H2", sv("MED"), f, ln(s, m.index), `hard-coded ${m[1]}="${m[2].slice(0, 50)}": use w()`);
  for (const m of s.matchAll(TAG)) {
    const tag = m[1], a = m[2], line = ln(s, m.index), end = m.index + m[0].length, self = a.trimEnd().endsWith("/");
    const named = has(a, "aria-label") || has(a, "aria-labelledby") || has(a, "title");
    const role = (a.match(/\srole="([^"]+)"/) || [])[1], tid = a.match(/\sdata-testid="([^"]+)"/);
    if (tid) (ids[tid[1]] ??= []).push(line);
    const ti = a.match(/\stabIndex=\{?\s*(-?\d+)/);
    if (ti && +ti[1] > 0) add("A5", "HIGH", f, line, `tabIndex=${ti[1]} on <${tag}>: use 0 or -1`);
    if (role && !ROLES.has(role)) add("A6", "MED", f, line, `unknown role="${role}" on <${tag}>`);
    if (role && ((tag === "button" && role === "button") || (tag === "a" && role === "link"))) add("A6", "LOW", f, line, `redundant role="${role}" on <${tag}>`);
    if (role && NEEDS[role] && !has(a, NEEDS[role]) && !has(a, "{...")) add("A6", "MED", f, line, `role="${role}" without ${NEEDS[role]}`);
    if (tag === "img" && !has(a, "alt")) add("A1", "HIGH", f, line, "<img> without alt: add alt=\"\" if decorative");
    if (tag === "button" && !self) {
      const body = s.slice(end, s.indexOf("</button>", end)), txt = body.replace(/<\/?[A-Za-z][^>]*>/g, "").replace(/\{\s*\}/g, "");
      if (!/[A-Za-z]/.test(txt) && !named) add("A2", sv("MED"), f, line, "icon-only <button> without aria-label");
    }
    if (/^(input|select|textarea)$/.test(tag) && !/type="(hidden|submit|button)"/.test(a) && !named && !has(a, "{...")) {
      const before = s.slice(Math.max(0, m.index - 400), m.index), wrapped = before.lastIndexOf("<label") > before.lastIndexOf("</label>");
      if (!wrapped && !(has(a, "id") && /htmlFor=/.test(s))) add("A3", "MED", f, line, `<${tag}> without label or aria-label`);
    }
    if (/^(div|span|li|svg|p|section|td|img)$/.test(tag) && has(a, "onClick")) {
      const soft = /aria-hidden|role="(presentation|none)"/.test(a), sev2 = soft ? "LOW" : "MED";
      if (!role) add("A7", sev2, f, line, `onClick on <${tag}> without role${soft ? " (backdrop?)" : ""}: use a <button>`);
      else if (!/\sonKey(Down|Up|Press)/.test(a) && !soft) add("A7", "MED", f, line, `onClick on <${tag} role="${role}"> without key handler`);
      else if (!has(a, "tabIndex") && !soft) add("A7", "MED", f, line, `onClick on <${tag} role="${role}"> without tabIndex`);
    }
  }
  for (const [id, ls] of Object.entries(ids)) if (ls.length > 1) add("A4", "LOW", f, ls[1], `duplicate data-testid="${id}" at lines ${ls.join(", ")} (fine only if mutually exclusive branches)`);
}

// ---- (5) CSS ----
const btnClasses = new Set();
for (const f of tsx.filter((x) => x.startsWith("src/library") && x.endsWith(".tsx"))) for (const m of blank(src[f]).matchAll(TAG)) if (m[1] === "button") for (const c of (m[2].match(/className=(?:"[^"]*"|\{[^}]*\})/) || [""])[0].matchAll(/[a-z][\w]*-[\w-]+/g)) btnClasses.add(c[0]);
const spec = (sel) => {
  const s = sel.replace(/:where\([^)]*\)/g, ""), pe = (s.match(/::[\w-]+/g) || []).length, s2 = s.replace(/::[\w-]+/g, ""), nc = (s2.match(/:not\(/g) || []).length;
  const s3 = s2.replace(/\[[^\]]*\]|\.[\w-]+|#[\w-]+|:[\w-]+(\([^)]*\))?/g, " ");
  return [(s.match(/#[\w-]+/g) || []).length, (s2.match(/\.[\w-]+|\[[^\]]*\]|:[\w-]+/g) || []).length - nc - (s.match(/#[\w-]+/g) || []).length * 0, (s3.match(/(^|[\s>+~])[a-zA-Z][\w-]*/g) || []).length + pe];
};
const cmp = (a, b) => a[0] - b[0] || a[1] - b[1] || a[2] - b[2];
const colorLines = {};
for (const f of css) {
  const s = src[f].replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, " ")), tokens = f.endsWith("tokens.css"), loc = (i) => ln(s, i);
  const hasRM = /prefers-reduced-motion/.test(s + tokensOf(f)), hasFC = /forced-colors/.test(s + tokensOf(f)), hasSup = /@supports/.test(s);
  const globalFV = /:focus-visible/.test(tokensOf(f)), glyphs = [];
  for (const m of s.matchAll(/([^{};]+)\{([^{}]*)\}/g)) {
    const sel = m[1].trim(), body = m[2], bo = m.index + m[0].indexOf("{") + 1, so = m.index + m[1].search(/\S/);
    if (sel.startsWith("@") || /^(from|to|\d+%)$/.test(sel)) continue;
    const decls = [...body.matchAll(/([\w-]+)\s*:\s*([^;]+)(?:;|$)/g)].map((d) => ({ p: d[1], v: d[2].trim(), line: loc(bo + d.index) }));
    const get = (p) => decls.find((d) => d.p === p);
    for (const d of decls) {
      if ((d.p === "font-family" || d.p === "font" || (d.p.startsWith("--") && /font/.test(d.p))) && /-apple-system|SF Pro|BlinkMacSystemFont|Helvetica/.test(d.v) && !/Segoe UI/.test(d.v))
        add("C1", /system-ui/.test(d.v) ? "LOW" : "MED", f, d.line, `${d.p}: ${d.v.slice(0, 60)} lacks "Segoe UI"; put "Segoe UI Variable", "Segoe UI" before -apple-system`);
      if (/^font(-size)?$/.test(d.p)) { const z = d.v.match(/(?:^|\s)(\d*\.?\d+)(px|rem)\b/); if (z && (z[2] === "px" ? +z[1] < 11 : +z[1] < 0.6875)) add("C2", "MED", f, d.line, `font size ${z[1]}${z[2]} is under 11px (${sel.slice(0, 40)})`); }
      if ((d.p === "outline" && /^(none|0)\b/.test(d.v)) || (d.p === "outline-style" && d.v === "none")) {
        const base = (sel.match(/\.[\w-]+/) || [""])[0];
        if (!/:focus-visible|:not\(:focus-visible\)/.test(sel)) add("C3", /:focus-visible/.test(s.replace(sel, "")) && base && s.includes(`${base}:focus-visible`) ? "LOW" : globalFV ? "LOW" : "MED", f, d.line, `outline:${d.v} on ${sel.slice(0, 50)} ${s.includes(`${base}:focus-visible`) ? "(has own :focus-visible rule)" : globalFV ? "(only the global :focus-visible in tokens.css restores it; check specificity)" : "with no :focus-visible replacement"}`);
      }
      if (d.p === "z-index") add("C4", "INFO", f, d.line, `z-index ${d.v} (${sel.slice(0, 40)})`);
      if (/^transition(-property)?$/.test(d.p) && /(^|\s|,)all\b/.test(d.v)) add("C5", "MED", f, d.line, `${d.p}: ${d.v.slice(0, 40)} on ${sel.slice(0, 40)}: list the properties`);
      if (d.p === "backdrop-filter" || d.p === "-webkit-backdrop-filter") { const bg = (get("background") || get("background-color") || { v: "" }).v; if (!hasSup && (!bg || /rgba|hsla|transparent|var\(/.test(bg))) add("C7", "MED", f, d.line, `backdrop-filter on ${sel.slice(0, 40)} without @supports or opaque background fallback`); }
      if (d.p === "-webkit-app-region") add("C8", "INFO", f, d.line, `-webkit-app-region:${d.v} on ${sel.slice(0, 40)}`);
      if (/^(-webkit-)?user-select$/.test(d.p) && d.v === "none") add("C9", /^(html|body|#root|\*)\b/.test(sel) ? "MED" : "INFO", f, d.line, `user-select:none on ${sel.replace(/\s+/g, " ").slice(0, 40)}${/^(html|body|#root|\*)\b/.test(sel) ? " (blocks selecting any text)" : ""}`);
      if (/\b100vh\b/.test(d.v)) add("C10", "LOW", f, d.line, `${d.p}: ${d.v} (use 100% or 100dvh)`);
      if (!tokens && /#[0-9a-fA-F]{3,8}\b|\b(rgb|hsl)a?\(/.test(d.v.replace(/var\([^)]*\)/g, ""))) (colorLines[f] ??= []).push(d.line);
      if (/animation(-name)?$/.test(d.p) && d.v !== "none" && !hasRM) add("C6", "MED", f, d.line, `animation on ${sel.slice(0, 40)} and no prefers-reduced-motion rule in this file or ${top(f)}/tokens.css`);
    }
    if (/::?(before|after)/.test(sel) && (get("content") || {}).v?.replace(/["']/g, "") === "" && decls.some((d) => /^(background|border|mask|-webkit-mask)/.test(d.p))) glyphs.push(decls[0].line);
    const mine = sel.split(/,(?![^(]*\))/).map((x) => x.trim());
    if (f.startsWith("src/library/") && !tokens && decls.some((d) => /^(font|font-family|font-size|font-weight|color|background|background-color|border|border-color|border-width|border-style|cursor)$/.test(d.p)))
      for (const one of mine) {
        const subj = one.split(/[\s>+~]+/).pop(), cls = [...subj.matchAll(/\.([\w-]+)/g)].map((x) => x[1]).filter((c) => btnClasses.has(c)), sp = spec(one);
        if (cls.length && cmp(sp, [0, 1, 2]) <= 0) add("C11", cmp(sp, [0, 1, 2]) < 0 ? "MED" : "LOW", f, loc(so), `"${one.slice(0, 50)}" (${sp}) ${cmp(sp, [0, 1, 2]) < 0 ? "loses to" : "ties with"} "html.library button" (0,1,2) on a <button>: prefix with "html.library" or "button"`);
      }
  }
  if (glyphs.length && !hasFC) add("C12", "MED", f, glyphs[0], `${glyphs.length} glyph(s) drawn with background/border/mask on empty ::before/::after (lines ${glyphs.slice(0, 6).join(", ")}) and no @media (forced-colors: active): add forced-color-adjust or CanvasText/ButtonText colours`);
  if (/@keyframes|transition\s*:/.test(s) && !hasRM && !/animation/.test("")) add("C6", "LOW", f, 1, `transitions/keyframes with no prefers-reduced-motion rule in file or ${top(f)}/tokens.css`);
}
for (const [f, ls] of Object.entries(colorLines)) add("C13", "LOW", f, ls[0], `${ls.length} hard-coded colour(s) outside tokens.css (lines ${ls.slice(0, 8).join(", ")}): use var(--...)`);

// ---- (7) TypeScript hygiene ----
const tsc = JSON.parse(readFileSync(join(ROOT, "tsconfig.json"), "utf8")).compilerOptions;
if (!tsc.strict) add("T1", "HIGH", "tsconfig.json", 1, "strict is off");
for (const o of ["noUncheckedIndexedAccess", "noImplicitReturns", "noImplicitOverride", "forceConsistentCasingInFileNames", "exactOptionalPropertyTypes"]) if (!tsc[o]) add("T1", "LOW", "tsconfig.json", 1, `${o} not enabled`);
if (!existsSync(join(ROOT, ".eslintrc.json")) && !existsSync(join(ROOT, "eslint.config.js"))) add("T1", "LOW", "package.json", 1, "no eslint config (react-hooks/exhaustive-deps would catch effect cleanup bugs)");
let anyN = 0, ign = 0;
for (const f of tsx) {
  const s = blank(src[f]), raw = src[f];
  for (const m of s.matchAll(/:\s*any\b|\bas any\b|<any>|\bany\[\]/g)) { anyN++; add("T2", "LOW", f, ln(s, m.index), "`any`"); }
  for (const m of raw.matchAll(/@ts-(ignore|expect-error|nocheck)|eslint-disable/g)) { ign++; add("T3", "LOW", f, ln(raw, m.index), m[0]); }
  for (const m of s.matchAll(/dangerouslySetInnerHTML|\.innerHTML\s*=|\beval\(|new Function\(/g)) add("T4", "HIGH", f, ln(s, m.index), `${m[0]}: unsafe HTML or code injection`);
  for (const m of s.matchAll(/\bkey=\{\s*(?:`[^`]*\$\{)?\s*(i|j|idx|index|n)\s*\}?\}/g)) add("T5", "MED", f, ln(s, m.index), `key uses array index "${m[1]}": wrong on reorder/delete (Arrange, Timeline, Themes) unless the list is static`);
  for (const m of s.matchAll(/\buseEffect\(/g)) {
    const a = callArgs(s, m.index + m[0].length - 1)[0] ?? "", res = a.match(/addEventListener|setInterval|setTimeout|new \w*Observer|requestAnimationFrame|\blisten\(/g);
    if (res && !/\breturn\s+(\(|function|[A-Za-z_]\w*\s*[;)}])/.test(a)) add("T6", "MED", f, ln(s, m.index), `useEffect starts ${[...new Set(res)].join(", ")} with no cleanup return`);
  }
  for (const m of s.matchAll(/addEventListener\(\s*["'](\w+)["']/g)) if (!new RegExp(`removeEventListener\\(\\s*["']${m[1]}["']`).test(s)) add("T7", "MED", f, ln(s, m.index), `addEventListener("${m[1]}") with no removeEventListener("${m[1]}") in file`);
  for (const [set, clr, sev] of [["setInterval", "clearInterval", "MED"], ["setTimeout", "clearTimeout", "LOW"]]) {
    const hits = [...s.matchAll(new RegExp(`\\b${set}\\(`, "g"))];
    if (hits.length && !s.includes(clr)) add("T8", sev, f, ln(s, hits[0].index), `${hits.length} ${set}() call(s) (lines ${hits.slice(0, 5).map((h) => ln(s, h.index)).join(", ")}) and no ${clr} in file`);
  }
}
add("T2", "INFO", "src", 0, `total: ${anyN} any, ${ign} ts-ignore/eslint-disable`);

// ---- (6) build ----
const vite = readFileSync(join(ROOT, "vite.config.ts"), "utf8"), base = (vite.match(/\bbase\s*:\s*["']([^"']*)["']/) || [])[1];
if (base !== "./" && base !== "") add("D1", "MED", "vite.config.ts", 1, `base is ${base === undefined ? "unset ('/')" : JSON.stringify(base)}: set base: "./" so asset URLs are relative`);
const OUT = join(ROOT, "dist-e");
if (!args.includes("--no-build")) {
  try { execSync("npx vite build --outDir dist-e --emptyOutDir", { cwd: ROOT, stdio: "pipe", timeout: 200000 }); } catch (e) { add("D0", "HIGH", "vite.config.ts", 1, `vite build failed: ${String(e.stdout || e.message).slice(-300)}`); }
}
if (existsSync(OUT)) {
  const dist = walk(OUT), text = (p) => readFileSync(p, "utf8"), jsFiles = dist.filter((p) => /\.js$/.test(p));
  const html = text(join(OUT, "index.html"));
  for (const m of html.matchAll(/\b(?:src|href)="([^"]+)"/g)) {
    if (/^(https?:|data:)/.test(m[1])) continue;
    if (m[1].startsWith("/")) add("D2", "MED", "dist-e/index.html", ln(html, m.index), `absolute URL ${m[1]}: needs vite base "./"`);
    if (!existsSync(join(OUT, m[1].replace(/^\.?\//, "")))) add("D2", "HIGH", "dist-e/index.html", ln(html, m.index), `${m[1]} does not resolve to a file`);
  }
  for (const p of dist.filter((x) => /\.(js|css)$/.test(x))) {
    const t = text(p), r = rel(p).replace("dist-e", "dist-e");
    for (const m of t.matchAll(/url\(\s*["']?\/(?!\/)[^)"']+|["'`]\/assets\/[^"'`]+/g)) add("D3", "MED", r, ln(t, m.index), `absolute path ${m[0].slice(0, 60)}`);
  }
  const sizes = dist.filter((p) => !p.endsWith(".map")).map((p) => ({ f: rel(p).replace("dist-e/", ""), kb: statSync(p).size / 1024, gz: gzipSync(readFileSync(p)).length / 1024 })).sort((a, b) => b.kb - a.kb);
  add("D4", "INFO", "dist-e", 0, `total ${sizes.reduce((a, b) => a + b.kb, 0).toFixed(0)} KB; largest: ${sizes.slice(0, 5).map((x) => `${x.f} ${x.kb.toFixed(0)}KB (gz ${x.gz.toFixed(0)})`).join("; ")}`);
  for (const x of sizes) if (/\.js$/.test(x.f) && x.kb > 500) add("D4", "MED", `dist-e/${x.f}`, 0, `chunk is ${x.kb.toFixed(0)} KB (over 500 KB): split or lazy load`);
  for (const tok of ["__annoteLib", "__annote", "#lab", "ProtoLab", "proto-lab", "Unknown word"]) {
    const hit = jsFiles.filter((p) => text(p).includes(tok)).map(rel);
    if (hit.length) add("D5", tok === "Unknown word" ? "INFO" : "MED", hit[0], 0, `"${tok}" is in the production bundle (${hit.length} file(s)): gate with import.meta.env.DEV or a dynamic import`);
  }
  const maps = dist.filter((p) => p.endsWith(".map") || /sourceMappingURL/.test(p.endsWith(".js") ? text(p) : ""));
  if (maps.length) add("D6", "MED", rel(maps[0]), 0, `source maps shipped (${maps.length} file(s)): set build.sourcemap false`);
  rmSync(OUT, { recursive: true, force: true });
}

// ---- report ----
mkdirSync(join(ROOT, ".audit/e"), { recursive: true });
writeFileSync(join(ROOT, ".audit/e/findings.json"), JSON.stringify(F, null, 1));
const order = { HIGH: 0, MED: 1, LOW: 2, INFO: 3 }, c = {};
for (const x of F) c[x.sev] = (c[x.sev] || 0) + 1;
for (const x of F.filter((x) => x.sev !== "INFO" && (x.sev !== "LOW" || args.includes("--verbose"))).sort((a, b) => order[a.sev] - order[b.sev] || a.file.localeCompare(b.file) || a.line - b.line)) console.log(`${x.sev} ${x.id} ${x.file}:${x.line} ${x.msg}`);
if (args.includes("--verbose")) for (const x of F.filter((x) => x.sev === "INFO")) console.log(`INFO ${x.id} ${x.file}:${x.line} ${x.msg}`);
console.log(`\n${JSON.stringify(c)} (LOW and INFO hidden unless --verbose; all in .audit/e/findings.json)`);
process.exit(c.HIGH ? 1 : 0);
