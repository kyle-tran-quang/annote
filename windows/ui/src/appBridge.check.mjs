// Plain node check for appTypes.ts and appBridge.ts. Run from windows/ui:
//   node --experimental-strip-types src/appBridge.check.mjs
// No packages or test frameworks. Needs a node that can strip types (22.6 or newer).

import assert from "node:assert/strict";
import { emptyUiState } from "./appTypes.ts";
import {
  emitMockEffect,
  getMockState,
  getState,
  mockHandleCommand,
  onEffect,
  onState,
  parseStateReply,
  resetMockState,
  send,
  serializeCommand,
} from "./appBridge.ts";

// ============================================================================
// 1. JSON parsing of captured UiState samples
// ============================================================================

const sampleCollapsedStateJson = JSON.stringify({
  view: { kind: "collapsed" },
  hidden: false,
  cardHasKeyboard: false,
  cardStatus: null,
  cardItem: null,
  draft: "some draft",
  tab: "timeline",
  panelDraft: "panel note",
  editingId: 101,
  editDraft: "edit row draft",
  weekOffset: -2,
  weekLabel: "Week 51",
  summaryText: "Weekly Summary Text",
  timeline: [
    {
      id: 1,
      kind: "screenshot",
      title: "Design Meeting",
      created: 1700000000,
      note: "Discussed island layout",
      hasNote: true,
      project: "proj-1",
      imagePath: "/path/to/shot.png",
      starred: true,
    },
    {
      id: 2,
      kind: "note",
      title: "Idea",
      created: 1700001000,
      note: "Quick note",
      hasNote: true,
      project: "proj-1",
      imagePath: null,
      starred: false,
    },
  ],
  projects: [
    { id: "proj-1", name: "Annote App" },
    { id: "proj-2", name: "Side Quest" },
  ],
  activeProject: "proj-1",
  activeName: "Annote App",
  namingProject: false,
  projectDraft: "",
  doesNow: "Save screenshot of Figma",
  hotkey: "Ctrl+Shift+S",
  hotkeyCaps: ["Ctrl", "Shift", "S"],
  hotkeyProblem: null,
  hotkeyNotice: null,
  corner: "tr",
  corners: [
    { corner: "tl", title: "Top Left", free: true, takenBy: null },
    { corner: "tr", title: "Top Right", free: true, takenBy: null },
    { corner: "bl", title: "Bottom Left", free: false, takenBy: "Windows Taskbar" },
    { corner: "br", title: "Bottom Right", free: true, takenBy: null },
  ],
  display: "island",
  paused: false,
  notchGestures: true,
  hideWhenIdle: true,
  nudgeOn: false,
  screenAccess: true,
});

const parsedSample = parseStateReply(sampleCollapsedStateJson);
assert.equal(parsedSample.view.kind, "collapsed");
assert.equal(parsedSample.activeProject, "proj-1");
assert.equal(parsedSample.timeline.length, 2);
assert.equal(parsedSample.timeline[0].title, "Design Meeting");
assert.equal(parsedSample.timeline[0].imagePath, "/path/to/shot.png");
assert.equal(parsedSample.timeline[1].imagePath, null);
assert.equal(parsedSample.corners.length, 4);
assert.equal(parsedSample.corners[2].free, false);
assert.equal(parsedSample.corners[2].takenBy, "Windows Taskbar");

// Test parsing IslandView variants with values
const errorState = parseStateReply(
  JSON.stringify({
    ...emptyUiState(),
    view: {
      kind: "error",
      value: { code: "screenOff", text: "Screen recording access is off.", fix: "Reset screen access" },
    },
  })
);
assert.equal(errorState.view.kind, "error");
if (errorState.view.kind === "error") {
  assert.equal(errorState.view.value.code, "screenOff");
  assert.equal(errorState.view.value.fix, "Reset screen access");
}

const confirmState = parseStateReply(
  JSON.stringify({
    ...emptyUiState(),
    view: { kind: "confirm", value: "Saved" },
  })
);
assert.equal(confirmState.view.kind, "confirm");
if (confirmState.view.kind === "confirm") {
  assert.equal(confirmState.view.value, "Saved");
}

const nudgeState = parseStateReply(
  JSON.stringify({
    ...emptyUiState(),
    view: { kind: "nudge", value: 15 },
  })
);
assert.equal(nudgeState.view.kind, "nudge");
if (nudgeState.view.kind === "nudge") {
  assert.equal(nudgeState.view.value, 15);
}

