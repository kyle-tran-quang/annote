// Mirrors `View` and `Cmd` in windows/src-tauri/src/app/library/editor.rs. Owner: the editor agent.

export type BackgroundDto =
  | { kind: "preset"; preset: string }
  | { kind: "color"; r: number; g: number; b: number }
  | { kind: "image"; name: string };

export interface StyleDto {
  background: BackgroundDto;
  padding: number;
  corners: number;
  shadow: number;
  softness: number;
  distance: number;
  size: string;
  customWidth: number;
  customHeight: number;
}

export interface View {
  /** True while the picture editor is open for `itemId`. The item page shows `PictureEditor` in place of the picture. */
  open: boolean;
  itemId: number | null;
  style: StyleDto;
  preview: string | null;
  previewIsDraft: boolean;
  outputSize: string | null;
  added: string[];
  addFailed: boolean;
  hasEdit: boolean;
  canSave: boolean;
  isSaved: boolean;
  isDefault: boolean;
  unreadable: boolean;
}

/** `{ area: "editor", op: ... }`. The area tag is added by `libTypes.ts`: do not put it here. */
export type Cmd =
  | { op: "open"; id: number }
  | { op: "close" }
  | { op: "setStyle"; style: StyleDto }
  | { op: "setPadding"; value: number }
  | { op: "setCorners"; value: number }
  | { op: "setShadow"; value: number }
  | { op: "setSoftness"; value: number }
  | { op: "setDistance"; value: number }
  | { op: "setSize"; size: string; customWidth?: number; customHeight?: number }
  | { op: "setBackgroundPreset"; preset: string }
  | { op: "setBackgroundColor"; r: number; g: number; b: number }
  | { op: "setBackgroundImage"; name: string }
  | { op: "reset" }
  | { op: "render"; quality: "draft" | "sharp" }
  | { op: "zoom"; scale: number; x?: number; y?: number }
  | { op: "swipe"; dx: number; dy: number; time: number; began: boolean; momentum: boolean }
  | { op: "addBackground"; name: string; data: string }
  | { op: "removeBackground"; name: string }
  | { op: "save" }
  | { op: "saveToDownloads" }
  | { op: "revert" };

export function defaultStyle(): StyleDto {
  return {
    background: { kind: "preset", preset: "mist" },
    padding: 40,
    corners: 30,
    shadow: 50,
    softness: 50,
    distance: 50,
    size: "auto",
    customWidth: 1600,
    customHeight: 1000,
  };
}

export function emptyView(): View {
  return {
    open: false,
    itemId: null,
    style: defaultStyle(),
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
  };
}
