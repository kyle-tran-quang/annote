// Mirrors `View` and `Cmd` in windows/src-tauri/src/app/library/item.rs. Owner: the item agent.

export interface UndoInfo {
  text: string;
  id: number;
}

export interface Neighbours {
  prev: number | null;
  next: number | null;
}

export interface MoveTarget {
  id: string;
  name: string;
}

export interface View {
  undo: UndoInfo | null;
  neighbours: Neighbours;
  moveTargets: MoveTarget[];
  linked: string | null;
}

/** `{ area: "item", op: ... }`. The area tag is added by `libTypes.ts`: do not put it here. */
export type Cmd =
  | { op: "setNote"; id: number; text: string }
  | { op: "draftNote"; id: number; text: string }
  | { op: "setTitle"; id: number; text: string }
  | { op: "toggleStar"; id: number }
  | { op: "move"; id: number; project: string }
  | { op: "delete"; id: number }
  | { op: "undo" }
  | { op: "dismissUndo" }
  | { op: "copy"; id: number }
  | { op: "copyImage"; id: number }
  | { op: "reveal"; id: number };

export function emptyView(): View {
  return {
    undo: null,
    neighbours: { prev: null, next: null },
    moveTargets: [],
    linked: null,
  };
}
