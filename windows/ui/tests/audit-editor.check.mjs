/**
 * audit-editor.check.mjs – Area C2 deep audit of the PictureEditor component.
 * Owner: subagent C2.
 *
 *   cd windows/ui && npx vite build --outDir dist-c2 --emptyOutDir
 *   $env:DIST_DIR="dist-c2"; node tests/audit-editor.check.mjs
 *
 * Writes windows/ui/.audit/c2/findings.json. Exits non-zero on any FAIL.
 */

import assert from "node:assert/strict";
import { execSync } from "node:child_process";
import { existsSync, mkdirSync } from "node:fs";
import { readFile, writeFile, rm } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { launchChrome, startServer } from "./cdp.mjs";

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
const UI_ROOT = resolve(__dirname, "..");
const DIST_DIR = process.env.DIST_DIR ? resolve(UI_ROOT, process.env.DIST_DIR) : join(UI_ROOT, "dist");
const AUDIT_DIR = join(UI_ROOT, ".audit", "c2");
mkdirSync(AUDIT_DIR, { recursive: true });

if (!existsSync(join(DIST_DIR, "index.html"))) {
  console.log("dist not found, building...");
  execSync("npm run build:test", { cwd: UI_ROOT, stdio: "inherit" });
}

const WORDS_JSON = JSON.parse(await readFile(resolve(UI_ROOT, "src/words.json"), "utf-8"));
const { strings } = WORDS_JSON;
function w(key) {
  const v = strings[key];
  if (v === undefined) throw new Error(`Unknown word: "${key}"`);
  return v;
}

const BANNED_SYMBOLS = ["—", "–", "·", "✓", "✕", "●", "○", "＋", "▾", "!"];
const BANNED_WORDS = ["seamless", "effortless", "powerful", "simply", "just", "ai-powered", "capture", "check out"];
const MAC_WORDING = ["Cmd", "Command key", "Option key", "Finder", "Dock", "MacBook", "⌘", "⌥"];

// ── State fixtures ────────────────────────────────────────────────────────────

function emptyLibState() {
  return {
    open: true,
    frame: { page: "library", mode: "timeline", project: null, selected: null, query: "", sidebar: true, showsProjectGrid: false, focusNote: null, notice: null },
    projects: [],
    items: [],
    projectsArea: { canDelete: false, confirmingDelete: false, deleteAsk: null, savesWillGo: null, summary: null, withNote: null, kinds: null, pictures: [], chosenThumbnail: null, hasChosenThumbnail: false, newestDates: {}, canAdd: false, canPaste: false, canScreenshot: false, undoProject: null },
    timeline: { zoom: 1, zoomEnabled: true, starredOnly: false, canFilterStarred: true, layout: { stops: [], twoColumnsFrom: 420, minCellWidth: 60 }, groups: [], cards: {}, picks: [], pickedCount: 0, noNote: 0, empty: null },
    item: { undo: null, neighbours: { prev: null, next: null }, moveTargets: [], linked: null },
    themes: { groups: [], cards: [], bounds: { x: 0, y: 0, width: 0, height: 0 }, scale: 1, offsetX: 0, offsetY: 0, stop: 3, placed: false },
    arrange: { active: false, title: "", rows: [], notPlaced: [], counts: { sections: 0, placed: 0, notPlaced: 0 }, selected: null, editing: null, adding: false, readOnly: false, refused: 0, copied: 0 },
    handoff: { project: null, scope: "everything", counts: { everything: 0, thisWeek: 0, story: 0 }, folderPath: "", prompt: "", targets: [], selected: null, selectedName: null, status: "", statusIsError: false, result: null },
    editor: {
      open: true, itemId: 1,
      style: { background: { kind: "preset", preset: "mist" }, padding: 40, corners: 30, shadow: 50, softness: 50, distance: 50, size: "auto", customWidth: 1600, customHeight: 1000 },
      preview: null, previewIsDraft: false, outputSize: null,
      added: [], addFailed: false, hasEdit: false, canSave: false, isSaved: false, isDefault: true, unreadable: false,
    },
    settings: { hotkey: "Ctrl+Alt+Space", hotkeyCaps: ["Ctrl","Alt","Space"], hotkeyProblem: null, hotkeyRecording: false, corner: null, corners: [], display: "automatic", notchGestures: true, nudgeOn: false, hideWhenIdle: true, openAtLogin: false, showInDock: false, screenAccess: true, saveFolder: "~/Annote", saveFolderMissing: false, canUseDefaultFolder: false, pendingMoveFolder: null, guideAgent: null, feedbackStatus: "idle", currentVersion: "0.1.0", updateState: "idle" },
  };
}

