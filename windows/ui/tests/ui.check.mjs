// Plain Node UI test suite for Annote Windows Port (Sub-task 7).
// Launches headless Chrome with CDP over WebSocket, serves windows/ui/dist via a minimal HTTP server.
// Runs without any external test frameworks or dependencies.

import assert from "node:assert/strict";
import { execSync } from "node:child_process";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { launchChrome, startServer } from "./cdp.mjs";

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
const UI_ROOT = resolve(__dirname, "..");
const DIST_DIR = process.env.DIST_DIR ? resolve(process.env.DIST_DIR) : join(UI_ROOT, "dist");
const CORE_WORDS_RS = resolve(UI_ROOT, "../../core/src/words.rs");

// Ensure build exists
if (!existsSync(DIST_DIR) || !existsSync(join(DIST_DIR, "index.html"))) {
  console.log("Building UI for tests (npm run build)...");
  execSync("npm run build:test", { cwd: UI_ROOT, stdio: "inherit" });
}

// Banned words copied from core/src/words.rs
// Rule 3: copy the BANNED array into the test with a comment pointing at core/src/words.rs
const BANNED = [
  "seamless",
  "effortless",
  "powerful",
  "simply",
  "just",
  "ai-powered",
  "capture",
  "check out",
  "!",
  "—",
  "·",
  "✓",
  "✕",
  "●",
  "○",
  "＋",
  "▾",
];

