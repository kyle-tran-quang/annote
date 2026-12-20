// Types for the Annote Windows UI state machine bridge.
// Mirrors `windows/src-tauri/src/app/api.rs` and `types.rs`.
// No enums, pure types and helper functions so plain node can import this directly.

export type IslandErrorCode =
  | "screenOff"
  | "captureFailed"
  | "saveFailed"
  | "deleteFailed"
  | "undoFailed"
  | "paused"
  | "folderMissing"
  | "cornerTaken";

export interface IslandError {
  code: IslandErrorCode;
  text: string;
  fix: string | null;
}

export type IslandView =
  | { kind: "collapsed" }
  | { kind: "peek" }
  | { kind: "selecting" }
  | { kind: "card" }
  | { kind: "panel" }
  | { kind: "error"; value: IslandError }
  | { kind: "confirm"; value: string }
  | { kind: "nudge"; value: number }
  | { kind: "undo"; value: string };

export type PanelTab = "timeline" | "summary";

export type CloseKind = "save" | "skip" | "idle";

export interface ItemView {
  id: number;
  kind: string;
  title: string;
  /** Whole seconds since 1970. */
  created: number;
  note: string;
  hasNote: boolean;
  project: string;
  /** Absolute path of the picture the Library shows, if any. */
  imagePath: string | null;
  starred: boolean;
}

export interface ProjectView {
  id: string;
  name: string;
}

export interface CornerView {
  /** "tl", "tr", "bl", "br" */
  corner: string;
  title: string;
  free: boolean;
  takenBy: string | null;
}

export interface UiState {
  view: IslandView;
  hidden: boolean;
  cardHasKeyboard: boolean;
  cardStatus: string | null;
  cardItem: ItemView | null;
  draft: string;

  tab: PanelTab;
  panelDraft: string;
  editingId: number | null;
  editDraft: string;
  weekOffset: number;
  /** e.g. "Week 51" */
  weekLabel: string;
  summaryText: string;
  /** The active project's items, newest first. */
  timeline: ItemView[];

  projects: ProjectView[];
  activeProject: string;
  activeName: string;
  namingProject: boolean;
  projectDraft: string;

  /** What the hover state says the hotkey will save. */
  doesNow: string;

  hotkey: string;
  hotkeyCaps: string[];
  hotkeyProblem: string | null;
  hotkeyNotice: string | null;
  corner: string | null;
  corners: CornerView[];
  display: string;
  paused: boolean;
  notchGestures: boolean;
  hideWhenIdle: boolean;
  nudgeOn: boolean;
  screenAccess: boolean;
}

export type Command =
  // island
  | { type: "pointerEntered" }
  | { type: "pointerLeft" }
  | { type: "clickIsland" }
  | { type: "dismissError" }
  | { type: "errorFix" }
  | { type: "dismissNudge" }
  | { type: "undoFromIsland" }

  // card
  | { type: "cardClicked" }
  | { type: "setDraft"; text: string }
  | { type: "closeCard"; mode: CloseKind }
  | { type: "saveAndCopyCard" }
  | { type: "copyCardOnly" }
  | { type: "copyCardImage" }
  | { type: "deleteCardItem" }
  | { type: "moveCardItem"; project: string }

  // panel
  | { type: "openPanel"; tab: PanelTab }
  | { type: "closePanel"; keepText: boolean }
  | { type: "setPanelDraft"; text: string }
  | { type: "submitPanelNote" }
  | { type: "startEdit"; id: number }
  | { type: "setEditDraft"; text: string }
  | { type: "submitEdit" }
  | { type: "copyItem"; id: number }
  | { type: "copySummary" }
  | { type: "setWeekOffset"; offset: number }
  | { type: "openItem"; id: number }

  // projects
  | { type: "setActive"; project: string }
  | { type: "beginNewProject" }
  | { type: "setProjectDraft"; text: string }
  | { type: "submitNewProject" }
  | { type: "cancelNewProject" }

  // settings
  | { type: "setDisplay"; display: string }
  | { type: "setNotchGestures"; on: boolean }
  | { type: "setPaused"; on: boolean }
  | { type: "setHideWhenIdle"; on: boolean }
  | { type: "setNudge"; on: boolean }
  | { type: "assignHotkey"; keyCode: number; modifiers: number; key: string; doubleTap: boolean }
  | { type: "resetHotkey" }
  | { type: "closeHotkeyNotice" }
  | { type: "setCorner"; corner: string | null }
  | { type: "resetScreenAccess" };

export type AppEffect =
  | { type: "openSettings" }
  | { type: "openLibrary"; item: number | null };

/** Returns the initial/default `UiState` matching Rust `UiState::default()`. */
export function emptyUiState(): UiState {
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
