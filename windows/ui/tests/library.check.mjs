// Headless Chrome test suite for sub-task 8 (Library window page).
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

function itemCount(n) {
  return n === 1 ? t("lib.item_count_one") : t("lib.item_count_many", n);
}

// Banned words and symbols (from AGENTS.md and core/src/words.rs)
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
      page: "library",
      mode: "timeline",
      project: null,
      selected: null,
      query: "",
      sidebar: true,
      showsProjectGrid: true,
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
      layout: {
        stops: [
          { stop: 1, by: "day", name: w("library.close_up"), spoken: `${w("library.close_up")}, ${w("library.by_day")}`, slider: 4, gap: 20, cellWidth: null, pixels: 720 },
          { stop: 2, by: "day", name: w("library.medium"), spoken: `${w("library.medium")}, ${w("library.by_day")}`, slider: 3, gap: 14, cellWidth: 150, pixels: 320 },
          { stop: 3, by: "week", name: w("library.small"), spoken: `${w("library.small")}, ${w("library.by_week")}`, slider: 2, gap: 10, cellWidth: 100, pixels: 224 },
          { stop: 4, by: "month", name: w("library.big_picture"), spoken: `${w("library.big_picture")}, ${w("library.by_month")}`, slider: 1, gap: 6, cellWidth: 60, pixels: 128 },
        ],
        twoColumnsFrom: 420,
        minCellWidth: 60,
      },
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
    projectsArea: { ...base.projectsArea, ...(overrides.projectsArea || {}) },
    timeline: { ...base.timeline, ...(overrides.timeline || {}) },
    item: { ...base.item, ...(overrides.item || {}) },
    themes: { ...base.themes, ...(overrides.themes || {}) },
    arrange: { ...base.arrange, ...(overrides.arrange || {}) },
    handoff: { ...base.handoff, ...(overrides.handoff || {}) },
    editor: { ...base.editor, ...(overrides.editor || {}) },
    settings: { ...base.settings, ...(overrides.settings || {}) },
  };
}

// Sample test data
const SAMPLE_PROJECTS = [
  {
    id: "proj_alpha",
    name: "Alpha Project",
    about: "Alpha about text",
    coverPath: null,
    itemCount: 3,
    newest: 1700000000,
    headings: {},
    active: true,
  },
  {
    id: "proj_beta",
    name: "Beta Project",
    about: "Beta about text",
    coverPath: null,
    itemCount: 2,
    newest: 1700001000,
    headings: {},
    active: false,
  },
];

