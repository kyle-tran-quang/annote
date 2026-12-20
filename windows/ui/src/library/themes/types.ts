// Mirrors `View` and `Cmd` in windows/src-tauri/src/app/library/themes.rs. Owner: the themes agent.

export interface ViewRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface ViewGroup {
  themeId: string;
  title: string;
  isOther: boolean;
  hubX: number;
  hubY: number;
  bounds: ViewRect;
  titleRect: ViewRect;
}

export interface ViewCard {
  id: number;
  themeId: string;
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface View {
  groups: ViewGroup[];
  cards: ViewCard[];
  bounds: ViewRect;
  scale: number;
  offsetX: number;
  offsetY: number;
  /** 0 = Close-up, 1 = Small, 2 = Medium, 3 = Big picture */
  stop: number;
  placed: boolean;
}

/** `{ area: "themes", op: ... }`. The area tag is added by `libTypes.ts`: do not put it here. */
export type Cmd =
  | { op: "setThemeStop"; stop: number }
  | { op: "zoomBy"; steps: number }
  | { op: "pan"; dx: number; dy: number }
  | { op: "setView"; width: number; height: number }
  | { op: "resetCanvas" };

export function emptyView(): View {
  return {
    groups: [],
    cards: [],
    bounds: { x: 0, y: 0, width: 0, height: 0 },
    scale: 1,
    offsetX: 0,
    offsetY: 0,
    stop: 3,
    placed: false,
  };
}