const undoState = parseStateReply(
  JSON.stringify({
    ...emptyUiState(),
    view: { kind: "undo", value: "Deleted note" },
  })
);
assert.equal(undoState.view.kind, "undo");
if (undoState.view.kind === "undo") {
  assert.equal(undoState.view.value, "Deleted note");
}

// ============================================================================
// 2. Error replies from backend
// ============================================================================

assert.throws(
  () => parseStateReply('{"error": "invalid command payload"}'),
  /invalid command payload/
);
assert.throws(
  () => parseStateReply({ error: "missing field: tab" }),
  /missing field: tab/
);

// ============================================================================
// 3. Command serialization for every variant (literal expected JSON)
// ============================================================================

// Island variants (7)
assert.equal(serializeCommand({ type: "pointerEntered" }), '{"type":"pointerEntered"}');
assert.equal(serializeCommand({ type: "pointerLeft" }), '{"type":"pointerLeft"}');
assert.equal(serializeCommand({ type: "clickIsland" }), '{"type":"clickIsland"}');
assert.equal(serializeCommand({ type: "dismissError" }), '{"type":"dismissError"}');
assert.equal(serializeCommand({ type: "errorFix" }), '{"type":"errorFix"}');
assert.equal(serializeCommand({ type: "dismissNudge" }), '{"type":"dismissNudge"}');
assert.equal(serializeCommand({ type: "undoFromIsland" }), '{"type":"undoFromIsland"}');

// Card variants (8)
assert.equal(serializeCommand({ type: "cardClicked" }), '{"type":"cardClicked"}');
assert.equal(serializeCommand({ type: "setDraft", text: "hello note" }), '{"type":"setDraft","text":"hello note"}');
assert.equal(serializeCommand({ type: "closeCard", mode: "save" }), '{"type":"closeCard","mode":"save"}');
assert.equal(serializeCommand({ type: "closeCard", mode: "skip" }), '{"type":"closeCard","mode":"skip"}');
assert.equal(serializeCommand({ type: "closeCard", mode: "idle" }), '{"type":"closeCard","mode":"idle"}');
assert.equal(serializeCommand({ type: "saveAndCopyCard" }), '{"type":"saveAndCopyCard"}');
assert.equal(serializeCommand({ type: "copyCardOnly" }), '{"type":"copyCardOnly"}');
assert.equal(serializeCommand({ type: "copyCardImage" }), '{"type":"copyCardImage"}');
assert.equal(serializeCommand({ type: "deleteCardItem" }), '{"type":"deleteCardItem"}');
assert.equal(serializeCommand({ type: "moveCardItem", project: "proj-99" }), '{"type":"moveCardItem","project":"proj-99"}');

// Panel variants (11)
assert.equal(serializeCommand({ type: "openPanel", tab: "timeline" }), '{"type":"openPanel","tab":"timeline"}');
assert.equal(serializeCommand({ type: "openPanel", tab: "summary" }), '{"type":"openPanel","tab":"summary"}');
assert.equal(serializeCommand({ type: "closePanel", keepText: true }), '{"type":"closePanel","keepText":true}');
assert.equal(serializeCommand({ type: "closePanel", keepText: false }), '{"type":"closePanel","keepText":false}');
assert.equal(serializeCommand({ type: "setPanelDraft", text: "top draft" }), '{"type":"setPanelDraft","text":"top draft"}');
assert.equal(serializeCommand({ type: "submitPanelNote" }), '{"type":"submitPanelNote"}');
assert.equal(serializeCommand({ type: "startEdit", id: 42 }), '{"type":"startEdit","id":42}');
assert.equal(serializeCommand({ type: "setEditDraft", text: "editing draft" }), '{"type":"setEditDraft","text":"editing draft"}');
assert.equal(serializeCommand({ type: "submitEdit" }), '{"type":"submitEdit"}');
assert.equal(serializeCommand({ type: "copyItem", id: 42 }), '{"type":"copyItem","id":42}');
assert.equal(serializeCommand({ type: "copySummary" }), '{"type":"copySummary"}');
assert.equal(serializeCommand({ type: "setWeekOffset", offset: -3 }), '{"type":"setWeekOffset","offset":-3}');
assert.equal(serializeCommand({ type: "openItem", id: 42 }), '{"type":"openItem","id":42}');

// Projects variants (5)
assert.equal(serializeCommand({ type: "setActive", project: "p1" }), '{"type":"setActive","project":"p1"}');
assert.equal(serializeCommand({ type: "beginNewProject" }), '{"type":"beginNewProject"}');
assert.equal(serializeCommand({ type: "setProjectDraft", text: "New Project" }), '{"type":"setProjectDraft","text":"New Project"}');
assert.equal(serializeCommand({ type: "submitNewProject" }), '{"type":"submitNewProject"}');
assert.equal(serializeCommand({ type: "cancelNewProject" }), '{"type":"cancelNewProject"}');