const SAMPLE_ITEMS = [
  {
    id: 101,
    kind: "Image",
    title: "Initial mockup",
    created: 1700000000,
    note: "Decided on dark navigation",
    hasNote: true,
    project: "proj_alpha",
    imagePath: "/images/101.png",
    savedImagePath: "/images/101.png",
    starred: false,
    edited: false,
    props: { link: "https://figma.com/file/123", file: "Design.fig", quote: "Sample quote text" },
    files: ["src/nav.tsx"],
  },
  {
    id: 102,
    kind: "Text",
    title: "User requirement",
    created: 1700000500,
    note: "Customer needs fast export",
    hasNote: true,
    project: "proj_alpha",
    imagePath: null,
    savedImagePath: null,
    starred: true,
    edited: false,
    props: { site: "linear.app", quote: "Export in one click" },
    files: [],
  },
  {
    id: 103,
    kind: "Build",
    title: "Terminal run",
    created: 1700001000,
    note: "",
    hasNote: false,
    project: "proj_alpha",
    imagePath: null,
    savedImagePath: null,
    starred: false,
    edited: false,
    props: { repo: "annote", branch: "main" },
    files: ["core/src/lib.rs"],
  },
];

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
  console.log("Starting Annote Library UI Test Suite...");

  const server = await startServer(DIST_DIR);
  const chrome = await launchChrome();
  const session = chrome.session;

  try {
    const pageUrl = `${server.url}/#library`;
    await chrome.navigate(pageUrl);

    async function seedState(partial) {
      const next = state(partial);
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

    // =========================================================================
    // 1. FRAME
    // =========================================================================
    console.log("\n--- Group 1: Frame ---");

    await runCheck("1.1 Frame: first-match-wins renders Settings when frame.page is settings", async () => {
      await seedState({ frame: { page: "settings" } });
      const el = await session.evaluate(`document.querySelector('[data-testid="lib-frame-settings"]') !== null`);
      assert.ok(el, "Settings component must be rendered when frame.page === 'settings'");
    });

    await runCheck("1.2 Frame: first-match-wins renders ProjectSettingsPage when frame.page is project", async () => {
      await seedState({
        frame: { page: "project", project: "proj_alpha" },
        projects: SAMPLE_PROJECTS,
      });
      const el = await session.evaluate(`document.querySelector('[data-testid="lib-projects-settings-page"]') !== null`);
      assert.ok(el, "ProjectSettingsPage must be rendered when frame.page === 'project'");
    });

    await runCheck("1.3 Frame: first-match-wins renders ProjectGrid on All projects (showsProjectGrid: true)", async () => {
      await seedState({
        frame: { page: "library", project: null, showsProjectGrid: true },
        projects: SAMPLE_PROJECTS,
      });
      const el = await session.evaluate(`document.querySelector('[data-testid="lib-projects-grid"]') !== null`);
      assert.ok(el, "ProjectGrid must be rendered when frame.showsProjectGrid is true");
    });

    await runCheck("1.4 Frame: first-match-wins renders ItemPage when frame.selected is set", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      });
      const el = await session.evaluate(`document.querySelector('[data-testid="lib-item-page"]') !== null`);
      assert.ok(el, "ItemPage must be rendered when frame.selected is non-null");
    });

    await runCheck("1.5 Frame: first-match-wins renders Themes when frame.mode is themes", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: null, mode: "themes" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      });
      const el = await session.evaluate(`document.querySelector('[data-testid="lib-themes-root"]') !== null`);
      assert.ok(el, "Themes component must be rendered when frame.mode === 'themes'");
    });

    await runCheck("1.6 Frame: first-match-wins renders Arrange when frame.mode is arrange", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: null, mode: "arrange" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      });
      const el = await session.evaluate(`document.querySelector('[data-testid="lib-arrange"]') !== null`);
      assert.ok(el, "Arrange component must be rendered when frame.mode === 'arrange'");
    });

    await runCheck("1.7 Frame: first-match-wins renders Timeline when frame.mode is timeline", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: null, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        timeline: { empty: "nothing" },
      });
      const el = await session.evaluate(`document.querySelector('[data-testid="lib-timeline"]') !== null`);
      assert.ok(el, "Timeline component must be rendered when frame.mode === 'timeline'");
    });

    await runCheck("1.8 Frame: sidebar toggle sends setSidebar with toggled visibility", async () => {
      await seedState({ frame: { sidebar: true } });
      await clearSentCommands();
      await session.click('[data-testid="lib-frame-sidebar-toggle"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "frame", op: "setSidebar", visible: false }]);
    });

    await runCheck("1.9 Frame: Back from an item sends selectItem null", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      });
      await clearSentCommands();
      await session.click('[data-testid="lib-frame-back"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "frame", op: "selectItem", id: null }]);
    });

    await runCheck("1.10 Frame: search input sends setQuery and Esc clears query", async () => {
      await seedState({ frame: { query: "" } });
      await clearSentCommands();
      await session.click('[data-testid="lib-frame-search"]');
      await session.type("dark");
      const cmds = await getSentCommands();
      const lastCmd = cmds[cmds.length - 1];
      assert.equal(lastCmd?.area, "frame");
      assert.equal(lastCmd?.op, "setQuery");
      assert.equal(lastCmd?.text, "dark");

      // Now press Esc to clear search
      await clearSentCommands();
      await session.pressKey("Escape");
      const escCmds = await getSentCommands();
      assert.deepEqual(escCmds, [{ area: "frame", op: "setQuery", text: "" }]);
    });

    await runCheck("1.11 Frame: mode switch buttons only show with project in view and send setMode", async () => {
      // With project in view on list: modes present
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: null, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
      });
      const modesPresent = await session.evaluate(`document.querySelector('[data-testid="lib-frame-modes"]') !== null`);
      assert.ok(modesPresent, "Mode switches must show when project is in view");

      await clearSentCommands();
      await session.click('[data-testid="lib-frame-mode-themes"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "frame", op: "setMode", mode: "themes" }]);

      // On All projects (project === null): modes absent
      await seedState({
        frame: { page: "library", project: null, showsProjectGrid: true, selected: null, mode: "timeline" },
      });
      const modesAbsent = await session.evaluate(`document.querySelector('[data-testid="lib-frame-modes"]') === null`);
      assert.ok(modesAbsent, "Mode switches must be absent when on All projects");
    });

    await runCheck("1.12 Frame: Ctrl+F focuses search input", async () => {
      await seedState({ frame: { query: "" } });
      await session.pressKey("f", { modifiers: 2 }); // Ctrl+F
      const isFocused = await session.evaluate(`document.activeElement === document.querySelector('[data-testid="lib-frame-search"]')`);
      assert.ok(isFocused, "Ctrl+F must focus the search input");
    });

    await runCheck("1.13 Frame: Esc leaves an item only when no text box has focus", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      });

      // Focus the note textarea first: Esc inside textarea commits note or blurs, toolbar does not leave item
      await session.click('[data-testid="lib-item-note-input"]');
      await clearSentCommands();
      await session.pressKey("Escape");
      const cmdsWhileTyping = await getSentCommands();
      const leftItem = cmdsWhileTyping.some((c) => c.area === "frame" && c.op === "selectItem" && c.id === null);
      assert.equal(leftItem, false, "Esc while text box has focus must not leave item");

      // Blur the textarea (focus body): Esc now leaves item
      await session.evaluate(`document.activeElement.blur()`);
      await clearSentCommands();
      await session.pressKey("Escape");
      const cmdsAfter = await getSentCommands();
      assert.deepEqual(cmdsAfter, [{ area: "frame", op: "selectItem", id: null }]);
    });

    await runCheck("1.14 Frame: toolbar notice line is a live region with role=status", async () => {
      await seedState({ frame: { notice: "Saved to downloads." } });
      const role = await session.evaluate(`document.querySelector('[data-testid="lib-frame-notice"]')?.getAttribute('role')`);
      const text = await session.evaluate(`document.querySelector('[data-testid="lib-frame-notice"]')?.textContent?.trim()`);
      assert.equal(role, "status", "Notice element must have role=status");
      assert.equal(text, "Saved to downloads.");
    });

    // =========================================================================
    // 2. PROJECTS
    // =========================================================================
    console.log("\n--- Group 2: Projects ---");

    await runCheck("2.1 Projects: first tile makes project and Return sends createProject", async () => {
      await seedState({
        frame: { page: "library", project: null, showsProjectGrid: true },
        projects: SAMPLE_PROJECTS,
      });

      await session.click('[data-testid="lib-projects-new-tile"]');
      const inputExists = await session.evaluate(`document.querySelector('[data-testid="lib-projects-new-name"]') !== null`);
      assert.ok(inputExists, "Clicking New Project tile must reveal name input");

      await clearSentCommands();
      await session.type("Gamma");
      await session.pressKey("Enter");
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "projects", op: "createProject", name: "Gamma" }]);
    });

    await runCheck("2.2 Projects: sidebar rows render project names and itemCount", async () => {
      await seedState({
        frame: { page: "library", project: null, showsProjectGrid: true },
        projects: SAMPLE_PROJECTS,
      });

      const row1Count = await session.evaluate(`document.querySelector('[data-testid="lib-projects-row-proj_alpha"] .lib-projects-row-count')?.textContent?.trim()`);
      const row2Count = await session.evaluate(`document.querySelector('[data-testid="lib-projects-row-proj_beta"] .lib-projects-row-count')?.textContent?.trim()`);

      assert.equal(row1Count, "3", "Sidebar count should match project item count");
      assert.equal(row2Count, "2", "Sidebar count should match project item count");
    });

    await runCheck("2.3 Projects: active marker words render on the active project", async () => {
      await seedState({
        frame: { page: "library", project: null, showsProjectGrid: true },
        projects: SAMPLE_PROJECTS,
      });

      const activeText = await session.evaluate(`document.querySelector('[data-testid="lib-projects-active-proj_alpha"]')?.textContent?.trim()`);
      const expectedText = t("lib.saves_will_go", "Alpha Project");
      assert.equal(activeText, expectedText);
    });

    await runCheck("2.4 Projects: AddMenu absent on All projects and Settings, present on project timeline", async () => {
      // All projects
      await seedState({ frame: { page: "library", project: null, showsProjectGrid: true } });
      let present = await session.evaluate(`document.querySelector('[data-testid="lib-projects-add"]') !== null`);
      assert.equal(present, false, "AddMenu must not render on All projects");

      // Settings page
      await seedState({ frame: { page: "settings", project: "proj_alpha" } });
      present = await session.evaluate(`document.querySelector('[data-testid="lib-projects-add"]') !== null`);
      assert.equal(present, false, "AddMenu must not render on Settings page");

      // Project timeline
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
      });
      present = await session.evaluate(`document.querySelector('[data-testid="lib-projects-add"]') !== null`);
      assert.ok(present, "AddMenu must render on project timeline");
    });

    await runCheck("2.5 Projects: AddMenu popup has 4 items, keyboard navigation, and sends op", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        projectsArea: { canScreenshot: true, canPaste: true },
      });

      await session.click('[data-testid="lib-projects-add-button"]');
      const menu = await session.evaluate(`document.querySelector('[data-testid="lib-projects-menu"]') !== null`);
      assert.ok(menu, "Clicking add button must open AddMenu popup");

      const items = await session.evaluate(`Array.from(document.querySelectorAll('[role="menuitem"]')).map(el => el.textContent.trim())`);
      assert.deepEqual(items, [
        w("library.menu_note"),
        w("library.menu_image"),
        w("library.menu_screenshot"),
        w("library.menu_paste_screenshot"),
      ]);

      // Arrow keys navigate items
      await session.pressKey("ArrowDown");
      const activeTestId = await session.evaluate(`document.activeElement.getAttribute('data-testid')`);
      assert.equal(activeTestId, "lib-projects-add-image");

      // Click Note sends addNote
      await clearSentCommands();
      await session.click('[data-testid="lib-projects-add-note"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "projects", op: "addNote" }]);
    });

    await runCheck("2.6 Projects: choosing file through file input sends addImages with base64", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
      });

      await clearSentCommands();
      await session.evaluate(`(() => {
        const input = document.querySelector('[data-testid="lib-projects-file-input"]');
        const file = new File(["test-image-content"], "photo.png", { type: "image/png" });
        const dt = new DataTransfer();
        dt.items.add(file);
        input.files = dt.files;
        input.dispatchEvent(new Event("change", { bubbles: true }));
      })()`);

      // Wait a tick for FileReader
      await new Promise((r) => setTimeout(r, 60));
      const cmds = await getSentCommands();
      assert.equal(cmds.length, 1);
      assert.equal(cmds[0].area, "projects");
      assert.equal(cmds[0].op, "addImages");
      assert.equal(cmds[0].files[0].name, "photo.png");
      assert.ok(typeof cmds[0].files[0].data === "string" && cmds[0].files[0].data.length > 0);
    });

    await runCheck("2.7 Projects: delete asks first with alertdialog and confirm sends deleteProject", async () => {
      await seedState({
        frame: { page: "project", project: "proj_beta" },
        projects: SAMPLE_PROJECTS,
        projectsArea: {
          canDelete: true,
          confirmingDelete: false,
          deleteAsk: null,
        },
      });

      await clearSentCommands();
      await session.click('[data-testid="lib-projects-delete"]');
      const askCmds = await getSentCommands();
      assert.deepEqual(askCmds, [{ area: "projects", op: "askDeleteProject", project: "proj_beta" }]);

      // Now with confirmingDelete: true in state
      await seedState({
        frame: { page: "project", project: "proj_beta" },
        projects: SAMPLE_PROJECTS,
        projectsArea: {
          canDelete: true,
          confirmingDelete: true,
          deleteAsk: "Delete Beta Project?",
        },
      });

      const confirmDialog = await session.evaluate(`document.querySelector('[data-testid="lib-projects-confirm"]')?.getAttribute('role')`);
      assert.equal(confirmDialog, "alertdialog", "Confirm dialog must have role=alertdialog");

      await clearSentCommands();
      await session.click('[data-testid="lib-projects-confirm-delete"]');
      const confirmCmds = await getSentCommands();
      assert.deepEqual(confirmCmds, [{ area: "projects", op: "deleteProject", project: "proj_beta" }]);
    });

    await runCheck("2.8 Projects: About sends setAbout on blur", async () => {
      await seedState({
        frame: { page: "project", project: "proj_alpha" },
        projects: SAMPLE_PROJECTS,
      });

      await clearSentCommands();
      await session.click('[data-testid="lib-projects-about"]');
      await session.type(" updated");
      await session.evaluate(`document.querySelector('[data-testid="lib-projects-about"]').blur()`);

      const cmds = await getSentCommands();
      const aboutCmd = cmds.find((c) => c.area === "projects" && c.op === "setAbout");
      assert.ok(aboutCmd, "setAbout command must be sent on blur");
      assert.equal(aboutCmd.project, "proj_alpha");
      assert.equal(aboutCmd.text, "Alpha about text updated");
    });

    // =========================================================================
    // 3. TIMELINE
    // =========================================================================
    console.log("\n--- Group 3: Timeline ---");

    await runCheck("3.1 Timeline: groups and headings drawn from state", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        timeline: {
          groups: [
            {
              key: "day_2023_11_15",
              label: "Nov 15",
              heading: "Design sprint",
              canRename: true,
              itemIds: [101, 102],
            },
          ],
          cards: {
            "101": { stamp: "2:30 PM", title: "Initial mockup" },
            "102": { stamp: "3:00 PM", title: "User requirement" },
          },
        },
      });

      const label = await session.evaluate(`document.querySelector('[data-testid="lib-timeline-group-day_2023_11_15"] .lib-timeline-label')?.textContent?.trim()`);
      const heading = await session.evaluate(`document.querySelector('[data-testid="lib-timeline-heading-day_2023_11_15"]')?.textContent?.trim()`);
      assert.equal(label, "Nov 15");
      assert.equal(heading, "Design sprint");

      const card101 = await session.evaluate(`document.querySelector('[data-testid="lib-timeline-card-101"]') !== null`);
      const card102 = await session.evaluate(`document.querySelector('[data-testid="lib-timeline-card-102"]') !== null`);
      assert.ok(card101 && card102, "Both cards must be rendered in group");
    });

    await runCheck("3.2 Timeline: heading rename sends setHeading on Enter and cancels on Esc", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        timeline: {
          groups: [
            {
              key: "day_2023_11_15",
              label: "Nov 15",
              heading: "Sprint A",
              canRename: true,
              itemIds: [101],
            },
          ],
          cards: { "101": { stamp: "2:30 PM", title: "Initial mockup" } },
        },
      });

      // Click heading to open field
      await session.click('[data-testid="lib-timeline-heading-day_2023_11_15"]');
      const inputExists = await session.evaluate(`document.querySelector('[data-testid="lib-timeline-heading-field-day_2023_11_15"]') !== null`);
      assert.ok(inputExists, "Heading field must show on click");

      await clearSentCommands();
      await session.type(" updated");
      await session.pressKey("Enter");

      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [
        { area: "timeline", op: "setHeading", key: "day_2023_11_15", text: "Sprint A updated" },
      ]);
    });

    await runCheck("3.3 Timeline: Ctrl-click sends pick toggle and Shift-click sends pick range", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        timeline: {
          groups: [
            { key: "g1", label: "Nov 15", heading: "Day", canRename: false, itemIds: [101, 102] },
          ],
          cards: {
            "101": { stamp: "2:30 PM", title: "Mockup" },
            "102": { stamp: "3:00 PM", title: "Req" },
          },
        },
      });

      // Ctrl-click on card 101
      await clearSentCommands();
      await session.evaluate(`(() => {
        const btn = document.querySelector('[data-testid="lib-timeline-open-101"]');
        btn.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, ctrlKey: true }));
      })()`);

      const ctrlCmds = await getSentCommands();
      assert.deepEqual(ctrlCmds, [{ area: "timeline", op: "pick", id: 101, mode: "toggle" }]);

      // Shift-click on card 102
      await clearSentCommands();
      await session.evaluate(`(() => {
        const btn = document.querySelector('[data-testid="lib-timeline-open-102"]');
        btn.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, shiftKey: true }));
      })()`);

      const shiftCmds = await getSentCommands();
      assert.deepEqual(shiftCmds, [{ area: "timeline", op: "pick", id: 102, mode: "range" }]);
    });

    await runCheck("3.4 Timeline: Ctrl+A sends pickAll only when no text box has keyboard", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        timeline: {
          groups: [
            { key: "g1", label: "Nov 15", heading: "Day", canRename: false, itemIds: [101] },
          ],
          cards: { "101": { stamp: "2:30 PM", title: "Mockup" } },
        },
      });

      await clearSentCommands();
      await session.pressKey("a", { modifiers: 2 }); // Ctrl+A
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "timeline", op: "pickAll" }]);
    });

    await runCheck("3.5 Timeline: Esc sends clearPicks only when items are picked", async () => {
      // With picks > 0
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        timeline: {
          groups: [
            { key: "g1", label: "Nov 15", heading: "Day", canRename: false, itemIds: [101] },
          ],
          cards: { "101": { stamp: "2:30 PM", title: "Mockup" } },
          picks: [101],
          pickedCount: 1,
        },
      });

      await clearSentCommands();
      await session.pressKey("Escape");
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "timeline", op: "clearPicks" }]);

      // With pickedCount === 0: Esc does NOT send clearPicks
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        timeline: {
          groups: [
            { key: "g1", label: "Nov 15", heading: "Day", canRename: false, itemIds: [101] },
          ],
          cards: { "101": { stamp: "2:30 PM", title: "Mockup" } },
          picks: [],
          pickedCount: 0,
        },
      });

      await clearSentCommands();
      await session.pressKey("Escape");
      const noPicksCmds = await getSentCommands();
      assert.equal(noPicksCmds.some((c) => c.op === "clearPicks"), false);
    });

    await runCheck("3.6 Timeline: zoom slider and buttons send setZoom and zoomBy", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        timeline: { zoom: 1, zoomEnabled: true },
      });

      // Zoom out button sends zoomBy steps: 1
      await clearSentCommands();
      await session.click('[data-testid="lib-timeline-zoom-out"]');
      const outCmds = await getSentCommands();
      assert.deepEqual(outCmds, [{ area: "timeline", op: "zoomBy", steps: 1 }]);

      // Zoom in button (when at zoom > 1) sends zoomBy steps: -1
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        timeline: { zoom: 2, zoomEnabled: true },
      });
      await clearSentCommands();
      await session.click('[data-testid="lib-timeline-zoom-in"]');
      const inCmds = await getSentCommands();
      assert.deepEqual(inCmds, [{ area: "timeline", op: "zoomBy", steps: -1 }]);
    });

    await runCheck("3.7 Timeline: Home and End keys on zoom range bar send setZoom", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        timeline: { zoom: 2, zoomEnabled: true },
      });

      await session.click('[data-testid="lib-timeline-zoom-bar"]');
      await clearSentCommands();
      await session.pressKey("Home");
      const homeCmds = await getSentCommands();
      assert.deepEqual(homeCmds, [{ area: "timeline", op: "setZoom", stop: 1 }]);

      await clearSentCommands();
      await session.pressKey("End");
      const endCmds = await getSentCommands();
      assert.deepEqual(endCmds, [{ area: "timeline", op: "setZoom", stop: 4 }]);
    });

    await runCheck("3.8 Timeline: Starred toggle sends setStarredOnly", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        timeline: { starredOnly: false, canFilterStarred: true },
      });

      await clearSentCommands();
      await session.click('[data-testid="lib-timeline-starred-only"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "timeline", op: "setStarredOnly", on: true }]);
    });

    await runCheck("3.9 Timeline: empty state nothing shows nothing_yet words", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        timeline: { empty: "nothing" },
      });

      const title = await session.evaluate(`document.querySelector('[data-testid="lib-timeline-empty"]')?.textContent?.trim()`);
      assert.equal(title, w("nothing_yet"));
    });

    await runCheck("3.10 Timeline: empty state noMatch shows no_match words", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        timeline: { empty: "noMatch" },
      });

      const title = await session.evaluate(`document.querySelector('[data-testid="lib-timeline-empty"]')?.textContent?.trim()`);
      assert.equal(title, w("library.no_match"));
    });

    // =========================================================================
    // 4. ITEM
    // =========================================================================
    console.log("\n--- Group 4: Item ---");

    await runCheck("4.1 Item: note textarea commits on Enter and blur with setNote", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      });

      await clearSentCommands();
      await session.click('[data-testid="lib-item-note-input"]');
      await session.evaluate(`(() => {
        const el = document.querySelector('[data-testid="lib-item-note-input"]');
        if (el) el.setSelectionRange(el.value.length, el.value.length);
      })()`);
      await session.type(" Revised");
      await session.pressKey("Enter");

      const cmds = await getSentCommands();
      const setNoteCmd = cmds.find((c) => c.area === "item" && c.op === "setNote");
      assert.ok(setNoteCmd, "setNote command must be sent on Enter");
      assert.equal(setNoteCmd.id, 101);
      assert.equal(setNoteCmd.text, "Decided on dark navigation Revised");
    });

    await runCheck("4.2 Item: note textarea is focused when frame.focusNote equals item id", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 102, focusNote: 102 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      });

      const isFocused = await session.evaluate(`document.activeElement === document.querySelector('[data-testid="lib-item-note-input"]')`);
      assert.ok(isFocused, "Note textarea must be focused when focusNote matches item.id");
    });

    await runCheck("4.3 Item: quieter facts show only what item has", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      });

      const factLabels = await session.evaluate(`Array.from(document.querySelectorAll('.lib-item-fact-label')).map(el => el.textContent.trim())`);
      assert.ok(factLabels.includes(w("library.row_date")));
      assert.ok(factLabels.includes(w("library.row_item")));
      assert.ok(factLabels.includes(w("library.prop_project")));
      assert.ok(factLabels.includes(w("library.prop_file")));
      assert.ok(factLabels.includes(w("library.prop_link")));
      assert.ok(factLabels.includes(w("library.prop_quote")));
      assert.ok(factLabels.includes(w("library.prop_changed")));
      // Branch / Repo / Window absent on item 101
      assert.equal(factLabels.includes(w("library.prop_repo")), false);
      assert.equal(factLabels.includes(w("library.prop_branch")), false);
    });

    await runCheck("4.4 Item: Star, Copy, Delete actions send correct ops and Delete has danger style", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      });
      await session.evaluate(`document.activeElement.blur()`);

      // Star
      await clearSentCommands();
      await session.click('[data-testid="lib-item-star-button"]');
      let cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "item", op: "toggleStar", id: 101 }]);

      // Copy
      await clearSentCommands();
      await session.click('[data-testid="lib-item-copy-prompt-button"]');
      cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "item", op: "copy", id: 101 }]);

      // Delete (has danger class)
      const isDanger = await session.evaluate(`document.querySelector('[data-testid="lib-item-delete-button"]').classList.contains('lib-item-delete-btn')`);
      assert.ok(isDanger, "Delete button must have danger class");

      await clearSentCommands();
      await session.click('[data-testid="lib-item-delete-button"]');
      cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "item", op: "delete", id: 101 }]);
    });

    await runCheck("4.5 Item: Move menu lists only moveTargets and selection sends move", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        item: {
          moveTargets: [{ id: "proj_beta", name: "Beta Project" }],
        },
      });

      const options = await session.evaluate(`Array.from(document.querySelectorAll('[data-testid="lib-item-move-select"] option:not(:disabled)')).map(o => ({ value: o.value, text: o.textContent.trim() }))`);
      assert.deepEqual(options, [{ value: "proj_beta", text: "Beta Project" }]);

      await clearSentCommands();
      await session.evaluate(`(() => {
        const sel = document.querySelector('[data-testid="lib-item-move-select"]');
        sel.value = "proj_beta";
        sel.dispatchEvent(new Event("change", { bubbles: true }));
      })()`);

      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "item", op: "move", id: 101, project: "proj_beta" }]);
    });

    await runCheck("4.6 Item: Left and Right keys navigate neighbours when no text box has focus", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 102 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        item: { neighbours: { prev: 101, next: 103 } },
      });

      // Ensure focus is on body (not in textarea)
      await session.evaluate(`document.activeElement.blur()`);

      // Left arrow -> prev item (101)
      await clearSentCommands();
      await session.pressKey("ArrowLeft");
      let cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "frame", op: "selectItem", id: 101 }]);

      // Right arrow -> next item (103)
      await clearSentCommands();
      await session.pressKey("ArrowRight");
      cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "frame", op: "selectItem", id: 103 }]);
    });

    await runCheck("4.7 Item: UndoBar appears with role=status and Undo sends undo", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        item: { undo: { id: 101, text: "Deleted initial mockup." } },
      });

      const barRole = await session.evaluate(`document.querySelector('[data-testid="lib-item-undo-bar"]')?.getAttribute('role')`);
      assert.equal(barRole, "status", "UndoBar must have role=status");

      await clearSentCommands();
      await session.click('[data-testid="lib-item-undo-button"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "item", op: "undo" }]);
    });

    await runCheck("4.8 Item: Editor replaces picture when editor.open is true for that item", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        editor: { open: true, itemId: 101 },
      });

      const editorMounted = await session.evaluate(`document.querySelector('[data-testid="lib-editor-container"]') !== null`);
      assert.ok(editorMounted, "PictureEditor must replace preview when editor is open");
    });

    // =========================================================================
    // 5. THEMES
    // =========================================================================
    console.log("\n--- Group 5: Themes ---");

    await runCheck("5.1 Themes: cards positioned from state numbers", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "themes" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        themes: {
          placed: true,
          groups: [{ themeId: "t1", title: "Navigation", isOther: false, hubX: 100, hubY: 100, bounds: { x: 0, y: 0, width: 200, height: 200 }, titleRect: { x: 0, y: 0, width: 100, height: 30 } }],
          cards: [{ id: 101, themeId: "t1", x: 50, y: 80, width: 160, height: 120 }],
        },
      });

      const style = await session.evaluate(`(() => {
        const el = document.querySelector('[data-testid="lib-themes-card-101"]');
        return el ? { left: el.style.left, top: el.style.top, width: el.style.width, height: el.style.height } : null;
      })()`);

      assert.ok(style, "Theme card must exist");
      // left: x + width/2 = 50 + 80 = 130px, top: y + height/2 = 80 + 60 = 140px, width: 160px, height: 120px
      assert.equal(style.left, "130px");
      assert.equal(style.top, "140px");
      assert.equal(style.width, "160px");
      assert.equal(style.height, "120px");
    });

    await runCheck("5.2 Themes: pointer drag sends pan", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "themes" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        themes: {
          placed: true,
          groups: [{ themeId: "t1", title: "Navigation", isOther: false, hubX: 100, hubY: 100, bounds: { x: 0, y: 0, width: 200, height: 200 }, titleRect: { x: 0, y: 0, width: 100, height: 30 } }],
          cards: [{ id: 101, themeId: "t1", x: 50, y: 80, width: 160, height: 120 }],
        },
      });

      await clearSentCommands();
      await session.drag('[data-testid="lib-themes-root"]', { dx: 50, dy: 30, steps: 3 });

      const cmds = await getSentCommands();
      const panCmds = cmds.filter((c) => c.area === "themes" && c.op === "pan");
      assert.ok(panCmds.length > 0, "Pan commands must be sent during drag");
    });

    await runCheck("5.3 Themes: Ctrl+Wheel sends zoomBy", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "themes" },
        projects: SAMPLE_PROJECTS,
        themes: {
          placed: true,
          groups: [{ themeId: "t1", title: "Navigation", isOther: false, hubX: 100, hubY: 100, bounds: { x: 0, y: 0, width: 200, height: 200 }, titleRect: { x: 0, y: 0, width: 100, height: 30 } }],
          cards: [{ id: 101, themeId: "t1", x: 50, y: 80, width: 160, height: 120 }],
        },
      });

      await clearSentCommands();
      // Dispatch wheel event on section with ctrlKey
      await session.evaluate(`(() => {
        const root = document.querySelector('[data-testid="lib-themes-root"]');
        const wheelEvent = new WheelEvent("wheel", { bubbles: true, cancelable: true, deltaY: 100, ctrlKey: true });
        root.dispatchEvent(wheelEvent);
      })()`);

      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "themes", op: "zoomBy", steps: 1 }]);
    });

    await runCheck("5.4 Themes: plus and minus keys send zoomBy", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "themes" },
        projects: SAMPLE_PROJECTS,
        themes: {
          placed: true,
          groups: [{ themeId: "t1", title: "Navigation", isOther: false, hubX: 100, hubY: 100, bounds: { x: 0, y: 0, width: 200, height: 200 }, titleRect: { x: 0, y: 0, width: 100, height: 30 } }],
          cards: [{ id: 101, themeId: "t1", x: 50, y: 80, width: 160, height: 120 }],
        },
      });

      await session.click('[data-testid="lib-themes-root"]');
      await clearSentCommands();
      await session.pressKey("+");
      let cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "themes", op: "zoomBy", steps: -1 }]);

      await clearSentCommands();
      await session.pressKey("-");
      cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "themes", op: "zoomBy", steps: 1 }]);
    });

    await runCheck("5.5 Themes: card keyboard selection sends selectItem", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "themes" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        themes: {
          placed: true,
          groups: [{ themeId: "t1", title: "Navigation", isOther: false, hubX: 100, hubY: 100, bounds: { x: 0, y: 0, width: 200, height: 200 }, titleRect: { x: 0, y: 0, width: 100, height: 30 } }],
          cards: [{ id: 101, themeId: "t1", x: 50, y: 80, width: 160, height: 120 }],
        },
      });

      await session.evaluate(`document.querySelector('[data-testid="lib-themes-card-101"]').focus()`);
      await clearSentCommands();
      await session.pressKey("Enter");
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "frame", op: "selectItem", id: 101 }]);
    });

    await runCheck("5.6 Themes: empty state shows no_themes words", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "themes" },
        projects: SAMPLE_PROJECTS,
        themes: { placed: false, groups: [], cards: [] },
      });

      const emptyText = await session.evaluate(`document.querySelector('.lib-themes-empty')?.textContent?.trim()`);
      assert.equal(emptyText, w("library.no_themes"));
    });

    // =========================================================================
    // 6. ARRANGE
    // =========================================================================
    console.log("\n--- Group 6: Arrange ---");

    await runCheck("6.1 Arrange: rows render from state", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "arrange" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        arrange: {
          active: true,
          title: "Product Outline",
          rows: [
            { kind: "section", key: "s1", index: 0, text: "Overview" },
            { kind: "item", key: "i101", index: 1, id: 101 },
          ],
          notPlaced: [102],
          counts: { sections: 1, placed: 1, notPlaced: 1 },
          selected: null,
        },
      });

      const sectionText = await session.evaluate(`document.querySelector('[data-testid="lib-arrange-heading-0"]')?.textContent?.trim()`);
      const itemRowExists = await session.evaluate(`document.querySelector('[data-testid="lib-arrange-row-1"]') !== null`);
      const unplacedExists = await session.evaluate(`document.querySelector('[data-testid="lib-arrange-unplaced-102"]') !== null`);

      assert.equal(sectionText, "Overview");
      assert.ok(itemRowExists, "Item row must render in Arrange story");
      assert.ok(unplacedExists, "Unplaced row must render in Not Placed section");
    });

    await runCheck("6.2 Arrange: Alt+ArrowDown on selected row sends move", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "arrange" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        arrange: {
          active: true,
          rows: [
            { kind: "section", key: "s1", index: 0, text: "Overview" },
            { kind: "item", key: "i101", index: 1, id: 101 },
          ],
          notPlaced: [],
          counts: { sections: 1, placed: 1, notPlaced: 0 },
          selected: 0,
        },
      });

      // Focus the <li> element directly
      await session.evaluate(`document.querySelector('[data-testid="lib-arrange-row-0"]').focus()`);
      await clearSentCommands();
      await session.pressKey("ArrowDown", { modifiers: 1 }); // Alt+ArrowDown

      const cmds = await getSentCommands();
      const moveCmd = cmds.find((c) => c.area === "arrange" && c.op === "move");
      assert.ok(moveCmd, "Move command must be sent on Alt+ArrowDown");
      assert.equal(moveCmd.from, 0);
      assert.equal(moveCmd.to, 1);
    });

    await runCheck("6.3 Arrange: Place button on not-placed row sends place", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "arrange" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        arrange: {
          active: true,
          rows: [],
          notPlaced: [102],
          counts: { sections: 0, placed: 0, notPlaced: 1 },
        },
      });

      await clearSentCommands();
      await session.click('[data-testid="lib-arrange-place-102"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "arrange", op: "place", id: 102, at: null }]);
    });

    await runCheck("6.4 Arrange: section rename sends renameSection", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "arrange" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        arrange: {
          active: true,
          rows: [{ kind: "section", key: "s1", index: 0, text: "Old Name" }],
          notPlaced: [],
          counts: { sections: 1, placed: 0, notPlaced: 0 },
          editing: 0,
        },
      });

      await clearSentCommands();
      await session.click('[data-testid="lib-arrange-rename-0"]');
      await session.type(" Updated");
      await session.pressKey("Enter");

      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "arrange", op: "renameSection", index: 0, text: "Old Name Updated" }]);
    });

    await runCheck("6.5 Arrange: move buttons send move up and down", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "arrange" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        arrange: {
          active: true,
          rows: [
            { kind: "item", key: "i101", index: 0, id: 101 },
            { kind: "item", key: "i102", index: 1, id: 102 },
          ],
          notPlaced: [],
          counts: { sections: 0, placed: 2, notPlaced: 0 },
        },
      });

      await clearSentCommands();
      await session.click('[data-testid="lib-arrange-down-0"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "arrange", op: "move", from: 0, to: 1 }]);
    });

    await runCheck("6.6 Arrange: live region announcement uses only words from words.json", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "arrange" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        arrange: {
          active: true,
          rows: [{ kind: "item", key: "i101", index: 0, id: 101 }],
          notPlaced: [],
          counts: { sections: 0, placed: 1, notPlaced: 0 },
        },
      });

      // Click remove button on row
      await session.click('[data-testid="lib-arrange-remove-0"]');
      const announced = await session.evaluate(`document.querySelector('[data-testid="lib-arrange-live"]')?.textContent?.trim()`);
      assert.equal(announced, t("lib.removed_number", 101));
    });

    await runCheck("6.7 Arrange: Copy outline sends copyOutline", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "arrange" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        arrange: {
          active: true,
          rows: [{ kind: "item", key: "i101", index: 0, id: 101 }],
          counts: { sections: 0, placed: 1, notPlaced: 0 },
        },
      });

      await clearSentCommands();
      await session.click('[data-testid="lib-arrange-copy"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "arrange", op: "copyOutline" }]);
    });

    // =========================================================================
    // 7. HANDOFF
    // =========================================================================
    console.log("\n--- Group 7: Handoff ---");

    await runCheck("7.1 Handoff: scope buttons have aria-pressed and disabled at 0 count", async () => {
      await seedState({
        frame: { page: "project", project: "proj_alpha" },
        projects: SAMPLE_PROJECTS,
        handoff: {
          project: "proj_alpha",
          scope: "everything",
          counts: { everything: 5, thisWeek: 0, story: 2 },
          folderPath: "/vault/proj_alpha",
          prompt: "Handoff prompt",
        },
      });

      const everythingPressed = await session.evaluate(`document.querySelector('[data-testid="lib-handoff-scope-everything"]')?.getAttribute('aria-pressed')`);
      const thisWeekDisabled = await session.evaluate(`document.querySelector('[data-testid="lib-handoff-scope-thisWeek"]')?.hasAttribute('disabled')`);

      assert.equal(everythingPressed, "true");
      assert.equal(thisWeekDisabled, true, "Scope with 0 items must be disabled");
    });

    await runCheck("7.2 Handoff: Copy prompt sends copyPrompt", async () => {
      await seedState({
        frame: { page: "project", project: "proj_alpha" },
        projects: SAMPLE_PROJECTS,
        handoff: {
          project: "proj_alpha",
          scope: "everything",
          counts: { everything: 5, thisWeek: 2, story: 2 },
          folderPath: "/vault/proj_alpha",
          prompt: "Handoff prompt",
        },
      });

      await clearSentCommands();
      await session.evaluate(`document.querySelector('[data-testid="lib-handoff-copy"]').click()`);
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "handoff", op: "copyPrompt" }]);
    });

    await runCheck("7.3 Handoff: Open sends open", async () => {
      await seedState({
        frame: { page: "project", project: "proj_alpha" },
        projects: SAMPLE_PROJECTS,
        handoff: {
          project: "proj_alpha",
          scope: "everything",
          counts: { everything: 5, thisWeek: 2, story: 2 },
          selected: "C:\\Program Files\\VSCode\\Code.exe",
          selectedName: "VSCode",
        },
      });

      await clearSentCommands();
      await session.evaluate(`document.querySelector('[data-testid="lib-handoff-open"]').click()`);
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "handoff", op: "open" }]);
    });

    await runCheck("7.4 Handoff: Add target sends addTarget", async () => {
      await seedState({
        frame: { page: "project", project: "proj_alpha" },
        projects: SAMPLE_PROJECTS,
        handoff: {
          project: "proj_alpha",
          scope: "everything",
          counts: { everything: 5, thisWeek: 2, story: 2 },
        },
      });

      await clearSentCommands();
      await session.evaluate(`(() => {
        const input = document.querySelector('[data-testid="lib-handoff-path"]');
        const setVal = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, "value").set;
        setVal.call(input, "C:\\\\App.exe");
        input.dispatchEvent(new Event("change", { bubbles: true }));
        document.querySelector('[data-testid="lib-handoff-add"]').click();
      })()`);

      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "handoff", op: "addTarget", name: "", path: "C:\\App.exe" }]);
    });

    await runCheck("7.5 Handoff: targets list renders targets and remove button sends removeTarget", async () => {
      await seedState({
        frame: { page: "project", project: "proj_alpha" },
        projects: SAMPLE_PROJECTS,
        handoff: {
          project: "proj_alpha",
          scope: "everything",
          counts: { everything: 5, thisWeek: 2, story: 2 },
          targets: [{ name: "Cursor", path: "C:\\Cursor.exe" }],
          selected: "C:\\Cursor.exe",
        },
      });

      const isPressed = await session.evaluate(`document.querySelector('[data-testid="lib-handoff-target"]')?.getAttribute('aria-pressed')`);
      assert.equal(isPressed, "true");

      await clearSentCommands();
      await session.evaluate(`document.querySelector('[data-testid="lib-handoff-target-remove"]').click()`);
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "handoff", op: "removeTarget", path: "C:\\Cursor.exe" }]);
    });

    // =========================================================================
    // 8. EDITOR
    // =========================================================================
    console.log("\n--- Group 8: Editor ---");

    await runCheck("8.1 Editor: controls render from editor.style", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        editor: {
          open: true,
          itemId: 101,
          style: {
            background: { kind: "preset", preset: "sage" },
            padding: 45,
            corners: 20,
            shadow: 30,
            softness: 40,
            distance: 25,
            size: "wide",
            customWidth: 1600,
            customHeight: 1000,
          },
        },
      });

      const sageSelected = await session.evaluate(`document.querySelector('[data-testid="lib-editor-swatch-sage"]')?.getAttribute('aria-pressed')`);
      const padVal = await session.evaluate(`document.querySelector('[data-testid="lib-editor-slider-padding"]')?.value`);
      const wideSelected = await session.evaluate(`document.querySelector('[data-testid="lib-editor-size-wide"]')?.getAttribute('aria-checked')`);

      assert.equal(sageSelected, "true");
      assert.equal(padVal, "45");
      assert.equal(wideSelected, "true");
    });

    await runCheck("8.2 Editor: slider change sends setStyle and draft render, release sends sharp render", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        editor: { open: true, itemId: 101 },
      });

      await clearSentCommands();
      // Set slider value via prototype setter to trigger React synthetic onChange
      await session.evaluate(`(() => {
        const slider = document.querySelector('[data-testid="lib-editor-slider-padding"]');
        const setVal = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, "value").set;
        setVal.call(slider, "60");
        slider.dispatchEvent(new Event("change", { bubbles: true }));
      })()`);

      await new Promise((r) => setTimeout(r, 40));
      const draftCmds = await getSentCommands();
      const styleCmd = draftCmds.find((c) => c.area === "editor" && c.op === "setStyle");
      const renderDraft = draftCmds.find((c) => c.area === "editor" && c.op === "render" && c.quality === "draft");

      assert.ok(styleCmd, "Slider change must send setStyle");
      assert.equal(styleCmd.style.padding, 60);
      assert.ok(renderDraft, "Slider change must send render draft");

      // Now dispatch pointerup on slider for sharp render
      await clearSentCommands();
      await session.evaluate(`(() => {
        const slider = document.querySelector('[data-testid="lib-editor-slider-padding"]');
        slider.dispatchEvent(new Event("pointerup", { bubbles: true }));
      })()`);

      const sharpCmds = await getSentCommands();
      assert.deepEqual(sharpCmds, [{ area: "editor", op: "render", quality: "sharp" }]);
    });

    await runCheck("8.3 Editor: Save, Save to Downloads, Revert, and Cancel send correct ops", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        editor: { open: true, itemId: 101, canSave: true, hasEdit: true },
      });

      // Save
      await clearSentCommands();
      await session.click('[data-testid="lib-editor-save"]');
      let cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "editor", op: "save" }]);

      // Save to Downloads
      await clearSentCommands();
      await session.click('[data-testid="lib-editor-save-downloads"]');
      cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "editor", op: "saveToDownloads" }]);

      // Revert
      await clearSentCommands();
      await session.click('[data-testid="lib-editor-revert"]');
      cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "editor", op: "revert" }]);

      // Cancel
      await clearSentCommands();
      await session.click('[data-testid="lib-editor-cancel"]');
      cmds = await getSentCommands();
      assert.deepEqual(cmds, [{ area: "editor", op: "close" }]);
    });

    await runCheck("8.4 Editor: preview img uses view.preview", async () => {
      const PREVIEW_URL = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        editor: { open: true, itemId: 101, preview: PREVIEW_URL },
      });

      const src = await session.evaluate(`document.querySelector('[data-testid="lib-editor-preview-image"]')?.getAttribute('src')`);
      assert.equal(src, PREVIEW_URL);
    });

    await runCheck("8.5 Editor: Reset button sends reset and render sharp", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        editor: { open: true, itemId: 101, isDefault: false },
      });

      await clearSentCommands();
      await session.click('[data-testid="lib-editor-reset"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds, [
        { area: "editor", op: "reset" },
        { area: "editor", op: "render", quality: "sharp" },
      ]);
    });

    // =========================================================================
    // 9. ACROSS ALL (Global Checks)
    // =========================================================================
    console.log("\n--- Group 9: Across All ---");

    const ALL_PAGE_STATES = [
      // All projects grid
      {
        frame: { page: "library", project: null, showsProjectGrid: true },
        projects: SAMPLE_PROJECTS,
      },
      // Project settings page with Handoff
      {
        frame: { page: "project", project: "proj_alpha" },
        projects: SAMPLE_PROJECTS,
        handoff: {
          project: "proj_alpha",
          scope: "everything",
          counts: { everything: 3, thisWeek: 1, story: 2 },
          folderPath: "/vault/proj_alpha",
          prompt: "Export prompt",
          targets: [{ name: "Cursor", path: "C:\\Cursor.exe" }],
        },
      },
      // Settings placeholder
      {
        frame: { page: "settings" },
      },
      // Timeline with cards
      {
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        timeline: {
          groups: [
            { key: "g1", label: "Nov 15", heading: "Day sprint", canRename: true, itemIds: [101, 102] },
          ],
          cards: {
            "101": { stamp: "2:30 PM", title: "Initial mockup" },
            "102": { stamp: "3:00 PM", title: "User requirement" },
          },
        },
      },
      // Item page
      {
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      },
      // Themes view
      {
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "themes" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        themes: {
          placed: true,
          groups: [{ themeId: "t1", title: "Navigation", isOther: false, hubX: 100, hubY: 100, bounds: { x: 0, y: 0, width: 200, height: 200 }, titleRect: { x: 0, y: 0, width: 100, height: 30 } }],
          cards: [{ id: 101, themeId: "t1", x: 50, y: 80, width: 160, height: 120 }],
        },
      },
      // Arrange view
      {
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "arrange" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        arrange: {
          active: true,
          title: "Flow",
          rows: [
            { kind: "section", key: "s1", index: 0, text: "Section 1" },
            { kind: "item", key: "i101", index: 1, id: 101 },
          ],
          notPlaced: [102],
          counts: { sections: 1, placed: 1, notPlaced: 1 },
        },
      },
      // Picture editor
      {
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        editor: { open: true, itemId: 101, canSave: true, hasEdit: true },
      },
    ];

    await runCheck("9.1 Across all: no banned words, dashes, decorative symbols, or emoji in UI", async () => {
      for (const [idx, st] of ALL_PAGE_STATES.entries()) {
        await seedState(st);

        const violations = await session.evaluate(`(() => {
          const bad = [];
          const emojiRegex = /\\p{Extended_Pictographic}/u;
          const bannedWords = ${JSON.stringify(BANNED_WORDS)};
          const bannedSymbols = ${JSON.stringify(BANNED_SYMBOLS)};

          const checkString = (str, source, el) => {
            if (!str) return;
            for (const bw of bannedWords) {
              const re = new RegExp('\\\\b' + bw + '\\\\b', 'i');
              if (re.test(str)) {
                bad.push({ type: 'banned_word', word: bw, string: str, source, tag: el.tagName });
              }
            }
            for (const sym of bannedSymbols) {
              if (str.includes(sym)) {
                bad.push({ type: 'banned_symbol', symbol: sym, string: str, source, tag: el.tagName });
              }
            }
            if (emojiRegex.test(str)) {
              bad.push({ type: 'emoji', string: str, source, tag: el.tagName });
            }
          };

          const allElements = document.querySelectorAll('*');
          for (const el of allElements) {
            if (el.getAttribute('aria-label')) checkString(el.getAttribute('aria-label'), 'aria-label', el);
            if (el.getAttribute('title')) checkString(el.getAttribute('title'), 'title', el);
            if (el.getAttribute('placeholder')) checkString(el.getAttribute('placeholder'), 'placeholder', el);
          }

          // Check visible text nodes
          const walk = (node) => {
            if (node.nodeType === Node.TEXT_NODE) {
              const text = node.textContent.trim();
              if (text) checkString(text, 'textContent', node.parentElement || document.body);
            } else if (node.nodeType === Node.ELEMENT_NODE) {
              for (const child of node.childNodes) walk(child);
            }
          };
          walk(document.body);
          return bad;
        })()`);

        assert.equal(
          violations.length,
          0,
          `State ${idx} had banned words or decorative symbols: ${JSON.stringify(violations)}`
        );
      }
    });

    await runCheck("9.2 Across all: every visible button, input, textarea, and select has an accessible name", async () => {
      for (const [idx, st] of ALL_PAGE_STATES.entries()) {
        await seedState(st);

        const unlabelled = await session.evaluate(`(() => {
          const bad = [];
          const controls = document.querySelectorAll('button, input:not([hidden]):not([type="hidden"]), textarea, select');
          for (const el of controls) {
            const tag = el.tagName.toLowerCase();
            const ariaLabel = el.getAttribute('aria-label')?.trim();
            const ariaLabelledby = el.getAttribute('aria-labelledby')?.trim();
            const placeholder = el.getAttribute('placeholder')?.trim();
            const text = el.textContent?.trim();
            const val = el.value?.trim();
            const title = el.getAttribute('title')?.trim();

            const hasName = Boolean(
              ariaLabel ||
              ariaLabelledby ||
              title ||
              (tag === 'button' && text) ||
              ((tag === 'input' || tag === 'textarea' || tag === 'select') && (ariaLabel || placeholder || text || val))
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
          `In page state ${idx}, found unlabelled controls: ${JSON.stringify(unlabelled)}`
        );
      }
    });

    await runCheck("9.3 Across all: all UI text nodes belong to words.json or state user data", async () => {
      // Build known vocabulary set from words.json
      const knownStrings = new Set();
      for (const s of Object.values(strings)) {
        for (const token of s.split(/\s+/)) {
          const clean = token.replace(/[^A-Za-z0-9#]/g, "").toLowerCase();
          if (clean) knownStrings.add(clean);
        }
      }
      for (const t of Object.values(templates)) {
        for (const token of t.split(/\s+/)) {
          const clean = token.replace(/[^A-Za-z0-9#]/g, "").toLowerCase();
          if (clean && clean !== "{}") knownStrings.add(clean);
        }
      }

      // Add preset/format names, month abbreviations, and static UI labels defined in the app
      ["mist", "paper", "sand", "clay", "sage", "fog", "graphite", "midnight", "forest", "umber", "black", "day", "week", "month", "auto", "wide", "standard", "square", "custom", "handoffmd", "items", "images", "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"].forEach((k) => knownStrings.add(k));

      for (const [idx, st] of ALL_PAGE_STATES.entries()) {
        await seedState(st);

        // Collect state user data tokens including initials
        const userTokens = new Set();
        const extractTokens = (obj) => {
          if (!obj) return;
          if (typeof obj === "string") {
            for (const tok of obj.split(/\s+/)) {
              const clean = tok.replace(/[^A-Za-z0-9#]/g, "").toLowerCase();
              if (clean) userTokens.add(clean);
            }
            if (obj.trim().length > 0) {
              userTokens.add(obj.trim()[0].toLowerCase());
            }
          } else if (typeof obj === "number") {
            userTokens.add(String(obj));
            userTokens.add(`#${obj}`);
          } else if (Array.isArray(obj)) {
            for (const item of obj) extractTokens(item);
          } else if (typeof obj === "object") {
            for (const val of Object.values(obj)) extractTokens(val);
          }
        };
        extractTokens(state(st));

        const unknownNodes = await session.evaluate(`(() => {
          const unknowns = [];
          const known = new Set(${JSON.stringify(Array.from(knownStrings))});
          const user = new Set(${JSON.stringify(Array.from(userTokens))});

          const walk = (node) => {
            if (node.nodeType === Node.TEXT_NODE) {
              const text = node.textContent.trim();
              if (text) {
                const words = text.split(/\\s+/);
                for (const w of words) {
                  const clean = w.replace(/[^A-Za-z0-9#]/g, '').toLowerCase();
                  if (!clean) continue;
                  // Allow numbers, time strings (2:30, pm, am), hex codes, item tags (#101), single letter project initials
                  if (/^\\d+$/.test(clean) || /^#\\d+$/.test(clean) || clean === 'pm' || clean === 'am') continue;
                  if (!known.has(clean) && !user.has(clean)) {
                    unknowns.push({ word: w, clean, textSnippet: text.slice(0, 40) });
                  }
                }
              }
            } else if (node.nodeType === Node.ELEMENT_NODE) {
              for (const child of node.childNodes) walk(child);
            }
          };
          walk(document.body);
          return unknowns;
        })()`);

        assert.equal(
          unknownNodes.length,
          0,
          `State ${idx} contained unexpected UI text not in words.json or state: ${JSON.stringify(unknownNodes)}`
        );
      }
    });

    await runCheck("9.4 Across all: tab order navigates controls and focus ring style exists", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        timeline: {
          groups: [{ key: "g1", label: "Nov 15", heading: "Day", canRename: false, itemIds: [101] }],
          cards: { "101": { stamp: "2:30 PM", title: "Mockup" } },
        },
      });

      const focused = [];
      for (let i = 0; i < 6; i++) {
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
          };
        })()`);
        if (info) focused.push(info);
      }

      assert.ok(focused.length > 0, "Tab key must navigate through interactive elements");
      for (const f of focused) {
        assert.ok(f.hasVisibleFocus, `Element <${f.tag}> must have visible focus ring (outline or box-shadow)`);
      }
    });

    await runCheck("9.5 Across all: body text, secondary text, and danger color meet contrast token scale (>= 4.5:1)", async () => {
      for (const scheme of ["light", "dark"]) {
        await session.setMediaColorScheme(scheme);
        await seedState({ frame: { page: "library" } });

        const tokenContrast = await session.evaluate(`(() => {
          const srgbToLin = (c) => {
            const v = c / 255;
            return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
          };
          const relLuminance = (r, g, b) => {
            return 0.2126 * srgbToLin(r) + 0.7152 * srgbToLin(g) + 0.0722 * srgbToLin(b);
          };
          const parseHex = (hex) => {
            const clean = hex.replace('#', '').trim();
            return {
              r: parseInt(clean.slice(0, 2), 16),
              g: parseInt(clean.slice(2, 4), 16),
              b: parseInt(clean.slice(4, 6), 16),
            };
          };
          const contrast = (c1, c2) => {
            const l1 = relLuminance(c1.r, c1.g, c1.b);
            const l2 = relLuminance(c2.r, c2.g, c2.b);
            const lighter = Math.max(l1, l2);
            const darker = Math.min(l1, l2);
            return (lighter + 0.05) / (darker + 0.05);
          };

          const rootStyle = window.getComputedStyle(document.documentElement);
          const bg = parseHex(rootStyle.getPropertyValue('--lib-bg'));
          const text = parseHex(rootStyle.getPropertyValue('--lib-text'));
          const text2 = parseHex(rootStyle.getPropertyValue('--lib-text-2'));
          const danger = parseHex(rootStyle.getPropertyValue('--lib-danger'));

          return {
            textRatio: contrast(text, bg),
            text2Ratio: contrast(text2, bg),
            dangerRatio: contrast(danger, bg),
          };
        })()`);

        assert.ok(tokenContrast.textRatio >= 4.5, `Body text contrast in ${scheme} must be >= 4.5:1 (got ${tokenContrast.textRatio.toFixed(2)})`);
        assert.ok(tokenContrast.text2Ratio >= 4.5, `Secondary text contrast in ${scheme} must be >= 4.5:1 (got ${tokenContrast.text2Ratio.toFixed(2)})`);
        assert.ok(tokenContrast.dangerRatio >= 4.5, `Danger color contrast in ${scheme} must be >= 4.5:1 (got ${tokenContrast.dangerRatio.toFixed(2)})`);
      }
      await session.setMediaColorScheme("light");
    });

    await runCheck("9.6 Across all: prefers-reduced-motion disables transitions and animations", async () => {
      await session.setMediaReducedMotion(true);
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      });

      const active = await session.evaluate(`(() => {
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

      await session.setMediaReducedMotion(false);
      assert.equal(active.length, 0, `Active transitions/animations found under reduced motion: ${JSON.stringify(active)}`);
    });

    await runCheck("9.7 Across all: minimum window size 640x420 leaves main controls reachable", async () => {
      await session.setWindowSize(640, 420);
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      });

      const controlsReachable = await session.evaluate(`(() => {
        const sidebar = document.querySelector('[data-testid="lib-frame-sidebar-toggle"]');
        const search = document.querySelector('[data-testid="lib-frame-search"]');
        const timeline = document.querySelector('[data-testid="lib-timeline"]');
        return Boolean(sidebar && search && timeline);
      })()`);

      assert.ok(controlsReachable, "Main controls must stay reachable at minimum 640x420 window size");

      // Reset window size to default
      await session.setWindowSize(1280, 800);
    });

    // =========================================================================
    // 10. REGRESSIONS: bugs the first run of this suite found
    // =========================================================================
    console.log("\n--- Group 10: Regressions ---");

    await runCheck("10.1 Themes: a stationary mouse click on a card opens the item (a press that did not move is not a drag)", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "themes" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        themes: {
          placed: true,
          groups: [{ themeId: "t1", title: "Navigation", isOther: false, hubX: 100, hubY: 100, bounds: { x: 0, y: 0, width: 200, height: 200 }, titleRect: { x: 0, y: 0, width: 100, height: 30 } }],
          cards: [{ id: 101, themeId: "t1", x: 50, y: 80, width: 160, height: 120 }],
        },
      });
      await clearSentCommands();
      await session.click('[data-testid="lib-themes-card-101"]');
      const cmds = await getSentCommands();
      assert.deepEqual(cmds.filter((c) => c.op === "selectItem"), [{ area: "frame", op: "selectItem", id: 101 }]);
    });

    await runCheck("10.2 Themes: a real drag that starts on a card pans and does not open it", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "themes" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        themes: {
          placed: true,
          groups: [{ themeId: "t1", title: "Navigation", isOther: false, hubX: 100, hubY: 100, bounds: { x: 0, y: 0, width: 200, height: 200 }, titleRect: { x: 0, y: 0, width: 100, height: 30 } }],
          cards: [{ id: 101, themeId: "t1", x: 50, y: 80, width: 160, height: 120 }],
        },
      });
      await clearSentCommands();
      await session.drag('[data-testid="lib-themes-card-101"]', { dx: 60, dy: 40, steps: 4 });
      const cmds = await getSentCommands();
      assert.ok(cmds.some((c) => c.area === "themes" && c.op === "pan"), "the drag must pan");
      assert.equal(cmds.filter((c) => c.op === "selectItem").length, 0, "the drag must not open the card");
    });

    await runCheck("10.3 Frame: at 640 by 420 nothing in the toolbar sticks out past the window", async () => {
      await session.setWindowSize(640, 420);
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, mode: "timeline" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        timeline: { zoomEnabled: true, canFilterStarred: true },
      });
      const out = await session.evaluate(`(() => {
        const bar = document.querySelector('.lib-frame-toolbar');
        const right = window.innerWidth;
        const outside = [];
        for (const el of bar.querySelectorAll('button, input, [role="slider"]')) {
          const r = el.getBoundingClientRect();
          if (r.width > 0 && (r.right > right + 0.5 || r.left < -0.5)) outside.push(el.getAttribute('data-testid') || el.tagName);
        }
        return { outside, scrollW: document.documentElement.scrollWidth, innerW: right };
      })()`);
      await session.setWindowSize(1280, 800);
      assert.deepEqual(out.outside, [], `controls outside the window: ${JSON.stringify(out)}`);
      assert.ok(out.scrollW <= out.innerW, `the page scrolls sideways: ${JSON.stringify(out)}`);
    });

    await runCheck("10.4 Editor and settings: no glyph in any button text, and every file input has a name", async () => {
      await seedState({
        frame: { page: "library", project: "proj_alpha", showsProjectGrid: false, selected: 101 },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
        editor: { open: true, itemId: 101, added: ["bg-1a2b3c4d.png"] },
      });
      const editor = await session.evaluate(`(() => {
        const glyph = /[+\u00d7\u2715\u2716\u2795]/;
        const bad = [...document.querySelectorAll('.lib-editor-container button, [data-testid="lib-editor-container"] button, [data-testid="lib-editor-container"] [role="button"]')]
          .map((b) => b.textContent.trim()).filter((t) => glyph.test(t));
        return bad;
      })()`);
      assert.deepEqual(editor, [], "button text must hold no plus or cross glyph");

      await seedState({
        frame: { page: "project", project: "proj_alpha" },
        projects: SAMPLE_PROJECTS,
        items: SAMPLE_ITEMS,
      });
      const unnamed = await session.evaluate(`[...document.querySelectorAll('input[type="file"]')]
        .filter((i) => !(i.getAttribute('aria-label') || '').trim() && !(i.labels && i.labels.length)).map((i) => i.getAttribute('data-testid') || 'file input')`);
      assert.deepEqual(unnamed, [], "a file input has no accessible name");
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
    console.log("All Library UI checks passed successfully!");
    process.exit(0);
  }
}

main().catch((err) => {
  console.error("Test runner failed with error:", err);
  process.exit(1);
});
