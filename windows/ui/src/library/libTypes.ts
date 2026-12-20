// Mirrors `LibState`, `LibCommand` and the frame in windows/src-tauri/src/app/library/mod.rs. Lead-owned: ask the lead before editing.
// Each area keeps its own `View` and `Cmd` in `<area>/types.ts`. This file only joins them.

import type { ItemView } from "../appTypes.ts";
import * as projects from "./projects/types.ts";
import * as timeline from "./timeline/types.ts";
import * as item from "./item/types.ts";
import * as themes from "./themes/types.ts";
import * as arrange from "./arrange/types.ts";
import * as handoff from "./handoff/types.ts";
import * as editor from "./editor/types.ts";
import * as settings from "./frame/settingsTypes.ts";

export type Page = "library" | "project" | "settings";
export type Mode = "timeline" | "themes" | "arrange";

/** The island's item plus what the Library needs. `imagePath` is the styled picture when there is one. */
export interface LibItem extends ItemView {
  /** The picture as it was saved, never styled. */
  savedImagePath: string | null;
  edited: boolean;
  /** Only the props the item has: link, file, repo, branch, site, quote, app, window, size, dropped. */
  props: Record<string, string>;
  files: string[];
}

export interface LibProject {
  id: string;
  name: string;
  about: string;
  coverPath: string | null;
  itemCount: number;
  /** Newest item's `created`, whole seconds. */
  newest: number | null;
  /** The Timeline's custom headings by group key. */
  headings: Record<string, string>;
  /** Saves go here. */
  active: boolean;
}

export interface FrameView {
  page: Page;
  mode: Mode;
  project: string | null;
  selected: number | null;
  query: string;
  sidebar: boolean;
  showsProjectGrid: boolean;
  /** The page puts the keyboard in this item's note field, once. */
  focusNote: number | null;
  /** A short refusal or failure. Gone on the next command. */
  notice: string | null;
}

export interface LibState {
  open: boolean;
  frame: FrameView;
  projects: LibProject[];
  /** Every item in the vault, newest first. An area keeps ids and the page looks them up here. */
  items: LibItem[];
  projectsArea: projects.View;
  timeline: timeline.View;
  item: item.View;
  themes: themes.View;
  arrange: arrange.View;
  handoff: handoff.View;
  editor: editor.View;
  settings: settings.View;
}

export type FrameCmd =
  | { op: "open"; item: number | null }
  | { op: "close" }
  | { op: "selectProject"; project: string | null }
  | { op: "setMode"; mode: Mode }
  | { op: "showProjectSettings" }
  | { op: "leaveProjectSettings" }
  | { op: "showSettings" }
  | { op: "leaveSettings" }
  | { op: "selectItem"; id: number | null }
  | { op: "setQuery"; text: string }
  | { op: "setSidebar"; visible: boolean };

export type LibCommand =
  | ({ area: "frame" } & FrameCmd)
  | ({ area: "projects" } & projects.Cmd)
  | ({ area: "timeline" } & timeline.Cmd)
  | ({ area: "item" } & item.Cmd)
  | ({ area: "themes" } & themes.Cmd)
  | ({ area: "arrange" } & arrange.Cmd)
  | ({ area: "handoff" } & handoff.Cmd)
  | ({ area: "editor" } & editor.Cmd)
  | ({ area: "settings" } & settings.Cmd);

export function emptyLibState(): LibState {
  return {
    open: false,
    frame: { page: "library", mode: "timeline", project: null, selected: null, query: "", sidebar: true, showsProjectGrid: true, focusNote: null, notice: null },
    projects: [],
    items: [],
    projectsArea: projects.emptyView(),
    timeline: timeline.emptyView(),
    item: item.emptyView(),
    themes: themes.emptyView(),
    arrange: arrange.emptyView(),
    handoff: handoff.emptyView(),
    editor: editor.emptyView(),
    settings: settings.emptyView(),
  };
}

/** The item with this id, or undefined. */
export function itemById(s: LibState, id: number | null): LibItem | undefined {
  return id === null ? undefined : s.items.find((i) => i.id === id);
}
