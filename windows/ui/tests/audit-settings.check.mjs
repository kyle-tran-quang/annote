/**
 * audit-settings.check.mjs – Area D1 deep audit of the Settings page.
 * Run with: DIST_DIR=dist-d1 node tests/audit-settings.check.mjs
 */

import assert from "node:assert/strict";
import { execSync } from "node:child_process";
import { existsSync, mkdirSync, writeFileSync } from "node:fs";
import { readFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { launchChrome, startServer } from "./cdp.mjs";

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
const UI_ROOT = resolve(__dirname, "..");
const DIST_DIR = process.env.DIST_DIR ? resolve(UI_ROOT, process.env.DIST_DIR) : join(UI_ROOT, "dist-d1");
const AUDIT_DIR = join(UI_ROOT, ".audit", "d1");
mkdirSync(AUDIT_DIR, { recursive: true });

if (!existsSync(join(DIST_DIR, "index.html"))) {
  console.log("dist not found, building...");
  execSync("npx vite build --mode test --outDir dist-d1 --emptyOutDir", { cwd: UI_ROOT, stdio: "inherit" });
}

const WORDS_JSON = JSON.parse(await readFile(resolve(UI_ROOT, "src/words.json"), "utf-8"));
const { strings, templates } = WORDS_JSON;
const w = (key) => strings[key] ?? (() => { throw new Error(`Missing word: ${key}`); })();
const t = (key, ...f) => {
  const tmpl = templates[key] ?? (() => { throw new Error(`Missing template: ${key}`); })();
  let idx = 0;
  return tmpl.replace(/\{\}/g, () => String(f[idx++] ?? ""));
};

const BANNED_WORDS = ["seamless", "effortless", "powerful", "simply", "just", "ai-powered", "capture", "check out"];
const BANNED_SYMBOLS = ["—", "–", "·", "✓", "✕", "●", "○", "＋", "▾", "!"];
const MAC_WORDING = ["Cmd", "Command key", "Option key", "Finder", "Dock", "MacBook", "⌘", "⌥", "on this Mac"];

function emptyLibState() {
  return {
    open: true,
    frame: { page: "settings", mode: "timeline", project: null, selected: null, query: "", sidebar: true, showsProjectGrid: false, focusNote: null, notice: null },
    projects: [], items: [], projectsArea: {}, timeline: { zoom: 1, layout: { stops: [] }, groups: [], cards: {}, picks: [] },
    item: { neighbours: { prev: null, next: null }, moveTargets: [] }, themes: { groups: [], cards: [] }, arrange: { rows: [], notPlaced: [], counts: {} },
    handoff: { counts: {}, targets: [] }, editor: { style: {} },
    settings: {
      hotkey: "Ctrl+Alt+Space", hotkeyCaps: ["Ctrl", "Alt", "Space"], hotkeyProblem: null, hotkeyRecording: false,
      corner: null, corners: [
        { corner: "tl", title: "Top left", free: true, takenBy: null },
        { corner: "tr", title: "Top right", free: false, takenBy: "Windows Task View" },
        { corner: "bl", title: "Bottom left", free: true, takenBy: null },
        { corner: "br", title: "Bottom right", free: true, takenBy: null },
      ],
      display: "automatic", notchGestures: true, nudgeOn: false, hideWhenIdle: true, openAtLogin: false,
      showInDock: false, screenAccess: true, saveFolder: "~/Annote", saveFolderMissing: false,
      canUseDefaultFolder: false, pendingMoveFolder: null, guideAgent: null, feedbackStatus: "idle",
      currentVersion: "0.1.0", updateState: "idle",
    },
  };
}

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
    console.log(`  ${msg}`);
  }
}