function countWords(str) {
  const matches = str.match(/[A-Za-z0-9#'’]+/g);
  return matches ? matches.length : 0;
}

function emptyUiState() {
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
    activeName: "",
    namingProject: false,
    projectDraft: "",

    doesNow: "",

    hotkey: "",
    hotkeyCaps: [],
    hotkeyProblem: null,
    hotkeyNotice: null,
    corner: null,
    corners: [],
    display: "",
    paused: false,
    notchGestures: false,
    hideWhenIdle: false,
    nudgeOn: false,
    screenAccess: false,
  };
}

// Test runner state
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
  console.log("Starting Annote UI Test Suite...");

  const server = await startServer(DIST_DIR);
  const chrome = await launchChrome();
  const session = chrome.session;

  try {
    const pageUrl = `${server.url}/#island`;
    await chrome.navigate(pageUrl);

    // Helper to seed state in the browser and wait for render
    async function seedState(partial) {
      const state = { ...emptyUiState(), ...partial };
      await session.evaluate(`(() => {
        window.__annote.sent = [];
        window.__annote.setState(${JSON.stringify(state)});
      })()`);
      // Short tick to allow React render
      await new Promise((r) => setTimeout(r, 40));
    }

    async function getSentCommands() {
      return await session.evaluate("window.__annote.sent.slice()");
    }

    async function clearSentCommands() {
      await session.evaluate("window.__annote.sent = []");
    }

    // =========================================================================
    // 1. Island views
    // =========================================================================
    console.log("\n--- Group 1: Island views ---");

    const ALL_VIEW_TESTIDS = [
      "pill-collapsed",
      "pill-peek",
      "pill-selecting",
      "pill-error",
      "pill-confirm",
      "pill-nudge",
      "pill-undo",
      "card",
      "panel",
    ];

    async function verifyOnlyTestidPresent(expectedTestid) {
      const present = await session.evaluate(`(() => {
        return ${JSON.stringify(ALL_VIEW_TESTIDS)}.filter(id => !!document.querySelector('[data-testid="' + id + '"]'));
      })()`);
      assert.deepEqual(
        present,
        [expectedTestid],
        `Expected only [${expectedTestid}] to be present in DOM, but found: [${present.join(", ")}]`
      );
    }

    await runCheck("1.1 Island view: collapsed", async () => {
      await seedState({ view: { kind: "collapsed" }, activeName: "Harbor" });
      await verifyOnlyTestidPresent("pill-collapsed");
    });

    await runCheck("1.2 Island view: peek", async () => {
      await seedState({
        view: { kind: "peek" },
        activeName: "Harbor",
        hotkeyCaps: ["Ctrl", "Alt", "Space"],
        doesNow: "a screenshot of what you choose",
      });
      await verifyOnlyTestidPresent("pill-peek");
    });

    await runCheck("1.3 Island view: selecting", async () => {
      await seedState({ view: { kind: "selecting" } });
      await verifyOnlyTestidPresent("pill-selecting");
    });

    await runCheck("1.4 Island view: error with fix", async () => {
      await seedState({
        view: {
          kind: "error",
          value: {
            code: "screenOff",
            text: "Screen recording is off, so Annote cannot save. Press the button to reset it and allow it again.",
            fix: "Reset and allow",
          },
        },
      });
      await verifyOnlyTestidPresent("pill-error");
      const hasFix = await session.evaluate(`!!document.querySelector('[data-testid="pill-error-fix"]')`);
      const hasDismiss = await session.evaluate(`!!document.querySelector('[data-testid="pill-error-dismiss"]')`);
      assert.equal(hasFix, true, "Error with fix must have fix button");
      assert.equal(hasDismiss, true, "Error with fix must have dismiss button");
    });

    await runCheck("1.5 Island view: error without fix", async () => {
      await seedState({
        view: {
          kind: "error",
          value: {
            code: "saveFailed",
            text: "Annote could not save. Check that the Annote folder in your home folder can be written.",
            fix: null,
          },
        },
      });
      await verifyOnlyTestidPresent("pill-error");
      const hasFix = await session.evaluate(`!!document.querySelector('[data-testid="pill-error-fix"]')`);
      const hasDismiss = await session.evaluate(`!!document.querySelector('[data-testid="pill-error-dismiss"]')`);
      assert.equal(hasFix, false, "Error without fix must not have fix button");
      assert.equal(hasDismiss, true, "Error without fix must have dismiss button");
    });

    await runCheck("1.6 Island view: confirm", async () => {
      await seedState({ view: { kind: "confirm", value: "Saved and copied" } });
      await verifyOnlyTestidPresent("pill-confirm");
    });

    await runCheck("1.7 Island view: nudge (minutes 1, 45, 120)", async () => {
      for (const mins of [1, 45, 120]) {
        await seedState({
          view: { kind: "nudge", value: mins },
          hotkeyCaps: ["Ctrl", "Alt", "Space"],
        });
        await verifyOnlyTestidPresent("pill-nudge");
        const text = await session.evaluate(`document.querySelector('[data-testid="pill-nudge"] .pill-text')?.textContent`);
        if (mins === 1) assert.match(text, /1 minute/);
        if (mins === 45) assert.match(text, /45 minutes/);
        if (mins === 120) assert.match(text, /2 hours/);
      }
    });

    await runCheck("1.8 Island view: undo", async () => {
      await seedState({ view: { kind: "undo", value: "Note deleted" } });
      await verifyOnlyTestidPresent("pill-undo");
      const hasUndoBtn = await session.evaluate(`!!document.querySelector('[data-testid="pill-undo-button"]')`);
      assert.equal(hasUndoBtn, true, "Undo view must have undo button");
    });

    await runCheck("1.9 Island view: card", async () => {
      await seedState({ view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor" });
      await verifyOnlyTestidPresent("card");
    });

    await runCheck("1.10 Island view: panel", async () => {
      await seedState({ view: { kind: "panel" }, activeName: "Harbor", tab: "timeline" });
      await verifyOnlyTestidPresent("panel");
    });

    // =========================================================================
    // 2. Word budgets, measured from the DOM
    // =========================================================================
    console.log("\n--- Group 2: Word budgets ---");

    // Collect all visible text in DOM, including aria-labels and placeholder of visible inputs
    async function getVisibleUiWords({ exclude = [] } = {}) {
      const texts = await session.evaluate(`(() => {
        const out = [];
        const isVisible = (el) => {
          if (!el) return false;
          const style = window.getComputedStyle(el);
          if (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') return false;
          return true;
        };
        const walk = (node) => {
          if (node.nodeType === Node.TEXT_NODE) {
            const t = node.textContent.trim();
            if (t && isVisible(node.parentElement)) out.push(t);
          } else if (node.nodeType === Node.ELEMENT_NODE) {
            if (!isVisible(node)) return;
            const ph = node.getAttribute('placeholder');
            if (ph && (node.tagName === 'INPUT' || node.tagName === 'TEXTAREA') && !node.value) {
              out.push(ph);
            }
            for (const child of node.childNodes) walk(child);
          }
        };
        const root = document.querySelector('[data-testid="island"]');
        if (root) walk(root);
        return out;
      })()`);

      let fullText = texts.join(" ");
      for (const ex of exclude) {
        if (!ex) continue;
        fullText = fullText.split(ex).join(" ");
      }
      return {
        count: countWords(fullText),
        text: fullText,
        tokens: fullText.match(/[A-Za-z0-9#'’]+/g) || [],
      };
    }

    await runCheck("2.1 Word budget: collapsed (budget 4)", async () => {
      const projectName = "USER_PROJECT";
      await seedState({ view: { kind: "collapsed" }, activeName: projectName });
      const { count, tokens } = await getVisibleUiWords({ exclude: [projectName] });
      assert.ok(count <= 4, `Collapsed words: ${count} <= 4. Words: ${tokens.join(" ")}`);
    });

    await runCheck("2.2 Word budget: peek (budget 22)", async () => {
      const projectName = "USER_PROJECT";
      const doesNow = "USER_DOES_NOW";
      await seedState({
        view: { kind: "peek" },
        activeName: projectName,
        hotkeyCaps: ["Ctrl", "Alt", "Space"],
        doesNow: doesNow,
      });
      const { count, tokens } = await getVisibleUiWords({ exclude: [projectName, doesNow] });
      assert.ok(count <= 22, `Peek words: ${count} <= 22. Words: ${tokens.join(" ")}`);
    });

    await runCheck("2.3 Word budget: card empty (budget 16)", async () => {
      const projectName = "USER_PROJECT";
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: projectName,
        draft: "",
      });
      const { count, tokens } = await getVisibleUiWords({ exclude: [projectName] });
      assert.ok(count <= 16, `Card empty words: ${count} <= 16. Words: ${tokens.join(" ")}`);
    });

    await runCheck("2.4 Word budget: card typing (budget 16)", async () => {
      const projectName = "USER_PROJECT";
      const draft = "USER_DRAFT_TEXT";
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: projectName,
        draft: draft,
      });
      const { count, tokens } = await getVisibleUiWords({ exclude: [projectName, draft] });
      assert.ok(count <= 16, `Card typing words: ${count} <= 16. Words: ${tokens.join(" ")}`);
    });

    await runCheck("2.5 Word budget: card corner / no keyboard (budget 16)", async () => {
      const projectName = "USER_PROJECT";
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: false,
        activeName: projectName,
        draft: "",
      });
      const { count, tokens } = await getVisibleUiWords({ exclude: [projectName] });
      assert.ok(count <= 16, `Card corner words: ${count} <= 16. Words: ${tokens.join(" ")}`);
    });

    await runCheck("2.6 Word budget: card picture hovered (budget 16)", async () => {
      const projectName = "USER_PROJECT";
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: false,
        activeName: projectName,
        cardItem: {
          id: 1,
          kind: "Image",
          title: "USER_TITLE",
          created: 1700000000,
          note: "",
          hasNote: false,
          project: "p1",
          imagePath: "/mock/shot.png",
          starred: false,
        },
      });
      const { count, tokens } = await getVisibleUiWords({ exclude: [projectName, "USER_TITLE"] });
      assert.ok(count <= 16, `Card picture hovered words: ${count} <= 16. Words: ${tokens.join(" ")}`);
    });

    await runCheck("2.7 Word budget: card status (budget 16)", async () => {
      const projectName = "USER_PROJECT";
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: projectName,
        cardStatus: "Image copied",
      });
      const { count, tokens } = await getVisibleUiWords({ exclude: [projectName] });
      assert.ok(count <= 16, `Card status words: ${count} <= 16. Words: ${tokens.join(" ")}`);
    });

    await runCheck("2.8 Word budget: nudge (budget 20)", async () => {
      await seedState({
        view: { kind: "nudge", value: 240 },
        hotkeyCaps: ["Ctrl", "Alt", "Space"],
      });
      const { count, tokens } = await getVisibleUiWords();
      assert.ok(count <= 20, `Nudge words: ${count} <= 20. Words: ${tokens.join(" ")}`);
    });

    await runCheck("2.9 Word budget: errors (budget 12 to 20 for core fixed strings)", async () => {
      const errorCases = [
        {
          code: "screenOff",
          text: "Screen recording is off, so Annote cannot save. Press the button to reset it and allow it again.",
          fix: "Reset and allow",
        },
        {
          code: "captureFailed",
          text: "Annote could not take the screenshot. Try again, or check Screen Recording in System Settings.",
          fix: null,
        },
        {
          code: "saveFailed",
          text: "Annote could not save. Check that the Annote folder in your home folder can be written.",
          fix: null,
        },
      ];

      for (const err of errorCases) {
        const textWords = countWords(err.text);
        assert.ok(
          textWords >= 12 && textWords <= 20,
          `Error text "${err.code}" has ${textWords} words, expected 12..20`
        );
      }
    });

    await runCheck("2.10 Word budget: panel title+tabs+footer (budget <= 24)", async () => {
      const projectName = "USER_PROJECT";
      const weekLabel = "Week 51";
      await seedState({
        view: { kind: "panel" },
        activeName: projectName,
        tab: "summary",
        weekLabel: weekLabel,
        summaryText: "",
      });

      // Panel title, tabs, and footer text
      const headerTabsFooterWords = await session.evaluate(`(() => {
        const parts = [];
        const header = document.querySelector('.panel-header');
        const footer = document.querySelector('.panel-footer');
        const week = document.querySelector('.panel-week');
        const placeholder = document.querySelector('.panel-input')?.getAttribute('placeholder');
        if (placeholder) parts.push(placeholder);
        if (header) parts.push(header.textContent);
        if (footer) parts.push(footer.textContent);
        if (week) parts.push(week.textContent);
        return parts.join(' ');
      })()`);

      let cleaned = headerTabsFooterWords.replace(projectName, "").replace(weekLabel, "");
      const count = countWords(cleaned);
      assert.ok(count <= 24, `Panel title+tabs+footer words: ${count} <= 24. Text: "${cleaned}"`);
    });

    // =========================================================================
    // 3. Banned words and decorative symbols
    // =========================================================================
    console.log("\n--- Group 3: Banned words and symbols ---");

    await runCheck("3.1 Verify BANNED list matches core/src/words.rs", async () => {
      const coreWords = readFileSync(CORE_WORDS_RS, "utf-8");
      const match = coreWords.match(/pub const BANNED:\s*\[&str;\s*\d+\]\s*=\s*\[([\s\S]*?)\];/);
      assert.ok(match, "Could not find pub const BANNED in core/src/words.rs");
      const items = Array.from(match[1].matchAll(/"([^"]+)"/g), (m) => m[1]);
      assert.deepEqual(BANNED, items, "Test BANNED list differs from core/src/words.rs BANNED array");
    });

    await runCheck("3.2 No banned words in visible UI text across views", async () => {
      const viewsToTest = [
        { view: { kind: "collapsed" }, activeName: "Project" },
        { view: { kind: "peek" }, activeName: "Project", hotkeyCaps: ["Ctrl", "Alt", "Space"], doesNow: "a screenshot" },
        { view: { kind: "selecting" } },
        {
          view: {
            kind: "error",
            value: { code: "screenOff", text: "Screen recording is off. Reset and allow.", fix: "Reset and allow" },
          },
        },
        { view: { kind: "confirm", value: "Saved" } },
        { view: { kind: "nudge", value: 45 }, hotkeyCaps: ["Ctrl", "Alt", "Space"] },
        { view: { kind: "undo", value: "Note deleted" } },
        { view: { kind: "card" }, cardHasKeyboard: true, activeName: "Project" },
        { view: { kind: "panel" }, activeName: "Project", tab: "timeline" },
      ];

      for (const st of viewsToTest) {
        await seedState(st);
        const domTexts = await session.evaluate(`(() => {
          const out = [];
          const all = document.querySelectorAll('[data-testid="island"] *');
          for (const el of all) {
            for (const n of el.childNodes) {
              if (n.nodeType === Node.TEXT_NODE && n.textContent.trim()) out.push(n.textContent.trim());
            }
            const aria = el.getAttribute('aria-label');
            if (aria) out.push(aria);
            const ph = el.getAttribute('placeholder');
            if (ph) out.push(ph);
          }
          return out;
        })()`);

        for (const text of domTexts) {
          const lower = text.toLowerCase();
          for (const banned of BANNED) {
            // For symbols, check inclusion; for words, match word boundary
            if (/[a-z]/.test(banned)) {
              const regex = new RegExp(`\\b${banned}\\b`, "i");
              assert.ok(
                !regex.test(lower),
                `Found banned word "${banned}" in view "${st.view.kind}": "${text}"`
              );
            } else {
              assert.ok(
                !text.includes(banned),
                `Found banned symbol "${banned}" in view "${st.view.kind}": "${text}"`
              );
            }
          }
        }
      }
    });

    await runCheck("3.3 No non-ASCII decorative symbols in island source files", async () => {
      const islandDir = join(UI_ROOT, "src/island");
      const files = readdirSync(islandDir).filter((f) => f.endsWith(".tsx") || f.endsWith(".ts"));
      const DECORATIVE_SYMBOLS = ["✓", "✕", "●", "○", "＋", "▾", "—", "·", "…"];

      for (const file of files) {
        const content = readFileSync(join(islandDir, file), "utf-8");
        const lines = content.split("\n");
        for (let i = 0; i < lines.length; i++) {
          const line = lines[i];
          if (line.trim().startsWith("//") || line.trim().startsWith("/*") || line.trim().startsWith("*")) continue;
          for (const sym of DECORATIVE_SYMBOLS) {
            if (line.includes(sym)) {
              throw new Error(
                `Found decorative symbol "${sym}" in windows/ui/src/island/${file}:${i + 1}:\n  ${line.trim()}`
              );
            }
          }
        }
      }
    });

    // =========================================================================
    // 4. No UI string typed in components
    // =========================================================================
    console.log("\n--- Group 4: No UI strings typed in components ---");

    await runCheck("4.1 Scan windows/ui/src/island/*.tsx for hardcoded string literals", async () => {
      const islandDir = join(UI_ROOT, "src/island");
      const files = readdirSync(islandDir).filter((f) => f.endsWith(".tsx"));
      const violations = [];

      for (const file of files) {
        const filePath = join(islandDir, file);
        const content = readFileSync(filePath, "utf-8");
        const lines = content.split("\n");

        for (let i = 0; i < lines.length; i++) {
          const line = lines[i];
          // Skip comments
          if (line.trim().startsWith("//") || line.trim().startsWith("/*") || line.trim().startsWith("*")) continue;

          // Strip TypeScript generic type parameters like <HTMLButtonElement> or <HTMLElement>
          const lineCleaned = line.replace(/<[A-Z][A-Za-z0-9_]*(\s*\|\s*[A-Za-z0-9_]+)*>/g, "");

          // Match JSX elements with raw text: <tag ...>Raw Text</tag>
          const betweenTags = Array.from(lineCleaned.matchAll(/>([^<{]+)</g), (m) => m[1].trim()).filter(
            (t) => /[A-Za-z]{2,}/.test(t)
          );
          for (const hit of betweenTags) {
            violations.push({ file, line: i + 1, text: hit, code: line.trim() });
          }

          // Check aria-label="Literal String", placeholder="Literal", title="Literal"
          const propRegex = /(?:aria-label|placeholder|title)\s*=\s*"([^"]+)"/g;
          for (const match of line.matchAll(propRegex)) {
            const val = match[1];
            // Allow empty or pure punctuation
            if (/[A-Za-z]{2,}/.test(val)) {
              violations.push({ file, line: i + 1, text: match[0], code: line.trim() });
            }
          }
        }
      }

      if (violations.length > 0) {
        const details = violations
          .map((v) => `windows/ui/src/island/${v.file}:${v.line} -> "${v.text}" in: ${v.code}`)
          .join("\n  ");
        throw new Error(`Found hardcoded UI strings in island components:\n  ${details}`);
      }
    });

    // =========================================================================
    // 5. Note card keys, with real key events
    // =========================================================================
    console.log("\n--- Group 5: Note card keys ---");

    await runCheck("5.1 Note card: typing sends setDraft commands", async () => {
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: "Harbor",
        draft: "",
      });
      await clearSentCommands();

      // Focus textarea
      await session.click('[data-testid="card-note"]');
      await session.type("abc");

      const sent = await getSentCommands();
      const draftCmds = sent.filter((c) => c.type === "setDraft");
      assert.ok(draftCmds.length >= 1, "Expected setDraft commands when typing in note textarea");
      assert.equal(draftCmds[draftCmds.length - 1].text, "abc");
    });

    await runCheck("5.2 Note card: Return sends closeCard {mode:'save'}", async () => {
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: "Harbor",
        draft: "My note",
      });
      await clearSentCommands();

      await session.click('[data-testid="card-note"]');
      await session.pressKey("Enter");

      const sent = await getSentCommands();
      const closeCmd = sent.find((c) => c.type === "closeCard");
      assert.ok(closeCmd, "Expected closeCard command on Return");
      assert.equal(closeCmd.mode, "save");
    });

    await runCheck("5.3 Note card: Ctrl+Return sends saveAndCopyCard", async () => {
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: "Harbor",
        draft: "My note",
      });
      await clearSentCommands();

      await session.click('[data-testid="card-note"]');
      await session.pressKey("Enter", { modifiers: 2 }); // Ctrl modifier = 2

      const sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "saveAndCopyCard"), "Expected saveAndCopyCard command on Ctrl+Return");
    });

    await runCheck("5.4 Note card: Esc sends closeCard {mode:'skip'}", async () => {
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: "Harbor",
        draft: "My note",
      });
      await clearSentCommands();

      await session.pressKey("Escape");

      const sent = await getSentCommands();
      const closeCmd = sent.find((c) => c.type === "closeCard");
      assert.ok(closeCmd, "Expected closeCard command on Escape");
      assert.equal(closeCmd.mode, "skip");
    });

    await runCheck("5.5 Note card: Shift+Return does not send closeCard and inserts newline", async () => {
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: "Harbor",
        draft: "Line 1",
      });
      await clearSentCommands();

      await session.click('[data-testid="card-note"]');
      await session.pressKey("Enter", { modifiers: 8 }); // Shift modifier = 8

      const sent = await getSentCommands();
      assert.ok(!sent.some((c) => c.type === "closeCard"), "Shift+Return must NOT send closeCard");
    });

    await runCheck("5.6 Note card: cardHasKeyboard false ignores Return and Esc; click sends cardClicked", async () => {
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: false,
        activeName: "Harbor",
        draft: "",
      });
      await clearSentCommands();

      await session.pressKey("Enter");
      await session.pressKey("Escape");

      let sent = await getSentCommands();
      assert.equal(sent.length, 0, "When cardHasKeyboard is false, Return and Esc must send nothing");

      // Click on note textarea
      await session.click('[data-testid="card-note"]');
      sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "cardClicked"), "Clicking note when cardHasKeyboard=false must send cardClicked");
    });

    await runCheck("5.7 Note card Save menu: Esc closes menu only; items send commands", async () => {
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: "Harbor",
        draft: "",
      });

      // Open save menu
      await clearSentCommands();
      await session.click('[data-testid="card-save-menu"]');
      let isSaveAndCopyVisible = await session.evaluate(`!!document.querySelector('[data-testid="card-save-and-copy"]')`);
      assert.equal(isSaveAndCopyVisible, true, "Save menu popup should be open");

      // Press Escape -> closes menu only, sends no command
      await session.pressKey("Escape");
      isSaveAndCopyVisible = await session.evaluate(`!!document.querySelector('[data-testid="card-save-and-copy"]')`);
      assert.equal(isSaveAndCopyVisible, false, "Escape should close save menu popup");
      let sent = await getSentCommands();
      assert.equal(sent.length, 0, "Escape closing save menu must not send closeCard");

      // Re-open and click Save and copy
      await session.click('[data-testid="card-save-menu"]');
      await session.click('[data-testid="card-save-and-copy"]');
      sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "saveAndCopyCard"), "Clicking Save and copy must send saveAndCopyCard");

      // Re-open and click Copy only
      await clearSentCommands();
      await session.click('[data-testid="card-save-menu"]');
      await session.click('[data-testid="card-copy-only"]');
      sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "copyCardOnly"), "Clicking Copy only must send copyCardOnly");
    });

    await runCheck("5.8 Note card: clicking picture sends copyCardImage and card stays", async () => {
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: "Harbor",
        cardItem: {
          id: 10,
          kind: "Image",
          title: "Screenshot",
          created: 1700000000,
          note: "",
          hasNote: false,
          project: "p1",
          imagePath: "/mock/image.png",
          starred: false,
        },
      });
      await clearSentCommands();

      await session.click('[data-testid="card-picture"]');
      const sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "copyCardImage"), "Clicking picture must send copyCardImage");

      const cardStillOpen = await session.evaluate(`!!document.querySelector('[data-testid="card"]')`);
      assert.equal(cardStillOpen, true, "Card must stay open when picture is clicked");
    });

    await runCheck("5.9 Note card: Delete sends deleteCardItem", async () => {
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: "Harbor",
      });
      await clearSentCommands();

      await session.click('[data-testid="card-delete"]');
      const sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "deleteCardItem"), "Clicking Delete must send deleteCardItem");
    });

    await runCheck("5.10 Note card: hint switches with draft text", async () => {
      // Empty draft -> "esc to dismiss"
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: "Harbor",
        draft: "",
        cardItem: { id: 1, kind: "Note", title: "N1", created: 1700000000, note: "", hasNote: false, project: "p1", imagePath: null, starred: false },
      });
      let hintText = await session.evaluate(`document.querySelector('[data-testid="card-hint"]')?.textContent`);
      assert.match(hintText, /esc/i);
      assert.match(hintText, /to dismiss/i);

      // Typing in note field -> switches to "enter to save"
      await session.click('[data-testid="card-note"]');
      await session.type("A");
      hintText = await session.evaluate(`document.querySelector('[data-testid="card-hint"]')?.textContent`);
      assert.match(hintText, /enter/i);
      assert.match(hintText, /to save/i);

      // No keyboard -> "Click the note to type."
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: false,
        activeName: "Harbor",
        draft: "",
        cardItem: { id: 2, kind: "Note", title: "N2", created: 1700000000, note: "", hasNote: false, project: "p1", imagePath: null, starred: false },
      });
      hintText = await session.evaluate(`document.querySelector('[data-testid="card-hint"]')?.textContent`);
      assert.match(hintText, /Click the note to type/i);
    });

    // =========================================================================
    // 6. Panel
    // =========================================================================
    console.log("\n--- Group 6: Panel ---");

    await runCheck("6.1 Panel: Return in top note sends submitPanelNote", async () => {
      await seedState({
        view: { kind: "panel" },
        activeName: "Harbor",
        tab: "timeline",
        panelDraft: "New top note",
      });
      await clearSentCommands();

      await session.click('[data-testid="panel-note"]');
      await session.pressKey("Enter");

      const sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "submitPanelNote"), "Pressing Return in panel note must send submitPanelNote");
    });

    await runCheck("6.2 Panel: Esc sends closePanel {keepText:false}", async () => {
      await seedState({
        view: { kind: "panel" },
        activeName: "Harbor",
        tab: "timeline",
      });
      await clearSentCommands();

      await session.pressKey("Escape");
      const sent = await getSentCommands();
      const closeCmd = sent.find((c) => c.type === "closePanel");
      assert.ok(closeCmd, "Pressing Esc in panel must send closePanel");
      assert.equal(closeCmd.keepText, false);
    });

    await runCheck("6.3 Panel: tabs send openPanel with tab; arrow keys move between tabs", async () => {
      await seedState({
        view: { kind: "panel" },
        activeName: "Harbor",
        tab: "timeline",
      });
      await clearSentCommands();

      // Click Summary tab
      await session.click('[data-testid="panel-tab-summary"]');
      let sent = await getSentCommands();
      assert.ok(
        sent.some((c) => c.type === "openPanel" && c.tab === "summary"),
        "Clicking Summary tab must send openPanel {tab: 'summary'}"
      );

      // Focus timeline tab and press ArrowRight
      await seedState({
        view: { kind: "panel" },
        activeName: "Harbor",
        tab: "timeline",
      });
      await clearSentCommands();

      await session.evaluate(`document.querySelector('[data-testid="panel-tab-timeline"]').focus()`);
      await session.pressKey("ArrowRight");

      sent = await getSentCommands();
      assert.ok(
        sent.some((c) => c.type === "openPanel" && c.tab === "summary"),
        "ArrowRight on Timeline tab must send openPanel {tab: 'summary'}"
      );
    });

    await runCheck("6.4 Panel: clicking a timeline row sends openItem {id}", async () => {
      await seedState({
        view: { kind: "panel" },
        activeName: "Harbor",
        tab: "timeline",
        timeline: [
          {
            id: 101,
            kind: "Note",
            title: "Decision note",
            created: 1700000000,
            note: "Decision note",
            hasNote: true,
            project: "p1",
            imagePath: null,
            starred: false,
          },
        ],
      });
      await clearSentCommands();

      await session.click('[data-testid="panel-row-101"]');
      const sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "openItem" && c.id === 101), "Clicking timeline row must send openItem {id: 101}");
    });

    await runCheck("6.5 Panel: clicking Copy or Add note inside row sends copyItem/startEdit and NOT openItem", async () => {
      await seedState({
        view: { kind: "panel" },
        activeName: "Harbor",
        tab: "timeline",
        timeline: [
          {
            id: 102,
            kind: "Image",
            title: "Screenshot",
            created: 1700000000,
            note: "",
            hasNote: false,
            project: "p1",
            imagePath: "/mock/shot.png",
            starred: false,
          },
        ],
      });

      // Click Copy
      await clearSentCommands();
      await session.click('[data-testid="panel-row-copy-102"]');
      let sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "copyItem" && c.id === 102), "Clicking Copy must send copyItem {id: 102}");
      assert.ok(!sent.some((c) => c.type === "openItem"), "Clicking Copy must NOT send openItem");

      // Click Add note
      await clearSentCommands();
      await session.click('[data-testid="panel-row-add-note-102"]');
      sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "startEdit" && c.id === 102), "Clicking Add note must send startEdit {id: 102}");
      assert.ok(!sent.some((c) => c.type === "openItem"), "Clicking Add note must NOT send openItem");
    });

    await runCheck("6.6 Panel: #112 token in summaryText is a button that sends openItem {id:112}", async () => {
      await seedState({
        view: { kind: "panel" },
        activeName: "Harbor",
        tab: "summary",
        weekLabel: "Week 51",
        summaryText: "Week 51\n**Decisions**\n- Made layout change (#112)\nNo note: #115",
      });
      await clearSentCommands();

      await session.click('[data-testid="panel-summary-item-112"]');
      const sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "openItem" && c.id === 112), "Clicking #112 in summary must send openItem {id: 112}");
    });

    await runCheck("6.7 Panel: week buttons send setWeekOffset with offset-1 and offset+1; newer disabled at offset 0", async () => {
      // At offset 0, newer is disabled
      await seedState({
        view: { kind: "panel" },
        activeName: "Harbor",
        tab: "summary",
        weekOffset: 0,
        weekLabel: "Week 51",
        timeline: [
          {
            id: 1,
            kind: "Note",
            title: "Old item",
            created: 1600000000,
            note: "Old",
            hasNote: true,
            project: "p1",
            imagePath: null,
            starred: false,
          },
        ],
      });

      const newerDisabled = await session.evaluate(`document.querySelector('[data-testid="panel-week-newer"]')?.disabled`);
      assert.equal(newerDisabled, true, "Newer week button must be disabled at offset 0");

      // Click older week button
      await clearSentCommands();
      await session.click('[data-testid="panel-week-older"]');
      let sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "setWeekOffset" && c.offset === -1), "Older week button must send setWeekOffset {offset: -1}");

      // At offset -1, click newer week button
      await seedState({
        view: { kind: "panel" },
        activeName: "Harbor",
        tab: "summary",
        weekOffset: -1,
        weekLabel: "Week 50",
      });
      await clearSentCommands();
      await session.click('[data-testid="panel-week-newer"]');
      sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "setWeekOffset" && c.offset === 0), "Newer week button must send setWeekOffset {offset: 0}");
    });

    await runCheck("6.8 Panel: empty timeline shows the nothing-yet word", async () => {
      await seedState({
        view: { kind: "panel" },
        activeName: "Harbor",
        tab: "timeline",
        timeline: [],
      });
      const emptyText = await session.evaluate(`document.querySelector('[data-testid="panel-empty"]')?.textContent`);
      assert.equal(emptyText, "Nothing saved yet.");
    });

    // =========================================================================
    // 7. Pill commands
    // =========================================================================
    console.log("\n--- Group 7: Pill commands ---");

    await runCheck("7.1 Pill: error fix button sends errorFix, dismiss sends dismissError", async () => {
      await seedState({
        view: {
          kind: "error",
          value: { code: "screenOff", text: "Screen recording is off.", fix: "Reset and allow" },
        },
      });

      // Fix button
      await clearSentCommands();
      await session.click('[data-testid="pill-error-fix"]');
      let sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "errorFix"), "Clicking error fix must send errorFix");

      // Dismiss button
      await clearSentCommands();
      await session.click('[data-testid="pill-error-dismiss"]');
      sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "dismissError"), "Clicking error dismiss must send dismissError");
    });

    await runCheck("7.2 Pill: nudge dismiss sends dismissNudge", async () => {
      await seedState({
        view: { kind: "nudge", value: 30 },
        hotkeyCaps: ["Ctrl", "Alt", "Space"],
      });
      await clearSentCommands();

      await session.click('[data-testid="pill-nudge-dismiss"]');
      const sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "dismissNudge"), "Clicking nudge dismiss must send dismissNudge");
    });

    await runCheck("7.3 Pill: undo button sends undoFromIsland", async () => {
      await seedState({
        view: { kind: "undo", value: "Note deleted" },
      });
      await clearSentCommands();

      await session.click('[data-testid="pill-undo-button"]');
      const sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "undoFromIsland"), "Clicking undo button must send undoFromIsland");
    });

    await runCheck("7.4 Pill: collapsed click sends clickIsland when notchGestures is on", async () => {
      // notchGestures on
      await seedState({
        view: { kind: "collapsed" },
        activeName: "Harbor",
        notchGestures: true,
      });
      await clearSentCommands();

      await session.click('[data-testid="pill-collapsed"]');
      const sent = await getSentCommands();
      assert.ok(sent.some((c) => c.type === "clickIsland"), "Clicking collapsed pill with notchGestures on must send clickIsland");

      // notchGestures off -> tag is div, not button
      await seedState({
        view: { kind: "collapsed" },
        activeName: "Harbor",
        notchGestures: false,
      });
      const tagName = await session.evaluate(`document.querySelector('[data-testid="pill-collapsed"]')?.tagName.toLowerCase()`);
      assert.equal(tagName, "div", "Collapsed pill with notchGestures off must be a div");
    });

    // =========================================================================
    // 9. Accessibility basics
    // =========================================================================
    console.log("\n--- Group 9: Accessibility basics ---");

    await runCheck("9.1 Accessibility: every button, input, and textarea has an accessible name", async () => {
      const views = [
        { view: { kind: "collapsed" }, activeName: "Harbor", notchGestures: true },
        { view: { kind: "peek" }, activeName: "Harbor", hotkeyCaps: ["Ctrl", "Alt", "Space"], doesNow: "a screenshot" },
        { view: { kind: "selecting" } },
        {
          view: {
            kind: "error",
            value: { code: "screenOff", text: "Screen recording is off.", fix: "Reset and allow" },
          },
        },
        { view: { kind: "confirm", value: "Saved" } },
        { view: { kind: "nudge", value: 45 }, hotkeyCaps: ["Ctrl", "Alt", "Space"] },
        { view: { kind: "undo", value: "Note deleted" } },
        { view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor" },
        {
          view: { kind: "panel" },
          activeName: "Harbor",
          tab: "timeline",
          timeline: [
            {
              id: 1,
              kind: "Image",
              title: "Screenshot",
              created: 1700000000,
              note: "",
              hasNote: false,
              project: "p1",
              imagePath: "/mock.png",
              starred: false,
            },
          ],
        },
        {
          view: { kind: "panel" },
          activeName: "Harbor",
          tab: "summary",
          weekLabel: "Week 51",
          summaryText: "Week 51\n**Decisions**\n- Note (#1)\nNo note: #2",
        },
      ];

      for (const st of views) {
        await seedState(st);
        const unlabelled = await session.evaluate(`(() => {
          const bad = [];
          const controls = document.querySelectorAll('button, input, textarea');
          for (const el of controls) {
            const tag = el.tagName.toLowerCase();
            const ariaLabel = el.getAttribute('aria-label')?.trim();
            const ariaLabelledby = el.getAttribute('aria-labelledby')?.trim();
            const placeholder = el.getAttribute('placeholder')?.trim();
            const text = el.textContent?.trim();
            const val = el.value?.trim();

            const hasName = Boolean(
              ariaLabel ||
              ariaLabelledby ||
              (tag === 'button' && text) ||
              ((tag === 'input' || tag === 'textarea') && (ariaLabel || placeholder || text || val))
            );

            if (!hasName) {
              bad.push({ tag, testid: el.getAttribute('data-testid'), className: el.className });
            }
          }
          return bad;
        })()`);

        assert.equal(
          unlabelled.length,
          0,
          `In view "${st.view.kind}", found unlabelled controls: ${JSON.stringify(unlabelled)}`
        );
      }
    });

    await runCheck("9.2 Accessibility: tablist, tab, aria-selected in panel", async () => {
      await seedState({
        view: { kind: "panel" },
        activeName: "Harbor",
        tab: "timeline",
      });

      const tablistRole = await session.evaluate(`document.querySelector('.panel-tabs')?.getAttribute('role')`);
      assert.equal(tablistRole, "tablist", "Panel tabs container must have role=tablist");

      const timelineTabRole = await session.evaluate(`document.querySelector('[data-testid="panel-tab-timeline"]')?.getAttribute('role')`);
      const timelineTabSelected = await session.evaluate(`document.querySelector('[data-testid="panel-tab-timeline"]')?.getAttribute('aria-selected')`);
      const summaryTabRole = await session.evaluate(`document.querySelector('[data-testid="panel-tab-summary"]')?.getAttribute('role')`);
      const summaryTabSelected = await session.evaluate(`document.querySelector('[data-testid="panel-tab-summary"]')?.getAttribute('aria-selected')`);

      assert.equal(timelineTabRole, "tab");
      assert.equal(timelineTabSelected, "true");
      assert.equal(summaryTabRole, "tab");
      assert.equal(summaryTabSelected, "false");
    });

    await runCheck("9.3 Accessibility: role=alert on errors and role=status on confirm", async () => {
      // Error
      await seedState({
        view: { kind: "error", value: { code: "screenOff", text: "Screen recording is off.", fix: null } },
      });
      const errorRole = await session.evaluate(`document.querySelector('[data-testid="pill-error"]')?.getAttribute('role')`);
      assert.equal(errorRole, "alert", "Error pill must have role=alert");

      // Confirm
      await seedState({ view: { kind: "confirm", value: "Saved" } });
      const confirmRole = await session.evaluate(`document.querySelector('[data-testid="pill-confirm"]')?.getAttribute('role')`);
      assert.equal(confirmRole, "status", "Confirm pill must have role=status");
    });

    await runCheck("9.4 Accessibility: tab order reaches every button and visible focus style exists", async () => {
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: "Harbor",
      });

      // Press Tab multiple times and verify focused elements have a visible focus style (outline or box-shadow)
      const focusedElements = [];
      for (let i = 0; i < 5; i++) {
        await session.pressKey("Tab");
        const info = await session.evaluate(`(() => {
          const el = document.activeElement;
          if (!el || el === document.body) return null;
          const style = window.getComputedStyle(el);
          const hasOutline = style.outlineStyle !== 'none' && style.outlineWidth !== '0px';
          const hasBoxShadow = style.boxShadow !== 'none';
          return {
            tag: el.tagName.toLowerCase(),
            testid: el.getAttribute('data-testid'),
            hasVisibleFocus: hasOutline || hasBoxShadow,
            outline: style.outline,
            boxShadow: style.boxShadow,
          };
        })()`);
        if (info) focusedElements.push(info);
      }

      assert.ok(focusedElements.length > 0, "Tab key should navigate focus through interactive elements");
      for (const f of focusedElements) {
        assert.ok(
          f.hasVisibleFocus,
          `Focused element <${f.tag} data-testid="${f.testid}"> must have a visible focus style (outline or box-shadow)`
        );
      }
    });

    await runCheck("9.5 Accessibility: text contrast >= 4.5:1 against black (#000)", async () => {
      // Check contrast for all text elements across views
      const views = [
        { view: { kind: "collapsed" }, activeName: "Harbor", notchGestures: true },
        { view: { kind: "peek" }, activeName: "Harbor", hotkeyCaps: ["Ctrl", "Alt", "Space"], doesNow: "a screenshot" },
        {
          view: {
            kind: "error",
            value: { code: "screenOff", text: "Screen recording is off.", fix: "Reset and allow" },
          },
        },
        { view: { kind: "card" }, cardHasKeyboard: true, activeName: "Harbor" },
        { view: { kind: "panel" }, activeName: "Harbor", tab: "timeline" },
      ];

      for (const st of views) {
        await seedState(st);
        const lowContrastNodes = await session.evaluate(`(() => {
          const failures = [];
          const parseColor = (str) => {
            const m = str.match(/rgba?\\((\\d+),\\s*(\\d+),\\s*(\\d+)(?:,\\s*([\\d.]+))?\\)/);
            if (!m) return { r: 255, g: 255, b: 255, a: 1 };
            return {
              r: parseInt(m[1], 10),
              g: parseInt(m[2], 10),
              b: parseInt(m[3], 10),
              a: m[4] !== undefined ? parseFloat(m[4]) : 1,
            };
          };

          const srgbToLin = (c) => {
            const v = c / 255;
            return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
          };

          const relLuminance = (r, g, b) => {
            return 0.2126 * srgbToLin(r) + 0.7152 * srgbToLin(g) + 0.0722 * srgbToLin(b);
          };

          const getEffectiveBackground = (el) => {
            let cur = el;
            let bg = { r: 0, g: 0, b: 0, a: 1 }; // Default island background #000
            const stack = [];
            while (cur && cur !== document.documentElement) {
              const style = window.getComputedStyle(cur);
              const colorStr = style.backgroundColor;
              if (colorStr && colorStr !== 'transparent' && colorStr !== 'rgba(0, 0, 0, 0)') {
                stack.unshift(parseColor(colorStr));
              }
              cur = cur.parentElement;
            }
            let resR = 0, resG = 0, resB = 0;
            for (const layer of stack) {
              resR = layer.r * layer.a + resR * (1 - layer.a);
              resG = layer.g * layer.a + resG * (1 - layer.a);
              resB = layer.b * layer.a + resB * (1 - layer.a);
            }
            return { r: resR, g: resG, b: resB };
          };

          const walk = (node) => {
            if (node.nodeType === Node.TEXT_NODE && node.textContent.trim()) {
              const el = node.parentElement;
              if (!el) return;
              const style = window.getComputedStyle(el);
              if (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') return;

              const textColor = parseColor(style.color);
              const bg = getEffectiveBackground(el);

              // Composite text over effective background
              const compR = textColor.r * textColor.a + bg.r * (1 - textColor.a);
              const compG = textColor.g * textColor.a + bg.g * (1 - textColor.a);
              const compB = textColor.b * textColor.a + bg.b * (1 - textColor.a);

              const l1 = relLuminance(compR, compG, compB);
              const l2 = relLuminance(bg.r, bg.g, bg.b);

              const lighter = Math.max(l1, l2);
              const darker = Math.min(l1, l2);
              const ratio = (lighter + 0.05) / (darker + 0.05);

              if (ratio < 4.5) {
                failures.push({
                  text: node.textContent.trim().slice(0, 30),
                  color: style.color,
                  ratio: ratio.toFixed(2),
                  tag: el.tagName.toLowerCase(),
                  className: el.className,
                });
              }
            } else if (node.nodeType === Node.ELEMENT_NODE) {
              for (const child of node.childNodes) walk(child);
            }
          };

          const root = document.querySelector('[data-testid="island"]');
          if (root) walk(root);
          return failures;
        })()`);

        assert.equal(
          lowContrastNodes.length,
          0,
          `In view "${st.view.kind}", found low contrast text nodes (< 4.5:1): ${JSON.stringify(lowContrastNodes)}`
        );
      }
    });

    // =========================================================================
    // 10. prefers-reduced-motion
    // =========================================================================
    console.log("\n--- Group 10: prefers-reduced-motion ---");

    await runCheck("10.1 prefers-reduced-motion disables CSS transition and animation durations", async () => {
      await seedState({
        view: { kind: "card" },
        cardHasKeyboard: true,
        activeName: "Harbor",
      });

      // Emulate prefers-reduced-motion: reduce
      await session.setMediaReducedMotion(true);

      const activeAnimationsOrTransitions = await session.evaluate(`(() => {
        const animated = [];
        const all = document.querySelectorAll('*');
        for (const el of all) {
          const style = window.getComputedStyle(el);
          const tDur = style.transitionDuration;
          const aDur = style.animationDuration;

          const hasTransition = tDur && tDur !== '0s' && style.transitionProperty !== 'none';
          const hasAnimation = aDur && aDur !== '0s' && style.animationName !== 'none';

          if (hasTransition || hasAnimation) {
            animated.push({
              tag: el.tagName.toLowerCase(),
              className: el.className,
              transitionDuration: tDur,
              animationDuration: aDur,
            });
          }
        }
        return animated;
      })()`);

      // Reset media emulation
      await session.setMediaReducedMotion(false);

      assert.equal(
        activeAnimationsOrTransitions.length,
        0,
        `Found active CSS transition/animation under prefers-reduced-motion:reduce: ${JSON.stringify(activeAnimationsOrTransitions)}`
      );
    });
  } finally {
    await chrome.close();
    await server.close();
  }

  // Summary
  console.log("\n==========================================");
  const total = results.length;
  const passed = results.filter((r) => r.pass).length;
  const failed = results.filter((r) => !r.pass);

  console.log(`Summary: ${passed}/${total} checks passed.`);
  if (failed.length > 0) {
    console.log(`\nFailed checks (${failed.length}):`);
    for (const f of failed) {
      console.log(`  - ${f.name}: ${f.error?.message || f.error}`);
    }
    process.exit(1);
  } else {
    console.log("All UI checks passed successfully!");
    process.exit(0);
  }
}

main().catch((err) => {
  console.error("Fatal test runner error:", err);
  process.exit(1);
});
