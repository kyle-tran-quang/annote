// Mirrors `View` and `Cmd` in windows/src-tauri/src/app/library/projects.rs. Owner: the projects agent.
// `libTypes.ts` joins the command as `{ area: "projects" } & Cmd`, so there is no `area` here.

/** One file the page read: its name and its bytes as base64 (`readFileAsBase64`). */
export interface PickedFile {
  name: string;
  data: string;
}

export interface View {
  /** Delete is off on the only project. */
  canDelete: boolean;
  /** The project in view is being asked about: show the ask and its two buttons. */
  confirmingDelete: boolean;
  deleteAsk: string | null;
  /** Only when the project in view is the active one. */
  savesWillGo: string | null;
  summary: string | null;
  withNote: string | null;
  kinds: string | null;
  /** The project in view's items that have a picture, newest first. */
  pictures: number[];
  chosenThumbnail: number | null;
  hasChosenThumbnail: boolean;
  /** Project id to its newest item's date, as the core writes it (`Dec 8`). A project with no items has no entry. */
  newestDates: Record<string, string>;
  canAdd: boolean;
  canPaste: boolean;
  canScreenshot: boolean;
  /** `Deleted {name}.` while Undo is still possible. */
  undoProject: string | null;
}

export type Cmd =
  | { op: "createProject"; name: string }
  | { op: "renameProject"; project: string; name: string }
  | { op: "setAbout"; project: string; text: string }
  | { op: "setThumbnail"; project: string; item: number | null }
  | { op: "setThumbnailImage"; project: string; file: PickedFile }
  | { op: "askDeleteProject"; project: string }
  | { op: "cancelDeleteProject" }
  | { op: "deleteProject"; project: string }
  | { op: "undoDeleteProject" }
  | { op: "dismissProjectUndo" }
  | { op: "setActive"; project: string }
  | { op: "showFolder"; project: string }
  | { op: "addImages"; files: PickedFile[] }
  | { op: "addNote" }
  | { op: "pasteScreenshot" }
  | { op: "screenshot" };

export function emptyView(): View {
  return {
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
  };
}