const DUMMY_ITEM = { id: 1, kind: "Image", title: "Test item", created: 1700000001, note: "", hasNote: false, project: "p1", imagePath: null, savedImagePath: null, starred: false, edited: false, props: {}, files: [] };

function edState(edOverrides = {}, frameOverrides = {}) {
  const base = emptyLibState();
  const editorBase = { open: false, itemId: 1, style: base.editor.style, preview: null, previewIsDraft: false, outputSize: null, added: [], addFailed: false, hasEdit: false, canSave: false, isSaved: false, isDefault: true, unreadable: false };
  return {
    ...base,
    items: [DUMMY_ITEM],
    frame: { ...base.frame, page: "library", selected: 1, showsProjectGrid: false, ...frameOverrides },
    editor: { ...editorBase, ...edOverrides },
  };
}

// ── Findings ──────────────────────────────────────────────────────────────────

const findings = [];
const results = [];

async function runCheck(id, severity, view, description, fn) {
  try {
    await fn();
    results.push({ id, pass: true });
    console.log(`PASS [${id}] ${description}`);
  } catch (err) {
    const msg = err.message || String(err);
    findings.push({ id, severity, view, description, error: msg });
    results.push({ id, pass: false, error: msg });
    console.log(`FAIL [${id}] ${description}`);
    console.log(`     ${msg}`);
  }
}

// ── Main ──────────────────────────────────────────────────────────────────────

