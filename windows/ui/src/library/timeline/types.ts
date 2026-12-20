import { w } from "../../words.ts";

// Mirrors `View` and `Cmd` in windows/src-tauri/src/app/library/timeline.rs. Owner: the timeline agent.

/** Why the Timeline has nothing to draw. */
export type Empty = "nothing" | "noMatch";

/** One zoom stop and its numbers. Order is Close-up first. */
export interface StopView {
  stop: number;
  /** "day", "week" or "month". */
  by: string;
  name: string;
  /** The name and what the groups are, for a screen reader. */
  spoken: string;
  /** Where the stop sits on the bar, 1 at the left (Big picture) to 4 at the right (Close-up). */
  slider: number;
  gap: number;
  /** Null at Close-up, where the cells share the width. */
  cellWidth: number | null;
  /** The longest side to decode for a card at this stop. */
  pixels: number;
}

export interface Layout {
  stops: StopView[];
  /** Close-up has two columns from this width and one below it. */
  twoColumnsFrom: number;
  /** A shared cell is never narrower than this. */
  minCellWidth: number;
}

export interface GroupView {
  key: string;
  label: string;
  heading: string;
  /** Only a day can be renamed. */
  canRename: boolean;
  /** Newest first. Look the items up in `LibState.items`. */
  itemIds: number[];
}

/** The two texts a card shows that come from rules: when it was saved, and its title. */
export interface CardText {
  stamp: string;
  title: string;
}

export interface View {
  /** 1 Close-up, 2 Medium, 3 Small, 4 Big picture. */
  zoom: number;
  zoomEnabled: boolean;
  starredOnly: boolean;
  canFilterStarred: boolean;
  layout: Layout;
  /** Empty while the Timeline is not what is on screen. */
  groups: GroupView[];
  /** By item id (a JSON key is its text), for every item in `groups`. */
  cards: Record<string, CardText>;
  /** Picked items in the order the cards are drawn. */
  picks: number[];
  pickedCount: number;
  /** How many shown items have no note. */
  noNote: number;
  empty: Empty | null;
}

export type PickMode = "toggle" | "range" | "only";

/** `{ area: "timeline", op: ... }`. The area tag is added by `libTypes.ts`: do not put it here. */
export type Cmd =
  | { op: "setZoom"; stop: number }
  | { op: "zoomBy"; steps: number }
  | { op: "setStarredOnly"; on: boolean }
  | { op: "toggleStar"; id: number }
  | { op: "setHeading"; key: string; text: string }
  | { op: "pick"; id: number; mode: PickMode }
  | { op: "pickAll" }
  | { op: "clearPicks" }
  | { op: "setNote"; id: number; text: string }
  | { op: "copyItem"; id: number };

/** Only until the model sends the real numbers (the same numbers as `core/src/grouping.rs`). The words come from the core. */
function stop(n: number, by: string, name: string, byWord: string, slider: number, gap: number, cellWidth: number | null, pixels: number): StopView {
  return { stop: n, by, name: w(name), spoken: `${w(name)}, ${w(byWord)}`, slider, gap, cellWidth, pixels };
}

const STOPS: StopView[] = [
  stop(1, "day", "library.close_up", "library.by_day", 4, 20, null, 720),
  stop(2, "day", "library.medium", "library.by_day", 3, 14, 150, 320),
  stop(3, "week", "library.small", "library.by_week", 2, 10, 100, 224),
  stop(4, "month", "library.big_picture", "library.by_month", 1, 6, 60, 128),
];

export function emptyView(): View {
  return {
    zoom: 1,
    zoomEnabled: false,
    starredOnly: false,
    canFilterStarred: false,
    layout: { stops: STOPS, twoColumnsFrom: 420, minCellWidth: 60 },
    groups: [],
    cards: {},
    picks: [],
    pickedCount: 0,
    noNote: 0,
    empty: null,
  };
}
