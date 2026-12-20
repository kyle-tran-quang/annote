// Mirrors `View` and `Cmd` in windows/src-tauri/src/app/library/arrange.rs. Owner: the arrange agent.

/** One row of the story. `key` is stable across moves (an item is its number, a section is its words and how many equal ones sit above). */
export type Row =
  | { kind: "section"; key: string; index: number; text: string }
  | { kind: "item"; key: string; index: number; id: number };

export interface Counts {
  sections: number;
  /** Items in the story. */
  placed: number;
  notPlaced: number;
}

export interface View {
  /** A project is in view and the mode is Arrange. When false the rest is empty. */
  active: boolean;
  title: string;
  /** The story in order. An item is drawn from `LibState.items` by its id. */
  rows: Row[];
  /** Item ids under "Not placed", newest first. */
  notPlaced: number[];
  counts: Counts;
  selected: number | null;
  editing: number | null;
  adding: boolean;
  readOnly: boolean;
  /** Counts refusals of an empty section name. */
  refused: number;
  /** Counts presses of Copy outline. */
  copied: number;
}

/** `{ area: "arrange", op: ... }`. The area tag is added by `libTypes.ts`: do not put it here. Every index is a place in `View.rows`. */
export type Cmd =
  | { op: "place"; id: number; at?: number | null }
  | { op: "move"; from: number; to: number }
  | { op: "moveSection"; from: number; row: number; after: boolean }
  | { op: "addSection"; text: string }
  | { op: "renameSection"; index: number; text: string }
  | { op: "remove"; index: number }
  | { op: "setTitle"; text: string }
  | { op: "copyOutline" }
  | { op: "select"; index: number | null }
  | { op: "edit"; index: number | null }
  | { op: "adding"; on: boolean };

export function emptyView(): View {
  return {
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
  };
}