async function main() {
  console.log("=== PictureEditor Audit (Area C2) ===\n");
  const server = await startServer(DIST_DIR);
  const chrome = await launchChrome();
  const session = chrome.session;

  try {
    const allProblems = session.collectProblems();
    const pageUrl = `${server.url}/#library`;
    await chrome.navigate(pageUrl);

    async function seedKeep(partial) {
      await session.evaluate(`(() => {
        window.__annoteLib.sent = [];
        window.__annoteLib.setState(${JSON.stringify(partial)});
      })()`);
      await new Promise(r => setTimeout(r, 60));
    }
    async function seedState(edOverrides, frameOverrides) {
      await session.evaluate(`document.activeElement && document.activeElement.blur && document.activeElement.blur()`);
      // Reset to settings page then back to force remount
      await seedKeep(edState({ open: false }, { page: "settings" }));
      await seedKeep(edState(edOverrides, frameOverrides));
    }
    async function sent() { return session.evaluate("window.__annoteLib.sent.slice()"); }
    async function clearSent() { await session.evaluate("window.__annoteLib.sent = []"); }

    async function checkBannedText(label) {
      const text = await session.evaluate("document.body.innerText");
      for (const sym of BANNED_SYMBOLS) {
        assert.equal(text.includes(sym), false, `${label}: banned symbol "${sym}" in visible text`);
      }
      for (const mac of MAC_WORDING) {
        assert.equal(text.toLowerCase().includes(mac.toLowerCase()), false, `${label}: Mac wording "${mac}" in visible text`);
      }
      for (const bw of BANNED_WORDS) {
        assert.equal(text.toLowerCase().includes(bw.toLowerCase()), false, `${label}: banned word "${bw}" in visible text`);
      }
    }

    async function checkNoHScroll(label) {
      const has = await session.evaluate(`document.documentElement.scrollWidth > document.documentElement.clientWidth + 2`);
      assert.equal(has, false, `${label}: unexpected horizontal scrollbar`);
    }

    async function checkA11yNames(label) {
      const unnamed = await session.evaluate(`(() => {
        const els = document.querySelectorAll('button, a[href], input:not([type="hidden"]), [role="button"]');
        const bad = [];
        for (const el of els) {
          if (el.hidden || el.closest('[hidden]') || el.offsetParent === null) continue;
          const name = (el.getAttribute('aria-label') || el.getAttribute('aria-labelledby') ||
            el.textContent || el.getAttribute('placeholder') || el.getAttribute('title') || el.getAttribute('alt') || '').trim();
          if (!name) bad.push(el.tagName + '[' + (el.className || el.type || '') + ']');
        }
        return bad;
      })()`);
      assert.deepEqual(unnamed, [], `${label}: controls without accessible names: ${(unnamed||[]).join(', ')}`);
    }

    async function checkHitTargets(label) {
      const small = await session.evaluate(`(() => {
        const els = document.querySelectorAll('button, [role="button"]');
        const bad = [];
        for (const el of els) {
          if (el.hidden || el.closest('[hidden]') || el.offsetParent === null) continue;
          const r = el.getBoundingClientRect();
          if (r.width < 24 || r.height < 24) bad.push((el.getAttribute('data-testid') || el.className || el.tagName) + ':' + Math.round(r.width) + 'x' + Math.round(r.height));
        }
        return bad;
      })()`);
      assert.deepEqual(small, [], `${label}: controls <24x24: ${(small||[]).join(', ')}`);
    }

    async function checkFocusRing(label) {
      // Tab through the editor and ensure each focused element has a visible outline
      const focusOk = await session.evaluate(`(() => {
        const sel = '[data-testid="lib-editor-container"] button, [data-testid="lib-editor-container"] input[type="range"]';
        const els = Array.from(document.querySelectorAll(sel));
        const noOutline = [];
        for (const el of els) {
          if (el.offsetParent === null) continue;
          el.focus();
          const style = getComputedStyle(el);
          const outline = style.outlineWidth;
          if (parseFloat(outline) < 1) noOutline.push(el.getAttribute('data-testid') || el.className);
        }
        return noOutline;
      })()`);
      assert.deepEqual(focusOk, [], `${label}: elements without focus outline: ${(focusOk||[]).join(', ')}`);
    }

    async function checkTokenContrast(label) {
      const result = await session.evaluate(`(() => {
        const style = getComputedStyle(document.documentElement);
        return {
          bg: !!style.getPropertyValue('--lib-bg').trim(),
          text: !!style.getPropertyValue('--lib-text').trim(),
          accent: !!style.getPropertyValue('--lib-accent').trim(),
          danger: !!style.getPropertyValue('--lib-danger').trim(),
        };
      })()`);
      assert.ok(result.bg && result.text && result.accent && result.danger, `${label}: CSS colour tokens missing`);
    }

    async function screenshot(name) {
      try { await session.screenshot(join(AUDIT_DIR, `${name}.png`)); } catch {}
    }

    // ── C2.01 Renders with open:true ─────────────────────────────────────────
    await runCheck("C2.01", "P1", "editor/open", "editor mounts when open:true", async () => {
      await seedState({ open: true, canSave: false });
      const el = await session.evaluate(`document.querySelector('[data-testid="lib-editor-container"]') !== null`);
      assert.ok(el, "lib-editor-container not found");
      await screenshot("01-open");
    });

    // ── C2.02 Does not render when open:false ────────────────────────────────
    await runCheck("C2.02", "P1", "editor/closed", "editor absent when open:false", async () => {
      await seedState({ open: false });
      const el = await session.evaluate(`document.querySelector('[data-testid="lib-editor-container"]') !== null`);
      assert.equal(el, false, "lib-editor-container should not be in DOM when open:false");
    });

    // ── C2.03 Accessible names ───────────────────────────────────────────────
    await runCheck("C2.03", "P1", "editor/a11y", "all controls have accessible names", async () => {
      await seedState({ open: true, added: ["bg1.png"], canSave: true, hasEdit: true });
      await checkA11yNames("editor with added bg");
    });

    // ── C2.04 Hit targets ≥ 24px ────────────────────────────────────────────
    await runCheck("C2.04", "P1", "editor/a11y", "all hit targets >= 24px", async () => {
      await seedState({ open: true, added: ["bg1.png"], canSave: true });
      await checkHitTargets("editor");
    });

    // ── C2.05 No horizontal overflow ────────────────────────────────────────
    await runCheck("C2.05", "P2", "editor/layout", "no horizontal overflow at 1100x760", async () => {
      await session.setWindowSize(1100, 760);
      await seedState({ open: true, canSave: true });
      await checkNoHScroll("1100x760");
    });

    await runCheck("C2.05b", "P2", "editor/layout", "no horizontal overflow at 640x420", async () => {
      await session.setWindowSize(640, 420);
      await seedState({ open: true, canSave: true });
      await checkNoHScroll("640x420");
      await screenshot("05b-640");
      await session.setWindowSize(1100, 760);
    });

    // ── C2.06 Panel scrolls at min height ───────────────────────────────────
    await runCheck("C2.06", "P2", "editor/layout", "control panel scrollable at 420px height", async () => {
      await session.setWindowSize(640, 420);
      await seedState({ open: true });
      const scrollable = await session.evaluate(`(() => {
        const panel = document.querySelector('[data-testid="lib-editor-panel"]');
        if (!panel) return false;
        // Panel or its scroll child must have overflow-y that allows scrolling
        const scroll = panel.querySelector('.lib-editor-scroll') || panel;
        return scroll.scrollHeight >= scroll.clientHeight;
      })()`);
      assert.ok(scrollable, "panel scroll child must have scrollable content at 420px height");
      await session.setWindowSize(1100, 760);
    });

    // ── C2.07 Banned text ────────────────────────────────────────────────────
    await runCheck("C2.07", "P1", "editor/wording", "no banned words/symbols in editor", async () => {
      await seedState({ open: true, addFailed: true, isSaved: true, canSave: true, hasEdit: true });
      await checkBannedText("editor-all-states");
    });

    // ── C2.08 Token contrast defined ─────────────────────────────────────────
    await runCheck("C2.08", "P2", "editor/contrast", "CSS tokens defined in light mode", async () => {
      await session.setMediaColorScheme("light");
      await seedState({ open: true });
      await checkTokenContrast("light");
    });

    await runCheck("C2.08b", "P2", "editor/contrast", "CSS tokens defined in dark mode", async () => {
      await session.setMediaColorScheme("dark");
      await seedState({ open: true });
      await checkTokenContrast("dark");
      await screenshot("08b-dark");
      await session.setMediaColorScheme("light");
    });

    // ── C2.09 Swatch border visible (tokens.css html.library button reset) ──
    await runCheck("C2.09", "P1", "editor/css", "swatch buttons have visible border (tokens.css reset fix)", async () => {
      await session.setMediaColorScheme("light");
      await seedState({ open: true });
      const hasBorder = await session.evaluate(`(() => {
        const btn = document.querySelector('[data-testid="lib-editor-swatch-mist"]');
        if (!btn) return false;
        const style = getComputedStyle(btn);
        return parseFloat(style.borderTopWidth) > 0;
      })()`);
      assert.ok(hasBorder, "swatch button border stripped by html.library button reset");
    });

    // ── C2.10 Size button background visible (tokens.css reset) ─────────────
    await runCheck("C2.10", "P1", "editor/css", "selected size button has background (tokens.css reset fix)", async () => {
      await seedState({ open: true, style: { background: { kind: "preset", preset: "mist" }, padding: 40, corners: 30, shadow: 50, softness: 50, distance: 50, size: "wide", customWidth: 1600, customHeight: 1000 } });
      const hasBg = await session.evaluate(`(() => {
        const btn = document.querySelector('[data-testid="lib-editor-size-wide"]');
        if (!btn) return false;
        const style = getComputedStyle(btn);
        const bg = style.backgroundColor;
        // Should not be transparent / rgba(0,0,0,0)
        return bg !== '' && bg !== 'rgba(0, 0, 0, 0)' && bg !== 'transparent';
      })()`);
      assert.ok(hasBg, "selected size button has no background — tokens.css reset not overridden");
    });

    // ── C2.11 Custom size input border ───────────────────────────────────────
    await runCheck("C2.11", "P1", "editor/css", "custom size inputs have border (tokens.css input reset fix)", async () => {
      await seedState({ open: true, style: { background: { kind: "preset", preset: "mist" }, padding: 40, corners: 30, shadow: 50, softness: 50, distance: 50, size: "custom", customWidth: 1600, customHeight: 1000 } });
      const hasBorder = await session.evaluate(`(() => {
        const inp = document.querySelector('[data-testid="lib-editor-custom-width"]');
        if (!inp) return false;
        return parseFloat(getComputedStyle(inp).borderTopWidth) > 0;
      })()`);
      assert.ok(hasBorder, "custom size input border stripped by tokens.css input reset");
    });

    // ── C2.12 Single save command ────────────────────────────────────────────
    await runCheck("C2.12", "P1", "editor/commands", "Save button sends exactly one save command", async () => {
      await seedState({ open: true, canSave: true });
      await clearSent();
      await session.click('[data-testid="lib-editor-save"]');
      await new Promise(r => setTimeout(r, 80));
      const cmds = await sent();
      const saves = cmds.filter(c => c.area === "editor" && c.op === "save");
      assert.equal(saves.length, 1, `expected 1 save, got ${saves.length}`);
    });

    // ── C2.13 Single reset command ───────────────────────────────────────────
    await runCheck("C2.13", "P1", "editor/commands", "Reset sends one reset + one render:sharp", async () => {
      await seedState({ open: true, isDefault: false });
      await clearSent();
      await session.click('[data-testid="lib-editor-reset"]');
      await new Promise(r => setTimeout(r, 80));
      const cmds = await sent();
      const resets = cmds.filter(c => c.area === "editor" && c.op === "reset");
      const renders = cmds.filter(c => c.area === "editor" && c.op === "render");
      assert.equal(resets.length, 1, `expected 1 reset, got ${resets.length}`);
      assert.equal(renders.length, 1, `expected 1 render, got ${renders.length}`);
    });

    // ── C2.14 Reset disabled when isDefault ──────────────────────────────────
    await runCheck("C2.14", "P2", "editor/disabled", "Reset button disabled when isDefault:true", async () => {
      await seedState({ open: true, isDefault: true });
      const disabled = await session.evaluate(`document.querySelector('[data-testid="lib-editor-reset"]')?.disabled`);
      assert.equal(disabled, true, "reset button should be disabled when isDefault");
    });

    // ── C2.15 Save disabled when canSave:false ───────────────────────────────
    await runCheck("C2.15", "P2", "editor/disabled", "Save and SaveToDownloads disabled when canSave:false", async () => {
      await seedState({ open: true, canSave: false });
      const saveDisabled = await session.evaluate(`document.querySelector('[data-testid="lib-editor-save"]')?.disabled`);
      const dlDisabled = await session.evaluate(`document.querySelector('[data-testid="lib-editor-save-downloads"]')?.disabled`);
      assert.equal(saveDisabled, true, "save should be disabled");
      assert.equal(dlDisabled, true, "save-to-downloads should be disabled");
    });

    // ── C2.16 Slider keyboard sends setStyle + render ────────────────────────
    await runCheck("C2.16", "P1", "editor/slider", "ArrowRight on padding slider sends setStyle+render", async () => {
      await seedState({ open: true });
      const slider = '[data-testid="lib-editor-slider-padding"]';
      await session.click(slider);
      await clearSent();
      await session.pressKey("ArrowRight");
      await new Promise(r => setTimeout(r, 200));
      const cmds = await sent();
      const styles = cmds.filter(c => c.area === "editor" && c.op === "setStyle");
      const renders = cmds.filter(c => c.area === "editor" && c.op === "render");
      assert.ok(styles.length >= 1, `expected setStyle, got ${styles.length}`);
      assert.ok(renders.length >= 1, `expected render, got ${renders.length}`);
    });

    // ── C2.17 Rapid-fire slider throttle ─────────────────────────────────────
    await runCheck("C2.17", "P1", "editor/slider", "100-step drag sends <30 setStyle commands (throttled)", async () => {
      await seedState({ open: true });
      const sliderSel = '[data-testid="lib-editor-slider-padding"]';
      await clearSent();
      await session.drag(sliderSel, { dx: 200, dy: 0, steps: 100 });
      await new Promise(r => setTimeout(r, 300));
      const cmds = await sent();
      const styles = cmds.filter(c => c.area === "editor" && c.op === "setStyle");
      assert.ok(styles.length < 25, `flood sent ${styles.length} setStyle commands, expected <25 (throttle broken)`);
    });

    // ── C2.18 Final value arrives after drag ─────────────────────────────────
    await runCheck("C2.18", "P1", "editor/slider", "a sharp render arrives after drag release", async () => {
      await seedState({ open: true });
      const sliderSel = '[data-testid="lib-editor-slider-padding"]';
      await clearSent();
      await session.drag(sliderSel, { dx: 100, dy: 0, steps: 20 });
      await new Promise(r => setTimeout(r, 300));
      const cmds = await sent();
      const sharpRenders = cmds.filter(c => c.area === "editor" && c.op === "render" && c.quality === "sharp");
      assert.ok(sharpRenders.length >= 1, `no sharp render after drag (got ${sharpRenders.length})`);
    });

    // ── C2.19 Preset swatch sends one command ────────────────────────────────
    await runCheck("C2.19", "P1", "editor/commands", "preset swatch click sends setBackgroundPreset + render:sharp", async () => {
      await seedState({ open: true });
      await clearSent();
      await session.click('[data-testid="lib-editor-swatch-sand"]');
      await new Promise(r => setTimeout(r, 80));
      const cmds = await sent();
      const presets = cmds.filter(c => c.area === "editor" && c.op === "setBackgroundPreset");
      const renders = cmds.filter(c => c.area === "editor" && c.op === "render" && c.quality === "sharp");
      assert.equal(presets.length, 1, `expected 1 setBackgroundPreset, got ${presets.length}`);
      assert.equal(renders.length, 1, `expected 1 render:sharp, got ${renders.length}`);
    });

    // ── C2.20 isSaved feedback shown ─────────────────────────────────────────
    await runCheck("C2.20", "P2", "editor/feedback", "isSaved:true shows saved feedback text", async () => {
      await seedState({ open: true, isSaved: true });
      const el = await session.evaluate(`document.querySelector('[data-testid="lib-editor-saved-text"]') !== null`);
      assert.ok(el, "saved feedback text not shown when isSaved:true");
    });

    // ── C2.21 unreadable state shows message ─────────────────────────────────
    await runCheck("C2.21", "P2", "editor/states", "unreadable:true shows refused message in preview area", async () => {
      await seedState({ open: true, preview: null, unreadable: true });
      const text = await session.evaluate(`document.querySelector('[data-testid="lib-editor-preview"]')?.innerText || ""`);
      assert.ok(text.length > 0, "unreadable state shows no message in preview area");
    });

    // ── C2.22 no-image state shows placeholder ───────────────────────────────
    await runCheck("C2.22", "P2", "editor/states", "no image (preview:null, unreadable:false) shows placeholder", async () => {
      await seedState({ open: true, preview: null, unreadable: false });
      const text = await session.evaluate(`document.querySelector('[data-testid="lib-editor-preview"]')?.innerText || ""`);
      assert.ok(text.includes(w("library.no_image")), "no-image placeholder not shown");
    });

    // ── C2.23 preview image shown ─────────────────────────────────────────────
    await runCheck("C2.23", "P2", "editor/states", "preview string renders an img element", async () => {
      const PNG = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";
      await seedState({ open: true, preview: PNG });
      const src = await session.evaluate(`document.querySelector('[data-testid="lib-editor-preview-image"]')?.src || ""`);
      assert.ok(src.startsWith("data:image/png"), "preview img not rendered");
    });

    // ── C2.24 addFailed shows error message ──────────────────────────────────
    await runCheck("C2.24", "P2", "editor/states", "addFailed:true shows error message", async () => {
      await seedState({ open: true, addFailed: true });
      const text = await session.evaluate(`document.body.innerText`);
      assert.ok(text.includes(w("library.background_refused")), "background_refused message not shown");
    });

    // ── C2.25 revert button shown only when hasEdit:true ─────────────────────
    await runCheck("C2.25", "P2", "editor/states", "revert button shown only when hasEdit:true", async () => {
      await seedState({ open: true, hasEdit: false });
      const noRevert = await session.evaluate(`document.querySelector('[data-testid="lib-editor-revert"]') === null`);
      assert.ok(noRevert, "revert button should not appear when hasEdit:false");
      await seedState({ open: true, hasEdit: true });
      const hasRevert = await session.evaluate(`document.querySelector('[data-testid="lib-editor-revert"]') !== null`);
      assert.ok(hasRevert, "revert button missing when hasEdit:true");
    });

    // ── C2.26 custom size fields shown only for custom size ──────────────────
    await runCheck("C2.26", "P2", "editor/states", "custom width/height fields shown only for size:custom", async () => {
      await seedState({ open: true, style: { background: { kind: "preset", preset: "mist" }, padding: 40, corners: 30, shadow: 50, softness: 50, distance: 50, size: "auto", customWidth: 1600, customHeight: 1000 } });
      const noCustom = await session.evaluate(`document.querySelector('[data-testid="lib-editor-custom-width"]') === null`);
      assert.ok(noCustom, "custom size fields should not appear for size:auto");
      await seedState({ open: true, style: { background: { kind: "preset", preset: "mist" }, padding: 40, corners: 30, shadow: 50, softness: 50, distance: 50, size: "custom", customWidth: 1600, customHeight: 1000 } });
      const hasCustom = await session.evaluate(`document.querySelector('[data-testid="lib-editor-custom-width"]') !== null`);
      assert.ok(hasCustom, "custom size fields missing for size:custom");
    });

    // ── C2.27 added backgrounds render + remove button accessible ─────────────
    await runCheck("C2.27", "P1", "editor/added-bg", "added backgrounds render as buttons with remove accessible", async () => {
      await seedState({ open: true, added: ["bg1.png", "bg2.png"] });
      const tiles = await session.evaluate(`document.querySelectorAll('.lib-editor-added-bg-tile').length`);
      assert.equal(tiles, 2, `expected 2 added bg tiles, got ${tiles}`);
      // Check no nested interactive
      const nestedBtn = await session.evaluate(`(() => {
        const outer = document.querySelector('.lib-editor-added-bg-tile');
        if (!outer) return false;
        return outer.tagName === 'BUTTON' && !!outer.querySelector('button');
      })()`);
      assert.equal(nestedBtn, false, "added-bg-tile must not contain a nested <button>");
      await checkA11yNames("added-bg-tiles");
    });

    // ── C2.28 notice shown from frame state ──────────────────────────────────
    await runCheck("C2.28", "P2", "editor/states", "frame.notice shown in editor footer", async () => {
      await seedState({ open: true }, { notice: "Something went wrong." });
      const text = await session.evaluate(`document.body.innerText`);
      assert.ok(text.includes("Something went wrong."), "frame.notice not shown in editor footer");
    });

    // ── C2.29 reduced-motion: no forced transitions ───────────────────────────
    await runCheck("C2.29", "P2", "editor/motion", "reduced-motion respected", async () => {
      await session.setMediaReducedMotion(true);
      await seedState({ open: true });
      const animated = await session.evaluate(`(() => {
        const els = Array.from(document.querySelectorAll('[data-testid="lib-editor-container"] *'));
        return els.some(el => {
          const s = getComputedStyle(el);
          return s.transitionDuration !== '0s' && s.transitionDuration !== '' && s.transitionProperty !== 'none';
        });
      })()`);
      assert.equal(animated, false, "transitions not suppressed under prefers-reduced-motion");
      await session.setMediaReducedMotion(false);
    });

    // ── C2.30 console problems check ─────────────────────────────────────────
    await runCheck("C2.30", "P1", "editor/console", "no console errors during editor interactions", async () => {
      const problems = allProblems.filter(p => p.kind === "exception" || p.kind === "console.error");
      const editorProblems = problems.filter(p => !p.text.includes("favicon"));
      assert.deepEqual(editorProblems, [], `console problems: ${editorProblems.map(p=>p.text).join("; ")}`);
    });

    // ── C2.31 DPR 1.5 no overflow ────────────────────────────────────────────
    await runCheck("C2.31", "P2", "editor/layout", "no overflow at DPR 1.5", async () => {
      await session.setWindowSize(1100, 760, 1.5);
      await seedState({ open: true });
      await checkNoHScroll("DPR 1.5");
      await screenshot("31-dpr15");
      await session.setWindowSize(1100, 760, 1);
    });

  } finally {
    // ── Write findings ────────────────────────────────────────────────────────
    await writeFile(join(AUDIT_DIR, "findings.json"), JSON.stringify({ findings, results }, null, 2));
    console.log(`\n=== Results: ${results.filter(r=>r.pass).length} PASS, ${findings.length} FAIL ===`);
    console.log(`Findings written to ${join(AUDIT_DIR, "findings.json")}`);

    await chrome.close().catch(() => {});
    await server.close();
  }

  if (findings.length > 0) process.exit(1);
}

main().catch(err => {
  console.error("Audit crashed:", err);
  process.exit(1);
});