// Settings variants (10)
assert.equal(serializeCommand({ type: "setDisplay", display: "island" }), '{"type":"setDisplay","display":"island"}');
assert.equal(serializeCommand({ type: "setNotchGestures", on: true }), '{"type":"setNotchGestures","on":true}');
assert.equal(serializeCommand({ type: "setPaused", on: false }), '{"type":"setPaused","on":false}');
assert.equal(serializeCommand({ type: "setHideWhenIdle", on: true }), '{"type":"setHideWhenIdle","on":true}');
assert.equal(serializeCommand({ type: "setNudge", on: false }), '{"type":"setNudge","on":false}');
assert.equal(
  serializeCommand({ type: "assignHotkey", keyCode: 32, modifiers: 2, key: "Space", doubleTap: false }),
  '{"type":"assignHotkey","keyCode":32,"modifiers":2,"key":"Space","doubleTap":false}'
);
assert.equal(
  serializeCommand({ type: "assignHotkey", keyCode: 0, modifiers: 2, key: "Control", doubleTap: true }),
  '{"type":"assignHotkey","keyCode":0,"modifiers":2,"key":"Control","doubleTap":true}'
);
assert.equal(serializeCommand({ type: "resetHotkey" }), '{"type":"resetHotkey"}');
assert.equal(serializeCommand({ type: "closeHotkeyNotice" }), '{"type":"closeHotkeyNotice"}');
assert.equal(serializeCommand({ type: "setCorner", corner: "tr" }), '{"type":"setCorner","corner":"tr"}');
assert.equal(serializeCommand({ type: "setCorner", corner: null }), '{"type":"setCorner","corner":null}');
assert.equal(serializeCommand({ type: "resetScreenAccess" }), '{"type":"resetScreenAccess"}');

// ============================================================================
// 4. In-memory Mock Model and Bridge
// ============================================================================

resetMockState();
assert.deepEqual(getMockState(), emptyUiState());

// getState returns emptyUiState initially
const initial = await getState();
assert.deepEqual(initial, emptyUiState());

// setDraft
let s = await send({ type: "setDraft", text: "My first draft" });
assert.equal(s.draft, "My first draft");
assert.equal(getMockState().draft, "My first draft");

// closeCard (save mode keeps draft)
s = await send({ type: "closeCard", mode: "save" });
assert.equal(s.view.kind, "collapsed");
assert.equal(s.cardHasKeyboard, false);
assert.equal(s.draft, "My first draft");

// closeCard (skip mode clears draft)
s = await send({ type: "closeCard", mode: "skip" });
assert.equal(s.draft, "");

// openPanel
s = await send({ type: "openPanel", tab: "summary" });
assert.equal(s.view.kind, "panel");
assert.equal(s.tab, "summary");

// closePanel with keepText = true
mockHandleCommand({ type: "setPanelDraft", text: "panel text" }); // simulated panel draft
s = await send({ type: "closePanel", keepText: true });
assert.equal(s.view.kind, "collapsed");

// closePanel with keepText = false clears panelDraft
s = await send({ type: "closePanel", keepText: false });
assert.equal(s.panelDraft, "");

// clickIsland opens timeline panel
s = await send({ type: "clickIsland" });
assert.equal(s.view.kind, "panel");
assert.equal(s.tab, "timeline");

// onState listener
let observedState = null;
const unlistenState = onState((newState) => {
  observedState = newState;
});
await send({ type: "setDraft", text: "Observed text" });
assert.equal(observedState?.draft, "Observed text");

unlistenState();
await send({ type: "setDraft", text: "Unobserved text" });
assert.equal(observedState?.draft, "Observed text"); // Did not change after unlisten

// onEffect listener
let observedEffect = null;
const unlistenEffect = onEffect((eff) => {
  observedEffect = eff;
});

emitMockEffect({ type: "openSettings" });
assert.deepEqual(observedEffect, { type: "openSettings" });

emitMockEffect({ type: "openLibrary", item: 123 });
assert.deepEqual(observedEffect, { type: "openLibrary", item: 123 });

unlistenEffect();
emitMockEffect({ type: "openLibrary", item: 999 });
assert.deepEqual(observedEffect, { type: "openLibrary", item: 123 }); // Unchanged

console.log("appBridge: all checks passed");
