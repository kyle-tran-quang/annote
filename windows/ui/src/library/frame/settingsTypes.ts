export type FeedbackStatus = "idle" | "sending" | "sent" | "badEmail" | "failed";

export type UpdateState =
  | { type: "idle" }
  | { type: "checking" }
  | { type: "upToDate" }
  | { type: "available"; version: string; page: string; canInstall: boolean }
  | { type: "preparing" }
  | { type: "ready"; version: string }
  | { type: "restarting" }
  | { type: "installFailed"; version: string; page: string }
  | { type: "failed" };

export interface CornerChoice {
  corner: string;
  title: string;
  free: boolean;
  takenBy: string | null;
}

export interface View {
  hotkey: string;
  hotkeyCaps: string[];
  hotkeyProblem: string | null;
  hotkeyRecording: boolean;
  corner: string | null;
  corners: CornerChoice[];
  display: string;
  notchGestures: boolean;
  nudgeOn: boolean;
  hideWhenIdle: boolean;
  openAtLogin: boolean;
  showInDock: boolean;
  screenAccess: boolean;
  saveFolder: string;
  saveFolderMissing: boolean;
  canUseDefaultFolder: boolean;
  pendingMoveFolder: string | null;
  guideAgent: string | null;
  feedbackStatus: FeedbackStatus;
  currentVersion: string;
  updateState: UpdateState | string;
}

export type Cmd =
  | { op: "setHotkeyRecording"; recording: boolean }
  | { op: "assignHotkey"; keyCode: number; modifiers: number; key: string; doubleTap: boolean }
  | { op: "resetHotkey" }
  | { op: "setCorner"; corner: string | null }
  | { op: "setNudge"; on: boolean }
  | { op: "setDisplay"; display: string }
  | { op: "setNotchGestures"; on: boolean }
  | { op: "setHideWhenIdle"; on: boolean }
  | { op: "setLogin"; on: boolean }
  | { op: "setDock"; on: boolean }
  | { op: "resetScreenAccess" }
  | { op: "openSystemSettings" }
  | { op: "chooseSaveFolder"; path: string }
  | { op: "finishFolderChange"; moveFiles: boolean }
  | { op: "cancelFolderChange" }
  | { op: "useDefaultFolder" }
  | { op: "showInExplorer" }
  | { op: "copyAgentSetup"; agent: string }
  | { op: "openGuide"; agent: string | null }
  | { op: "closeGuide" }
  | { op: "sendFeedback"; message: string; email: string }
  | { op: "clearFeedback" }
  | { op: "viewTutorial" }
  | { op: "checkForUpdates" }
  | { op: "installUpdate" }
  | { op: "openReleasePage" }
  | { op: "restartToUpdate" };

export function emptyView(): View {
  return {
    hotkey: "Ctrl+Alt+Space",
    hotkeyCaps: ["Ctrl", "Alt", "Space"],
    hotkeyProblem: null,
    hotkeyRecording: false,
    corner: null,
    corners: [
      { corner: "tl", title: "Top left", free: true, takenBy: null },
      { corner: "tr", title: "Top right", free: true, takenBy: null },
      { corner: "bl", title: "Bottom left", free: true, takenBy: null },
      { corner: "br", title: "Bottom right", free: true, takenBy: null },
    ],
    display: "automatic",
    notchGestures: true,
    nudgeOn: false,
    hideWhenIdle: true,
    openAtLogin: false,
    showInDock: false,
    screenAccess: true,
    saveFolder: "~/Annote",
    saveFolderMissing: false,
    canUseDefaultFolder: false,
    pendingMoveFolder: null,
    guideAgent: null,
    feedbackStatus: "idle",
    currentVersion: "0.1.0",
    updateState: "idle",
  };
}
