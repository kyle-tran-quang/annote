/**
 * audit-handoff.check.mjs – Area C3 deep audit of Library Handoff section.
 * Run with: DIST_DIR=dist-c3 node tests/audit-handoff.check.mjs
 */
import assert from "node:assert/strict";
import { existsSync, mkdirSync } from "node:fs";
import { writeFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { launchChrome, startServer } from "./cdp.mjs";

const __filename = fileURLToPath(import.meta.url);
const UI_ROOT = resolve(dirname(__filename), "..");
const DIST_DIR = process.env.DIST_DIR ? resolve(UI_ROOT, process.env.DIST_DIR) : join(UI_ROOT, "dist");
const AUDIT_DIR = join(UI_ROOT, ".audit", "c3");
mkdirSync(AUDIT_DIR, { recursive: true });

const BANNED_SYMBOLS = ["—", "–", "·", "✓", "✕", "●", "○", "＋", "▾", "!"];
const MAC_WORDS = ["Finder", "Terminal", ".app", "macOS", "Cmd", "Option", "on this Mac"];

function handoffState(hOver = {}, pOver = {}) {
  const p = { id: "p1", name: "Alpha", about: "", coverPath: null, itemCount: 10, newest: 1700000000, headings: {}, active: true, ...pOver };
  return {
    open: true,
    frame: { page: "project", mode: "timeline", project: p.id, selected: null, query: "", sidebar: true, showsProjectGrid: true, focusNote: null, notice: null },
    projects: [p],
    items: [],
    projectsArea: { canDelete: false, confirmingDelete: false, deleteAsk: null, savesWillGo: null, summary: null, withNote: null, kinds: null, pictures: [], chosenThumbnail: null, hasChosenThumbnail: false, newestDates: {}, canAdd: false, canPaste: false, canScreenshot: false, undoProject: null },
    timeline: { zoom: 1, zoomEnabled: true, starredOnly: false, canFilterStarred: true, layout: { stops: [], twoColumnsFrom: 420, minCellWidth: 60 }, groups: [], cards: {}, picks: [], pickedCount: 0, noNote: 0, empty: null },
    item: { undo: null, neighbours: { prev: null, next: null }, moveTargets: [], linked: null },
    themes: { groups: [], cards: [], bounds: { x: 0, y: 0, width: 0, height: 0 }, scale: 1, offsetX: 0, offsetY: 0, stop: 3, placed: false },
    arrange: { active: false, title: "", rows: [], notPlaced: [], counts: { sections: 0, placed: 0, notPlaced: 0 }, selected: null, editing: null, adding: false, readOnly: false, refused: 0, copied: 0 },
    handoff: { project: "p1", scope: "everything", counts: { everything: 10, thisWeek: 5, story: 2 }, folderPath: "C:\\Users\\User\\Annote\\Alpha\\handoff", prompt: "Export prompt text\nLine 2 instructions", targets: [{ name: "VS Code", path: "C:\\Program Files\\VSCode\\Code.exe" }], selected: "C:\\Program Files\\VSCode\\Code.exe", selectedName: "VS Code", status: "Ready", statusIsError: false, result: null, ...hOver },
    editor: { open: false, itemId: null, style: { background: { kind: "preset", preset: "mist" }, padding: 40, corners: 30, shadow: 50, softness: 50, distance: 50, size: "auto", customWidth: 1600, customHeight: 1000 }, preview: null, previewIsDraft: false, outputSize: null, added: [], addFailed: false, hasEdit: false, canSave: false, isSaved: false, isDefault: true, unreadable: false },
    settings: { hotkey: "Ctrl+Alt+Space", hotkeyCaps: ["Ctrl", "Alt", "Space"], hotkeyProblem: null, hotkeyRecording: false, corner: null, corners: [], display: "automatic", notchGestures: true, nudgeOn: false, hideWhenIdle: true, openAtLogin: false, showInDock: false, screenAccess: true, saveFolder: "~/Annote", saveFolderMissing: false, canUseDefaultFolder: false, pendingMoveFolder: null, guideAgent: null, feedbackStatus: "idle", currentVersion: "0.1.0", updateState: "idle" },
  };
}

const findings = [];
async function runCheck(id, desc, fn) {
  try {
    await fn();
    console.log(`PASS [${id}] ${desc}`);
  } catch (err) {
    const msg = err.message || String(err);
    findings.push({ id, desc, error: msg });
    console.log(`FAIL [${id}] ${desc}: ${msg}`);
  }
}

async function main() {
  console.log("=== Library Handoff Audit (Area C3) ===\n");
  const server = await startServer(DIST_DIR);
  const chrome = await launchChrome();
  const session = chrome.session;
  session.collectProblems();

  try {
    await chrome.navigate(`${server.url}/#library`);

    async function setHandoff(hOver = {}, pOver = {}) {
      const st = handoffState(hOver, pOver);
      await session.evaluate(`(() => {
        window.__annoteLib.sent = [];
        window.__annoteLib.setState(${JSON.stringify(st)});
      })()`);
      await new Promise((r) => setTimeout(r, 40));
    }
    const getSent = () => session.evaluate("window.__annoteLib.sent.slice()");
    const clearSent = () => session.evaluate("window.__annoteLib.sent = []");

    // 1. Scopes: counts 0 & large, semantics, commands
    await runCheck("1.1", "Scopes render counts, radio semantics, disable on 0", async () => {
      await setHandoff({ counts: { everything: 5000, thisWeek: 0, story: 250 }, scope: "everything" });
      const role = await session.evaluate(`document.querySelector('.lib-handoff-scopes')?.getAttribute('role')`);
      assert.equal(role, "radiogroup");
      const evChecked = await session.evaluate(`document.querySelector('[data-testid="lib-handoff-scope-everything"]')?.getAttribute('aria-checked')`);
      assert.equal(evChecked, "true");
      const twDisabled = await session.evaluate(`document.querySelector('[data-testid="lib-handoff-scope-thisWeek"]')?.hasAttribute('disabled')`);
      assert.equal(twDisabled, true);

      await clearSent();
      await session.evaluate(`document.querySelector('[data-testid="lib-handoff-scope-story"]').click()`);
      const sent = await getSent();
      assert.deepEqual(sent, [{ area: "handoff", op: "setScope", scope: "story" }]);
    });

    // 2. Project null / empty
    await runCheck("2.1", "Null project renders empty without crashing", async () => {
      await setHandoff({ project: null });
      const sec = await session.evaluate(`document.querySelector('[data-testid="lib-handoff-section"]')?.children.length`);
      assert.equal(sec, 0);
    });

    // 3. Actions: Copy prompt, Reveal, Open
    await runCheck("3.1", "Actions send commands and respect disabled state", async () => {
      await setHandoff({ counts: { everything: 10, thisWeek: 5, story: 2 }, selected: "C:\\VSCode.exe", selectedName: "VSCode" });
      await clearSent();
      await session.evaluate(`document.querySelector('[data-testid="lib-handoff-copy"]').click()`);
      await session.evaluate(`document.querySelector('[data-testid="lib-handoff-reveal"]').click()`);
      await session.evaluate(`document.querySelector('[data-testid="lib-handoff-open"]').click()`);
      const sent = await getSent();
      assert.deepEqual(sent, [
        { area: "handoff", op: "copyPrompt" },
        { area: "handoff", op: "reveal" },
        { area: "handoff", op: "open" },
      ]);

      await setHandoff({ counts: { everything: 0, thisWeek: 0, story: 0 }, selected: null });
      const copyDis = await session.evaluate(`document.querySelector('[data-testid="lib-handoff-copy"]')?.hasAttribute('disabled')`);
      const openDis = await session.evaluate(`document.querySelector('[data-testid="lib-handoff-open"]')?.hasAttribute('disabled')`);
      assert.equal(copyDis, true);
      assert.equal(openDis, true);
    });

    // 4. Add target: Windows exe paths, empty validation
    await runCheck("4.1", "Add target validates input and sends Windows path", async () => {
      await setHandoff();
      const addDisInit = await session.evaluate(`document.querySelector('[data-testid="lib-handoff-add"]')?.hasAttribute('disabled')`);
      assert.equal(addDisInit, true);

      await session.evaluate(`(() => {
        const input = document.querySelector('[data-testid="lib-handoff-path"]');
        const setVal = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, "value").set;
        setVal.call(input, "C:\\\\Program Files\\\\CustomApp\\\\App.exe");
        input.dispatchEvent(new Event("change", { bubbles: true }));
      })()`);
      await clearSent();
      await session.evaluate(`document.querySelector('[data-testid="lib-handoff-add"]').click()`);
      const sent = await getSent();
      assert.deepEqual(sent, [{ area: "handoff", op: "addTarget", name: "", path: "C:\\Program Files\\CustomApp\\App.exe" }]);
    });

    // 5. Targets: select, remove, long names
    await runCheck("5.1", "Targets list select & remove send single commands", async () => {
      const longName = "A".repeat(80);
      await setHandoff({
        targets: [
          { name: longName, path: "C:\\long.exe" },
          { name: "Terminal", path: "C:\\wt.exe" },
        ],
        selected: "C:\\long.exe",
      });
      await clearSent();
      await session.evaluate(`document.querySelectorAll('[data-testid="lib-handoff-target"]')[1].click()`);
      await session.evaluate(`document.querySelectorAll('[data-testid="lib-handoff-target-remove"]')[0].click()`);
      const sent = await getSent();
      assert.deepEqual(sent, [
        { area: "handoff", op: "selectTarget", path: "C:\\wt.exe" },
        { area: "handoff", op: "removeTarget", path: "C:\\long.exe" },
      ]);
    });

    // 6. Status & Result live region
    await runCheck("6.1", "Status live region has role=status / alert and aria-live", async () => {
      await setHandoff({ status: "Export done", statusIsError: false, result: { folder: "C:\\Out", count: 3 } });
      const role1 = await session.evaluate(`document.querySelector('[data-testid="lib-handoff-status"]')?.getAttribute('role')`);
      assert.equal(role1, "status");

      await setHandoff({ status: "Failed to write", statusIsError: true });
      const role2 = await session.evaluate(`document.querySelector('[data-testid="lib-handoff-status"]')?.getAttribute('role')`);
      assert.equal(role2, "alert");
    });

    // 7. Visual & Layout across DPR, viewports, themes
    for (const dpr of [1, 1.5]) {
      for (const [w, h] of [[640, 420], [1100, 760]]) {
        for (const scheme of ["light", "dark"]) {
          await runCheck(`7.${dpr}.${w}.${scheme}`, `Layout at ${w}x${h} DPR ${dpr} (${scheme})`, async () => {
            await session.send("Emulation.setDeviceMetricsOverride", { width: w, height: h, deviceScaleFactor: dpr, mobile: false });
            await session.setMediaColorScheme(scheme);
            await setHandoff({
              folderPath: "C:\\Users\\ExtremelyLongUserName\\Documents\\VeryLongProjectName\\Deeply\\Nested\\Directory\\Handoff",
              prompt: "Prompt line 1\nPrompt line 2 with detailed specs\nPrompt line 3",
              targets: [{ name: "Target with very long descriptive name that could overflow", path: "C:\\Path.exe" }],
              result: { folder: "C:\\Users\\ExtremelyLongUserName\\Documents\\VeryLongProjectName\\Deeply\\Nested\\Directory\\Handoff", count: 12 },
            });

            const text = await session.evaluate(`document.querySelector('[data-testid="lib-handoff-section"]')?.innerText || ""`);
            for (const sym of BANNED_SYMBOLS) assert.equal(text.includes(sym), false, `Banned symbol "${sym}"`);
            for (const mw of ["on this Mac", "Finder", "macOS"]) assert.equal(text.toLowerCase().includes(mw.toLowerCase()), false, `Mac word "${mw}"`);

            const unnamed = await session.evaluate(`(() => {
              const els = document.querySelectorAll('.lib-handoff button, .lib-handoff input');
              return Array.from(els).filter(el => !(el.getAttribute('aria-label') || el.innerText || el.getAttribute('placeholder'))).length;
            })()`);
            assert.equal(unnamed, 0, "All controls must have accessible names");

            const hitTargetsOk = await session.evaluate(`(() => {
              const els = document.querySelectorAll('.lib-handoff button, .lib-handoff input, .lib-handoff summary');
              for (const el of els) {
                const r = el.getBoundingClientRect();
                if (r.width > 0 && r.height > 0 && (r.width < 24 || r.height < 24)) return false;
              }
              return true;
            })()`);
            assert.equal(hitTargetsOk, true, "Hit targets under 24px");

            const hScroll = await session.evaluate(`(() => {
              const el = document.querySelector('[data-testid="lib-handoff-section"]');
              return el ? el.scrollWidth > el.clientWidth + 2 : false;
            })()`);
            assert.equal(hScroll, false, "Section horizontal scrollbar");
          });
        }
      }
    }

    // 8. Forced colors and reduced motion
    await runCheck("8.1", "Forced colors & reduced motion", async () => {
      await session.setMediaReducedMotion(true);
      await session.send("Emulation.setEmulatedMedia", { media: "", features: [{ name: "forced-colors", value: "active" }] });
      await setHandoff();
      await session.evaluate(`document.querySelector('[data-testid="lib-handoff-section"]')?.scrollIntoView()`);
      await session.screenshot(join(AUDIT_DIR, "handoff-forced-colors.png"));
      await session.send("Emulation.setEmulatedMedia", { media: "", features: [{ name: "forced-colors", value: "none" }] });
      await session.setMediaReducedMotion(false);
    });

    await session.evaluate(`document.querySelector('[data-testid="lib-handoff-section"]')?.scrollIntoView()`);
    await session.screenshot(join(AUDIT_DIR, "handoff-final.png"));
  } finally {
    await writeFile(join(AUDIT_DIR, "findings.json"), JSON.stringify(findings, null, 2));
    await chrome.close();
    await server.close();
  }

  if (findings.length > 0) {
    console.error(`\n${findings.length} audit finding(s) detected!`);
    process.exit(1);
  }
  console.log("\nAll C3 audit checks passed!");
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
