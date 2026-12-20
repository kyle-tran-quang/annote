// Mirrors `View` and `Cmd` in windows/src-tauri/src/app/library/handoff.rs. Owner: the handoff agent.
export type Scope = "everything" | "thisWeek" | "story";

export interface Counts {
  everything: number;
  thisWeek: number;
  story: number;
}

/** A program the folder can be opened in: any `.exe`, by its full path. */
export interface Target {
  name: string;
  path: string;
}

/** What the last Build wrote. */
export interface Result {
  folder: string;
  count: number;
}

export interface View {
  /** The project the section is for. null when no project is in view: the rest is empty. */
  project: string | null;
  scope: Scope;
  counts: Counts;
  /** Where Build writes for the chosen scope. */
  folderPath: string;
  /** What Copy the prompt and Open put on the clipboard. */
  prompt: string;
  targets: Target[];
  /** The path of the chosen program. null when the list is empty. */
  selected: string | null;
  selectedName: string | null;
  /** Words only. Empty says nothing. */
  status: string;
  /** Only a failure to save or to open is an error. */
  statusIsError: boolean;
  result: Result | null;
}

/** `{ area: "handoff", op: ... }`. The area tag is added by `libTypes.ts`: do not put it here. */
export type Cmd =
  | { op: "setScope"; scope: Scope }
  | { op: "build" }
  | { op: "copyPrompt" }
  | { op: "open" }
  | { op: "reveal" }
  | { op: "addTarget"; name: string; path: string }
  | { op: "removeTarget"; path: string }
  | { op: "selectTarget"; path: string };

export function emptyView(): View {
  return {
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
  };
}