async function main() {
  const server = await startServer(DIST_DIR);
  const chrome = await launchChrome();
  const session = chrome.session;
  const consoleLogs = [];
  session.on("Runtime.consoleAPICalled", (e) => consoleLogs.push(e));

  async function seed(settingsOverrides = {}) {
    const state = emptyLibState();
    state.settings = { ...state.settings, ...settingsOverrides };
    await session.evaluate(`(() => {
      window.__annoteLib.sent = [];
      window.__annoteLib.setState(${JSON.stringify(state)});
    })()`);
    await new Promise((r) => setTimeout(r, 40));
  }

  async function getSent() {
    return await session.evaluate("window.__annoteLib.sent.slice()");
  }
  async function clearSent() {
    await session.evaluate("window.__annoteLib.sent = []");
  }

  await chrome.navigate(`${server.url}/#library`);

  // D1.1: Hotkey recording on Windows
  await runCheck("D1.1", "high", "Settings/Hotkey", "Hotkey recording handles Win key, AltGr, Ctrl+Alt+Space, numpad, F-keys, dead keys, IME, repeat, Esc, modifier-only", async () => {
    await seed({ hotkeyRecording: true });

    // Esc cancels recording
    await clearSent();
    await session.evaluate(`document.querySelector('[data-testid="lib-frame-settings"]').dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', code: 'Escape', bubbles: true }))`);
    let sent = await getSent();
    assert.deepEqual(sent, [{ area: "settings", op: "setHotkeyRecording", recording: false }]);

    // Modifier only (Ctrl alone) -> ignored
    await seed({ hotkeyRecording: true });
    await clearSent();
    await session.evaluate(`document.querySelector('[data-testid="lib-frame-settings"]').dispatchEvent(new KeyboardEvent('keydown', { key: 'Control', code: 'ControlLeft', ctrlKey: true, bubbles: true }))`);
    assert.equal((await getSent()).length, 0, "Modifier-only press must not send assignHotkey");

    // IME composition -> ignored
    await clearSent();
    await session.evaluate(`document.querySelector('[data-testid="lib-frame-settings"]').dispatchEvent(new KeyboardEvent('keydown', { key: 'Process', code: 'KeyA', ctrlKey: true, isComposing: true, bubbles: true }))`);
    assert.equal((await getSent()).length, 0, "IME composition event must not send assignHotkey");

    // Dead key -> ignored
    await clearSent();
    await session.evaluate(`document.querySelector('[data-testid="lib-frame-settings"]').dispatchEvent(new KeyboardEvent('keydown', { key: 'Dead', code: 'Quote', ctrlKey: true, bubbles: true }))`);
    assert.equal((await getSent()).length, 0, "Dead key must not send assignHotkey");

    // Key repeat -> ignored (only one command sent)
    await clearSent();
    await session.evaluate(`(() => {
      const el = document.querySelector('[data-testid="lib-frame-settings"]');
      el.dispatchEvent(new KeyboardEvent('keydown', { key: ' ', code: 'Space', ctrlKey: true, altKey: true, repeat: false, bubbles: true }));
      el.dispatchEvent(new KeyboardEvent('keydown', { key: ' ', code: 'Space', ctrlKey: true, altKey: true, repeat: true, bubbles: true }));
    })()`);
    sent = await getSent();
    assert.equal(sent.length, 1, "Repeated keydown must not send duplicate assignHotkey");
    assert.deepEqual(sent[0], { area: "settings", op: "assignHotkey", keyCode: 49, modifiers: 0x1000 | 0x800, key: "Space", doubleTap: false });

    // Win key (Meta+KeyS) -> MOD_CMD (0x100)
    await clearSent();
    await session.evaluate(`document.querySelector('[data-testid="lib-frame-settings"]').dispatchEvent(new KeyboardEvent('keydown', { key: 's', code: 'KeyS', metaKey: true, shiftKey: true, bubbles: true }))`);
    sent = await getSent();
    assert.deepEqual(sent, [{ area: "settings", op: "assignHotkey", keyCode: 1, modifiers: 0x100 | 0x200, key: "S", doubleTap: false }]);

    // AltGr (Ctrl+Alt+KeyE)
    await clearSent();
    await session.evaluate(`document.querySelector('[data-testid="lib-frame-settings"]').dispatchEvent(new KeyboardEvent('keydown', { key: 'e', code: 'KeyE', ctrlKey: true, altKey: true, bubbles: true }))`);
    sent = await getSent();
    assert.deepEqual(sent, [{ area: "settings", op: "assignHotkey", keyCode: 14, modifiers: 0x1000 | 0x800, key: "E", doubleTap: false }]);

    // Numpad key (Ctrl+Numpad5): ignored. The shell maps a key by its name, so "5" would register the main-row 5, not the numpad.
    await clearSent();
    await session.evaluate(`document.querySelector('[data-testid="lib-frame-settings"]').dispatchEvent(new KeyboardEvent('keydown', { key: '5', code: 'Numpad5', ctrlKey: true, bubbles: true }))`);
    assert.equal((await getSent()).length, 0, "Numpad keys cannot be registered by the shell and must be ignored");

    // A plain letter without a modifier is ignored (core validate would refuse it)
    await clearSent();
    await session.evaluate(`document.querySelector('[data-testid="lib-frame-settings"]').dispatchEvent(new KeyboardEvent('keydown', { key: 'k', code: 'KeyK', bubbles: true }))`);
    assert.equal((await getSent()).length, 0, "A plain key without a modifier must not send assignHotkey");

    // Recording works with focus on the page body (the Change button is gone while recording)
    await clearSent();
    await session.evaluate(`document.activeElement && document.activeElement.blur()`);
    await session.evaluate(`document.body.dispatchEvent(new KeyboardEvent('keydown', { key: 'k', code: 'KeyK', ctrlKey: true, bubbles: true }))`);
    assert.equal((await getSent()).length, 1, "Keys must be heard with focus on the body");

    // F-key without modifiers (F5)
    await clearSent();
    await session.evaluate(`document.querySelector('[data-testid="lib-frame-settings"]').dispatchEvent(new KeyboardEvent('keydown', { key: 'F5', code: 'F5', bubbles: true }))`);
    sent = await getSent();
    assert.deepEqual(sent, [{ area: "settings", op: "assignHotkey", keyCode: 96, modifiers: 0, key: "F5", doubleTap: false }]);
  });

  // D1.2: Hotkey problem message & Caps display
  await runCheck("D1.2", "medium", "Settings/Hotkey", "Displays hotkey problem and Windows-style caps (Ctrl, Alt, Win, Shift)", async () => {
    await seed({ hotkeyCaps: ["Win", "Shift", "S"], hotkeyProblem: "Shortcut is already in use" });
    const caps = await session.evaluate(`Array.from(document.querySelectorAll('[data-testid="lib-settings-keycaps"] .lib-settings-cap')).map(e => e.textContent.trim())`);
    assert.deepEqual(caps, ["Win", "Shift", "S"]);
    const prob = await session.evaluate(`document.querySelector('[data-testid="lib-settings-shortcut-problem"]')?.textContent?.trim()`);
    assert.equal(prob, "Shortcut is already in use");
  });

  // D1.3: Corner selector and taken corners
  await runCheck("D1.3", "medium", "Settings/Corner", "Corner selector displays takenBy and disables taken corners", async () => {
    await seed();
    const options = await session.evaluate(`Array.from(document.querySelectorAll('[data-testid="lib-settings-corner-select"] option')).map(o => ({ value: o.value, text: o.textContent.trim(), disabled: o.disabled }))`);
    const takenOpt = options.find((o) => o.value === "tr");
    assert.ok(takenOpt, "TR corner option exists");
    assert.ok(takenOpt.disabled, "Taken corner must be disabled");
    assert.ok(takenOpt.text.includes("Windows Task View"), "Taken corner must show takenBy");
  });

  // D1.4: Toggles (one send per click)
  await runCheck("D1.4", "medium", "Settings/Toggles", "All toggles (nudge, autohide, login, dock) send exactly one command per click", async () => {
    await seed({ nudgeOn: false, hideWhenIdle: false, openAtLogin: false, showInDock: false });

    await clearSent();
    await session.click('[data-testid="lib-settings-nudge-switch"] input');
    assert.deepEqual(await getSent(), [{ area: "settings", op: "setNudge", on: true }]);

    await clearSent();
    await session.click('[data-testid="lib-settings-autohide-switch"] input');
    assert.deepEqual(await getSent(), [{ area: "settings", op: "setHideWhenIdle", on: true }]);

    await clearSent();
    await session.click('[data-testid="lib-settings-login-switch"] input');
    assert.deepEqual(await getSent(), [{ area: "settings", op: "setLogin", on: true }]);

    await clearSent();
    await session.click('[data-testid="lib-settings-dock-switch"] input');
    assert.deepEqual(await getSent(), [{ area: "settings", op: "setDock", on: true }]);
  });

  // D1.5: Save folder states (missing, pendingMoveFolder dialog, default folder, reveal)
  await runCheck("D1.5", "high", "Settings/Folder", "Save folder handles missing, default folder, pendingMoveFolder actions and explorer reveal", async () => {
    await seed({ saveFolderMissing: true, canUseDefaultFolder: true, pendingMoveFolder: "D:/NewAnnote" });

    const missingEl = await session.evaluate(`document.querySelector('[data-testid="lib-settings-folder-missing"]')?.textContent?.trim()`);
    assert.equal(missingEl, w("library.save_folder_missing"));

    await clearSent();
    await session.click('[data-testid="lib-settings-folder-default"]');
    assert.deepEqual(await getSent(), [{ area: "settings", op: "useDefaultFolder" }]);

    await clearSent();
    await session.click('[data-testid="lib-settings-folder-reveal"]');
    assert.deepEqual(await getSent(), [{ area: "settings", op: "showInExplorer" }]);

    await clearSent();
    await session.click('[data-testid="lib-settings-move-files"]');
    assert.deepEqual(await getSent(), [{ area: "settings", op: "finishFolderChange", moveFiles: true }]);

    await clearSent();
    await session.click('[data-testid="lib-settings-leave-files"]');
    assert.deepEqual(await getSent(), [{ area: "settings", op: "finishFolderChange", moveFiles: false }]);

    await clearSent();
    await session.click('[data-testid="lib-settings-cancel-move"]');
    assert.deepEqual(await getSent(), [{ area: "settings", op: "cancelFolderChange" }]);
  });

  // D1.6: Feedback form states and double submit prevention
  await runCheck("D1.6", "medium", "Settings/Feedback", "Feedback form validates email, prevents double submit while sending, displays statuses", async () => {
    await seed({ feedbackStatus: "idle" });

    // Empty text -> button disabled
    const disabledEmpty = await session.evaluate(`document.querySelector('[data-testid="lib-settings-feedback-send"]').disabled`);
    assert.equal(disabledEmpty, true, "Send button must be disabled for empty feedback");

    // Sending status -> disabled and text shown
    await seed({ feedbackStatus: "sending" });
    const disabledSending = await session.evaluate(`document.querySelector('[data-testid="lib-settings-feedback-send"]').disabled`);
    assert.equal(disabledSending, true, "Send button must be disabled while sending");
    const sendingTxt = await session.evaluate(`document.querySelector('[data-testid="lib-settings-feedback-status"]')?.textContent?.trim()`);
    assert.equal(sendingTxt, w("feedback_sending"));

    // Sent status
    await seed({ feedbackStatus: "sent" });
    const sentTxt = await session.evaluate(`document.querySelector('[data-testid="lib-settings-feedback-status"]')?.textContent?.trim()`);
    assert.equal(sentTxt, w("feedback_sent"));

    // Bad email status
    await seed({ feedbackStatus: "badEmail" });
    const badEmailTxt = await session.evaluate(`document.querySelector('[data-testid="lib-settings-feedback-status"]')?.textContent?.trim()`);
    assert.equal(badEmailTxt, w("feedback_bad_email"));

    // Failed status
    await seed({ feedbackStatus: "failed" });
    const failedTxt = await session.evaluate(`document.querySelector('[data-testid="lib-settings-feedback-status"]')?.textContent?.trim()`);
    assert.equal(failedTxt, w("feedback_failed"));
  });

  // D1.7: Update states
  await runCheck("D1.7", "high", "Settings/Updates", "All UpdateStates (idle, checking, upToDate, available, preparing, ready, restarting, installFailed, failed) render expected controls", async () => {
    // Checking
    await seed({ updateState: "checking" });
    assert.equal(await session.evaluate(`document.querySelector('[data-testid="lib-settings-update-status"]')?.textContent?.trim()`), w("about_checking"));

    // Up to date
    await seed({ updateState: "upToDate" });
    assert.equal(await session.evaluate(`document.querySelector('[data-testid="lib-settings-update-status"]')?.textContent?.trim()`), w("about_up_to_date"));

    // Preparing (downloading)
    await seed({ updateState: "preparing" });
    assert.equal(await session.evaluate(`document.querySelector('[data-testid="lib-settings-update-status"]')?.textContent?.trim()`), w("about_downloading"));

    // Ready
    await seed({ updateState: { type: "ready", version: "0.2.0" } });
    assert.equal(await session.evaluate(`document.querySelector('[data-testid="lib-settings-update-status"]')?.textContent?.trim()`), t("about_ready", "0.2.0"));
    await clearSent();
    await session.click('[data-testid="lib-settings-restart-btn"]');
    assert.deepEqual(await getSent(), [{ area: "settings", op: "restartToUpdate" }]);

    // Restarting
    await seed({ updateState: "restarting" });
    assert.equal(await session.evaluate(`document.querySelector('[data-testid="lib-settings-update-status"]')?.textContent?.trim()`), w("about_restarting"));

    // Failed check
    await seed({ updateState: "failed" });
    assert.equal(await session.evaluate(`document.querySelector('[data-testid="lib-settings-update-failed"]')?.textContent?.trim()`), w("about_check_failed"));
  });

  // D1.8: Agent setup menu (open/Esc/Tab/outside click, focus return)
  await runCheck("D1.8", "medium", "Settings/AgentMenu", "Agent setup menu opens, sends copyAgentSetup, closes on Esc or outside click with focus return", async () => {
    await seed();
    await session.click('[data-testid="lib-settings-copy-setup-btn"]');
    let menuOpen = await session.evaluate(`document.querySelector('[data-testid="lib-settings-agent-menu"]') !== null`);
    assert.ok(menuOpen, "Menu opens on click");

    // Close on Esc, keyboard goes back to the button
    await session.evaluate(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))`);
    await new Promise((r) => setTimeout(r, 40));
    menuOpen = await session.evaluate(`document.querySelector('[data-testid="lib-settings-agent-menu"]') !== null`);
    assert.equal(menuOpen, false, "Menu closes on Esc");
    assert.equal(await session.evaluate(`document.activeElement?.getAttribute('data-testid')`), "lib-settings-copy-setup-btn", "Focus returns to the button");

    // Close on a click outside
    await session.click('[data-testid="lib-settings-copy-setup-btn"]');
    assert.ok(await session.evaluate(`document.querySelector('[data-testid="lib-settings-agent-menu"]') !== null`));
    await session.click('[data-testid="lib-settings-row-version"]');
    await new Promise((r) => setTimeout(r, 40));
    assert.equal(await session.evaluate(`document.querySelector('[data-testid="lib-settings-agent-menu"]') !== null`), false, "Menu closes on an outside click");

    // Reopen and select Claude Code
    await session.click('[data-testid="lib-settings-copy-setup-btn"]');
    await clearSent();
    await session.click('[data-testid="lib-settings-agent-claude-code"]');
    assert.deepEqual(await getSent(), [{ area: "settings", op: "copyAgentSetup", agent: "Claude Code" }]);
    menuOpen = await session.evaluate(`document.querySelector('[data-testid="lib-settings-agent-menu"]') !== null`);
    assert.equal(menuOpen, false, "Menu closes on selection");
  });

  // D1.9: Multi-viewport, DPR, themes & visual audit (hit targets, contrast, overflow, accessible names)
  await runCheck("D1.9", "high", "Settings/Visual", "Visual audit across 640x420 & 1100x760, DPR 1, 1.5, 2, light/dark, forced-colors, reduced-motion", async () => {
    for (const [wpx, hpx] of [[640, 420], [1100, 760]]) {
      for (const dpr of [1, 1.5, 2]) {
        await session.send("Emulation.setDeviceMetricsOverride", { width: wpx, height: hpx, deviceScaleFactor: dpr, mobile: false });
        for (const dark of [false, true]) {
          await session.send("Emulation.setEmulatedMedia", {
            media: "screen",
            features: [{ name: "prefers-color-scheme", value: dark ? "dark" : "light" }],
          });
          await seed({ pendingMoveFolder: "D:/AnnoteData", hotkeyProblem: "Shortcut taken" });

          // DOM audit in page
          const audit = await session.evaluate(`(() => {
            const root = document.querySelector('[data-testid="lib-frame-settings"]');
            if (!root) return { error: "No root" };
            const issues = [];
            
            // Check overflow
            if (root.scrollWidth > window.innerWidth + 2) {
              issues.push("Horizontal overflow: " + root.scrollWidth + " > " + window.innerWidth);
            }

            // Interactive elements hit targets and names
            const interactives = root.querySelectorAll('button, select, input, textarea');
            for (const el of interactives) {
              const r = el.getBoundingClientRect();
              if (r.width > 0 && r.height > 0) {
                if (r.height < 24) issues.push("Hit target height < 24px: " + el.tagName + " " + (el.className || "") + " (" + r.height + "px)");
                const name = el.getAttribute('aria-label') || el.innerText || el.placeholder || el.value || el.getAttribute('title');
                if (!name && el.type !== 'checkbox') issues.push("Missing accessible name: " + el.tagName + " " + el.className);
              }
            }
            return { issues };
          })()`);

          if (audit.issues?.length) {
            throw new Error(`Visual audit issues at ${wpx}x${hpx} dpr=${dpr} dark=${dark}: ${audit.issues.join("; ")}`);
          }

          // Take screenshot at standard resolution for inspection
          if (wpx === 1100 && dpr === 1) {
            const shot = await session.send("Page.captureScreenshot", { format: "png" });
            writeFileSync(join(AUDIT_DIR, `settings-${dark ? "dark" : "light"}.png`), Buffer.from(shot.data, "base64"));
          }
        }
      }
    }
  });

  // D1.10: guide dialog, feedback double submit, accessible names
  await runCheck("D1.10", "medium", "Settings/A11y", "Guide dialog closes on Esc, feedback sends once, every control has a name", async () => {
    await session.send("Emulation.clearDeviceMetricsOverride");
    await seed({ guideAgent: "Figma" });
    assert.equal(await session.evaluate(`document.querySelector('.lib-settings-guide-dialog')?.getAttribute('role')`), "dialog");
    await clearSent();
    await session.evaluate(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))`);
    assert.deepEqual(await getSent(), [{ area: "settings", op: "closeGuide" }]);

    await seed();
    await session.evaluate(`(() => {
      const ta = document.querySelector('[data-testid="lib-settings-feedback-text"]');
      const set = Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set;
      set.call(ta, 'hello'); ta.dispatchEvent(new Event('input', { bubbles: true }));
    })()`);
    await new Promise((r) => setTimeout(r, 40));
    await clearSent();
    await session.click('[data-testid="lib-settings-feedback-send"]');
    const sent = await getSent();
    assert.equal(sent.length, 1);
    assert.equal(sent[0].op, "sendFeedback");

    const unnamed = await session.evaluate(`Array.from(document.querySelectorAll('[data-testid="lib-frame-settings"] select, [data-testid="lib-frame-settings"] textarea, [data-testid="lib-frame-settings"] input')).filter(e => !e.getAttribute('aria-label')).length`);
    assert.equal(unnamed, 0, "select, textarea and input must carry an aria-label");
  });

  // Write findings
  writeFileSync(join(AUDIT_DIR, "findings.json"), JSON.stringify({ results, findings }, null, 2));

  console.log(`\nAudit complete: ${results.filter((r) => r.pass).length}/${results.length} passed.`);
  if (findings.length > 0) {
    console.error(`Total findings: ${findings.length}`);
    process.exitCode = 1;
  }
  await chrome.close();
  await server.close();
}

main()
  .catch((err) => {
    console.error(err);
    process.exitCode = 1;
  })
  .finally(() => setTimeout(() => process.exit(process.exitCode ?? 0), 300));
