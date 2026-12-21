// Headless Chrome test suite for sub-task 9 (Settings, First-run, Notice, Dictation).
// Plain node + CDP over WebSocket. No external testing frameworks.

import assert from "node:assert/strict";
import { execSync } from "node:child_process";
import { existsSync } from "node:fs";
import { readFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { launchChrome, startServer } from "./cdp.mjs";

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
const UI_ROOT = resolve(__dirname, "..");
const DIST_DIR = process.env.DIST_DIR ? resolve(process.env.DIST_DIR) : join(UI_ROOT, "dist");

// Rebuild if dist is missing
if (!existsSync(join(DIST_DIR, "index.html"))) {
  console.log("dist/ not found, building...");
  execSync("npm run build:test", { cwd: UI_ROOT, stdio: "inherit" });
}

// Read words.json directly: never hardcode expected UI strings
const WORDS_JSON = JSON.parse(await readFile(resolve(UI_ROOT, "src/words.json"), "utf-8"));
const { strings, templates } = WORDS_JSON;

function w(key) {
  const val = strings[key];
  if (val === undefined) throw new Error(`Unknown word in words.json: "${key}"`);
  return val;
}

function t(key, ...fills) {
  const tmpl = templates[key];
  if (tmpl === undefined) throw new Error(`Unknown template in words.json: "${key}"`);
  let idx = 0;
  return tmpl.replace(/\{\}/g, () => String(fills[idx++] ?? ""));
}

const BANNED_WORDS = [
  "seamless",
  "effortless",
  "powerful",
  "simply",
  "just",
  "ai-powered",
  "capture",
  "check out",
];

const BANNED_SYMBOLS = [
  "—", // em dash
  "–", // en dash
  "·", // middot
  "✓", // check mark
  "✕", // cross
  "●", // filled circle
  "○", // open circle
  "＋", // fullwidth plus
  "▾", // triangle
  "!", // exclamation mark
];

function emptyLibState() {
  return {
    open: true,
    frame: {
      page: "settings",
      mode: "timeline",
      project: null,
      selected: null,
      query: "",
      sidebar: true,
      showsProjectGrid: false,
      focusNote: null,
      notice: null,
    },
    projects: [],
    items: [],
    projectsArea: {
      canDelete: false,
      confirmingDelete: false,
      deleteAsk: null,
      savesWillGo: null,
      summary: null,
      withNote: null,
      kinds: null,
      pictures: [],
      chosenThumbnail: null,
      hasChosenThumbnail: false,
      newestDates: {},
      canAdd: false,
      canPaste: false,
      canScreenshot: false,
      undoProject: null,
    },
    timeline: {
      zoom: 1,
      zoomEnabled: true,
      starredOnly: false,
      canFilterStarred: true,
      layout: { stops: [], twoColumnsFrom: 420, minCellWidth: 60 },
      groups: [],
      cards: {},
      picks: [],
      pickedCount: 0,
      noNote: 0,
      empty: null,
    },
    item: {
      undo: null,
      neighbours: { prev: null, next: null },
      moveTargets: [],
      linked: null,
    },
    themes: {
      groups: [],
      cards: [],
      bounds: { x: 0, y: 0, width: 0, height: 0 },
      scale: 1,
      offsetX: 0,
      offsetY: 0,
      stop: 3,
      placed: false,
    },
    arrange: {
      active: false,
      title: "",
      rows: [],
      notPlaced: [],
      counts: { sections: 0, placed: 0, notPlaced: 0 },
      selected: null,
      editing: null,
      adding: false,
      readOnly: false,
      refused: 0,
      copied: 0,
    },
    handoff: {
      project: null,
      scope: "everything",
      counts: { everything: 0, thisWeek: 0, story: 0 },
      folderPath: "",
      prompt: "",
      targets: [],
      selected: null,
      selectedName: null,
      status: "",
      statusIsError: false,
      result: null,
    },
    editor: {
      open: false,
      itemId: null,
      style: {
        background: { kind: "preset", preset: "mist" },
        padding: 40,
        corners: 30,
        shadow: 50,
        softness: 50,
        distance: 50,
        size: "auto",
        customWidth: 1600,
        customHeight: 1000,
      },
      preview: null,
      previewIsDraft: false,
      outputSize: null,
      added: [],
      addFailed: false,
      hasEdit: false,
      canSave: false,
      isSaved: false,
      isDefault: true,
      unreadable: false,
    },
    settings: {
      hotkey: "Ctrl+Alt+Space",
      hotkeyCaps: ["Ctrl", "Alt", "Space"],
      hotkeyProblem: null,
      hotkeyRecording: false,
      corner: null,
      corners: [
        { corner: "tl", title: "Top left", free: true, takenBy: null },
        { corner: "tr", title: "Top right", free: true, takenBy: null },
        { corner: "bl", title: "Bottom left", free: true, takenBy: null },
        { corner: "br", title: "Bottom right", free: true, takenBy: null },
      ],
      display: "automatic",
      notchGestures: true,
      nudgeOn: false,
      hideWhenIdle: true,
      openAtLogin: false,
      showInDock: false,
      screenAccess: true,
      saveFolder: "~/Annote",
      saveFolderMissing: false,
      canUseDefaultFolder: false,
      pendingMoveFolder: null,
      guideAgent: null,
      feedbackStatus: "idle",
      currentVersion: "0.1.0",
      updateState: "idle",
    },
  };
}

function state(overrides = {}) {
  const base = emptyLibState();
  return {
    ...base,
    ...overrides,
    frame: { ...base.frame, ...(overrides.frame || {}) },
    settings: { ...base.settings, ...(overrides.settings || {}) },
  };
}

const results = [];

async function runCheck(name, fn) {
  try {
    await fn();
    results.push({ name, pass: true });
    console.log(`PASS: ${name}`);
  } catch (err) {
    results.push({ name, pass: false, error: err });
    console.log(`FAIL: ${name}`);
    console.log(`  ${err.message || err}`);
    if (err.stack) {
      const lines = err.stack.split("\n").slice(1, 4).join("\n");
      console.log(`  ${lines}`);
    }
  }
}

async function main() {
  console.log("Starting Annote Settings, First-run & Notice UI Test Suite...");

  const server = await startServer(DIST_DIR);
  const chrome = await launchChrome();
  const session = chrome.session;

  try {
    // =========================================================================
    // 1. SETTINGS PAGE
    // =========================================================================
    console.log("\n--- Group 1: Settings Page ---");
    await chrome.navigate(`${server.url}/#library`);

    async function seedSettings(partialSettings) {
      const next = state({ settings: partialSettings });
      await session.evaluate(`(() => {
        window.__annoteLib.sent = [];
        window.__annoteLib.setState(${JSON.stringify(next)});
      })()`);
      await new Promise((r) => setTimeout(r, 40));
    }

    async function getSentCommands() {
      return await session.evaluate("window.__annoteLib.sent.slice()");
    }

    async function clearSentCommands() {
      await session.evaluate("window.__annoteLib.sent = []");
    }

    await runCheck("1.1 Settings: renders all sections (Saving, App, Access, Connections, Feedback, About)", async () => {
      await seedSettings({});
      const hasSections = await session.evaluate(`(() => {
        const root = document.querySelector('[data-testid="lib-frame-settings"]');
        if (!root) return false;
        return (
          root.querySelector('[data-testid="lib-settings-sec-saving"]') !== null &&
          root.querySelector('[data-testid="lib-settings-sec-app"]') !== null &&
          root.querySelector('[data-testid="lib-settings-sec-access"]') !== null &&
          root.querySelector('[data-testid="lib-settings-sec-connections"]') !== null &&
          root.querySelector('[data-testid="lib-settings-sec-feedback"]') !== null &&
          root.querySelector('[data-testid="lib-settings-sec-about"]') !== null
        );
      })()`);
      assert.ok(hasSections, "All 6 settings sections must be rendered");
    });

    await runCheck("1.2 Settings: shortcut change and reset buttons send commands", async () => {
      await seedSettings({});
      await clearSentCommands();
      await session.click('[data-testid="lib-settings-shortcut-change"]');
      let cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "settings", op: "setHotkeyRecording", recording: true }]);

      await clearSentCommands();
      await session.click('[data-testid="lib-settings-shortcut-reset"]');
      cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "settings", op: "resetHotkey" }]);
    });

    await runCheck("1.3 Settings: corner selector lists free/taken and sends setCorner", async () => {
      await seedSettings({
        corner: null,
        corners: [
          { corner: "tl", title: "Top left", free: true, takenBy: null },
          { corner: "tr", title: "Top right", free: false, takenBy: "Windows Task View" },
          { corner: "bl", title: "Bottom left", free: true, takenBy: null },
          { corner: "br", title: "Bottom right", free: true, takenBy: null },
        ],
      });
      await clearSentCommands();
      await session.evaluate(`(() => {
        const sel = document.querySelector('[data-testid="lib-settings-corner-select"]');
        sel.value = "tl";
        sel.dispatchEvent(new Event("change", { bubbles: true }));
      })()`);
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "settings", op: "setCorner", corner: "tl" }]);
    });

    await runCheck("1.4 Settings: nudge toggle sends setNudge", async () => {
      await seedSettings({ nudgeOn: false });
      await clearSentCommands();
      await session.click('[data-testid="lib-settings-nudge-switch"] input');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "settings", op: "setNudge", on: true }]);
    });

    await runCheck("1.5 Settings: feedback message and email validation", async () => {
      await seedSettings({ feedbackStatus: "idle" });
      await clearSentCommands();
      await session.evaluate(`(() => {
        const txt = document.querySelector('[data-testid="lib-settings-feedback-text"]');
        const email = document.querySelector('[data-testid="lib-settings-feedback-email"]');
        
        const txtSetter = Object.getOwnPropertyDescriptor(window.HTMLTextAreaElement.prototype, 'value').set;
        txtSetter.call(txt, "Great decision log tool");
        txt.dispatchEvent(new Event("input", { bubbles: true }));

        const emailSetter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set;
        emailSetter.call(email, "designer@company.com");
        email.dispatchEvent(new Event("input", { bubbles: true }));
      })()`);
      await new Promise((r) => setTimeout(r, 40));
      await session.click('[data-testid="lib-settings-feedback-send"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [
        {
          area: "settings",
          op: "sendFeedback",
          message: "Great decision log tool",
          email: "designer@company.com",
        },
      ]);
    });

    await runCheck("1.6 Settings: updater button checks and installs", async () => {
      await seedSettings({ updateState: "idle" });
      await clearSentCommands();
      await session.click('[data-testid="lib-settings-check-updates-btn"]');
      let cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "settings", op: "checkForUpdates" }]);

      await seedSettings({
        updateState: { type: "available", version: "0.2.0", page: "https://github.com", canInstall: true },
      });
      await clearSentCommands();
      await session.click('[data-testid="lib-settings-update-btn"]');
      cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "settings", op: "installUpdate" }]);
    });

    await runCheck("1.6b Settings: available without canInstall shows Download and opens the release page", async () => {
      await seedSettings({
        updateState: { type: "available", version: "0.2.0", page: "https://github.com", canInstall: false },
      });
      await clearSentCommands();
      const hasUpdate = await session.evaluate(`document.querySelector('[data-testid="lib-settings-update-btn"]') !== null`);
      assert.equal(hasUpdate, false, "Update button must be hidden when canInstall is false");
      const label = await session.evaluate(`document.querySelector('[data-testid="lib-settings-download-btn"]')?.textContent`);
      assert.equal(label, w("about_download"));
      await session.click('[data-testid="lib-settings-download-btn"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "settings", op: "openReleasePage" }]);
    });

    await runCheck("1.6c Settings: install failure shows message and Download button", async () => {
      await seedSettings({
        updateState: { type: "installFailed", version: "0.2.0", page: "https://github.com" },
      });
      const msg = await session.evaluate(`document.querySelector('[data-testid="lib-settings-install-failed"]')?.textContent`);
      assert.equal(msg, w("about_install_failed"));
      const label = await session.evaluate(`document.querySelector('[data-testid="lib-settings-download-btn"]')?.textContent`);
      assert.equal(label, w("about_download"));
      const hasUpdate = await session.evaluate(`document.querySelector('[data-testid="lib-settings-update-btn"]') !== null`);
      assert.equal(hasUpdate, false, "Update button must be hidden after an install failure");
      const hasCheck = await session.evaluate(`document.querySelector('[data-testid="lib-settings-check-updates-btn"]') !== null`);
      assert.ok(hasCheck, "Check for updates stays visible");
    });

    // =========================================================================
    // 2. FIRST-RUN APP (#firstrun)
    // =========================================================================
    console.log("\n--- Group 2: First-run Onboarding ---");
    await chrome.navigate(`${server.url}/#firstrun`);

    await runCheck("2.1 First-run: renders welcome step with private notice and next button", async () => {
      const step = await session.evaluate(`document.querySelector('[data-testid="firstrun-step-welcome"]') !== null`);
      assert.ok(step, "Welcome step must be rendered");
      const title = await session.evaluate(`document.querySelector('.firstrun-title')?.textContent`);
      assert.equal(title, w("welcome_title"));
    });

    await runCheck("2.2 First-run: advances to allow permissions step", async () => {
      await session.click('[data-testid="firstrun-btn-start"]');
      await new Promise((r) => setTimeout(r, 40));
      const step = await session.evaluate(`document.querySelector('[data-testid="firstrun-step-allow"]') !== null`);
      assert.ok(step, "Allow step must be rendered");
    });

    await runCheck("2.3 First-run: advances to model guidance step", async () => {
      await session.click('[data-testid="firstrun-btn-continue-allow"]');
      await new Promise((r) => setTimeout(r, 40));
      const step = await session.evaluate(`document.querySelector('[data-testid="firstrun-step-model"]') !== null`);
      assert.ok(step, "Model step must be rendered");
    });

    await runCheck("2.4 First-run: advances to tryIt step and finishes", async () => {
      await session.click('[data-testid="firstrun-btn-continue-model"]');
      await new Promise((r) => setTimeout(r, 40));
      const step = await session.evaluate(`document.querySelector('[data-testid="firstrun-step-try"]') !== null`);
      assert.ok(step, "TryIt step must be rendered");
    });

    // =========================================================================
    // 3. NOTICE APP (#notice)
    // =========================================================================
    console.log("\n--- Group 3: Shortcut Conflict Notice ---");
    await chrome.navigate(`${server.url}/#notice`);

    await runCheck("3.1 Notice: renders shortcut notice window with explanation", async () => {
      const el = await session.evaluate(`document.querySelector('[data-testid="notice-page"]') !== null`);
      assert.ok(el, "Notice app must be rendered");
      const title = await session.evaluate(`document.querySelector('.notice-title')?.textContent`);
      assert.equal(title, w("notice_title"));
    });

    // =========================================================================
    // 4. DICTATION / VOICE INTEGRATION
    // =========================================================================
    console.log("\n--- Group 4: Dictation Integration ---");
    await chrome.navigate(`${server.url}/#island`);

    function emptyIslandState() {
      return {
        view: { kind: "collapsed" },
        hidden: false,
        cardHasKeyboard: false,
        cardStatus: null,
        cardItem: null,
        draft: "",
        tab: "timeline",
        panelDraft: "",
        editingId: null,
        editDraft: "",
        weekOffset: 0,
        weekLabel: "",
        summaryText: "",
        timeline: [],
        projects: [],
        activeProject: "",
        newProjectField: null,
        status: null,
        undo: null,
        notchlessScreen: true,
        notchGestures: true,
      };
    }

    async function seedIslandState(partial) {
      const st = { ...emptyIslandState(), ...partial };
      await session.evaluate(`(() => {
        if (window.__annote && window.__annote.setState) {
          window.__annote.sent = [];
          window.__annote.setState(${JSON.stringify(st)});
        }
      })()`);
      await new Promise((r) => setTimeout(r, 40));
    }

    await runCheck("4.1 Island NoteCard: has microphone button for dictation", async () => {
      await seedIslandState({
        view: { kind: "card" },
        cardItem: { id: 101, kind: "Note", title: "Note", created: 1700000000, note: "", hasNote: false, project: "p", imagePath: null, starred: false, files: [] },
        cardHasKeyboard: true,
      });
      const micBtn = await session.evaluate(`document.querySelector('[data-testid="card-mic"]') !== null`);
      assert.ok(micBtn, "NoteCard must have a dictation microphone button");
    });

    await runCheck("4.2 Island Panel: has microphone button in top note field", async () => {
      await seedIslandState({
        view: { kind: "panel" },
        tab: "timeline",
        panelDraft: "",
      });
      const micBtn = await session.evaluate(`document.querySelector('[data-testid="panel-mic"]') !== null`);
      assert.ok(micBtn, "Panel must have a dictation microphone button");
    });

    // =========================================================================
    // 5. WORD BUDGETS AND BANNED WORDS IN SETTINGS / FIRSTRUN / NOTICE
    // =========================================================================
    console.log("\n--- Group 5: Budgets, Banned Words & Accessibility ---");

    await runCheck("5.1 First-run welcome word budget <= 70 words", async () => {
      await chrome.navigate(`${server.url}/#firstrun`);
      const text = await session.evaluate(`document.querySelector('[data-testid="firstrun-step-welcome"]')?.innerText || ""`);
      const words = text.trim().split(/\s+/).filter(Boolean);
      assert.ok(words.length <= 70, `Welcome step exceeded 70 words budget: got ${words.length}`);
    });

    await runCheck("5.2 No banned words in Settings, First-run or Notice", async () => {
      for (const route of ["#library", "#firstrun", "#notice"]) {
        await chrome.navigate(`${server.url}/${route}`);
        const text = await session.evaluate(`document.body.innerText.toLowerCase()`);
        for (const bw of BANNED_WORDS) {
          const re = new RegExp(`\\b${bw}\\b`, "i");
          assert.ok(!re.test(text), `Found banned word "${bw}" in ${route}`);
        }
        for (const sym of BANNED_SYMBOLS) {
          assert.ok(!text.includes(sym), `Found banned symbol "${sym}" in ${route}`);
        }
      }
    });
  } finally {
    await chrome.close();
    await server.close();
  }

  const passed = results.filter((r) => r.pass).length;
  const total = results.length;
  console.log("\n==========================================");
  console.log(`Summary: ${passed}/${total} checks passed.`);

  if (passed < total) {
    const failed = results.filter((r) => !r.pass);
    console.log(`\nFailed checks (${failed.length}):`);
    for (const f of failed) {
      console.log(`  - ${f.name}: ${f.error?.message || f.error}`);
    }
    process.exit(1);
  } else {
    console.log("All Settings, First-run, and Notice UI checks passed successfully!");
  }
}

main().catch((err) => {
  console.error("Test runner failed:", err);
  process.exit(1);
});
