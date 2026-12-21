// UI bridge to the Annote Windows state machine.
// Thin wrapper over Tauri's invoke and event API. No `@tauri-apps/api` package is used.
// In a plain browser (npm run dev) it falls back to an in-memory mock model.

import { emptyUiState } from "./appTypes.ts";
import type { AppEffect, Command, UiState } from "./appTypes.ts";

type Invoke = (command: string, args?: Record<string, unknown>) => Promise<unknown>;
type TransformCallback = (callback: (response: unknown) => void, once?: boolean) => number;

interface TauriInternals {
  invoke?: Invoke;
  transformCallback?: TransformCallback;
  unregisterCallback?: (id: number) => void;
  convertFileSrc?: (path: string, protocol?: string) => string;
}

interface TauriGlobal {
  __TAURI_INTERNALS__?: TauriInternals;
}

declare global {
  interface Window {
    __annote?: {
      sent: Command[];
      setState: (state: UiState) => void;
      getState: () => UiState;
    };
  }
}

function getInternals(): TauriInternals | null {
  if (typeof window === "undefined") return null;
  const internals = (window as unknown as TauriGlobal).__TAURI_INTERNALS__;
  return internals && typeof internals.invoke === "function" ? internals : null;
}

export function insideTauri(): boolean {
  return getInternals() !== null;
}

// MARK: - Browser mock state

let mockState: UiState = emptyUiState();

// The test hooks are only in a build made with `--mode test` (npm run build:test). A release build leaves them out.
if (typeof window !== "undefined" && !insideTauri() && import.meta.env.MODE !== "production") {
  window.__annote = {
    sent: [],
    setState(state: UiState) {
      setMockState(state);
    },
    getState() {
      return getMockState();
    },
  };
}
const localStateListeners = new Set<(state: UiState) => void>();
const localEffectListeners = new Set<(effect: AppEffect) => void>();

export function getMockState(): UiState {
  return mockState;
}

export function setMockState(state: UiState): void {
  mockState = state;
  for (const listener of localStateListeners) {
    listener(mockState);
  }
}

export function resetMockState(state: UiState = emptyUiState()): void {
  mockState = state;
  for (const listener of localStateListeners) {
    listener(mockState);
  }
}

export function emitMockEffect(effect: AppEffect): void {
  for (const listener of localEffectListeners) {
    listener(effect);
  }
}

/** In-memory mock command handler: only shuffles fields for building pages outside Tauri. */
export function mockHandleCommand(cmd: Command): UiState {
  switch (cmd.type) {
    case "setDraft":
      mockState = { ...mockState, draft: cmd.text };
      break;
    case "closeCard":
      mockState = {
        ...mockState,
        view: { kind: "collapsed" },
        cardHasKeyboard: false,
        draft: cmd.mode === "save" ? mockState.draft : "",
      };
      break;
    case "openPanel":
      mockState = {
        ...mockState,
        view: { kind: "panel" },
        tab: cmd.tab,
      };
      break;
    case "closePanel":
      mockState = {
        ...mockState,
        view: { kind: "collapsed" },
        panelDraft: cmd.keepText ? mockState.panelDraft : "",
      };
      break;
    case "clickIsland":
      mockState = {
        ...mockState,
        view: { kind: "panel" },
        tab: "timeline",
      };
      break;
    default:
      // Other commands do not alter fields in the simple browser mock.
      break;
  }
  return mockState;
}

// MARK: - Serialization and Reply Parsing

export function serializeCommand(cmd: Command): string {
  return JSON.stringify(cmd);
}

/** Parses raw backend reply (JSON string or object). Rejects if `{ "error": "..." }`. */
export function parseStateReply(raw: unknown): UiState {
  let parsed = raw;
  if (typeof raw === "string") {
    try {
      parsed = JSON.parse(raw);
    } catch (err) {
      throw new Error(`Failed to parse backend reply: ${err instanceof Error ? err.message : String(err)}`);
    }
  }
  if (typeof parsed === "object" && parsed !== null && "error" in parsed) {
    const errorMsg = (parsed as { error: unknown }).error;
    throw new Error(typeof errorMsg === "string" ? errorMsg : "Backend error");
  }
  return parsed as UiState;
}

// MARK: - Tauri Events

export function listenTauriEvent<T>(event: string, handler: (payload: T) => void): () => void {
  const internals = getInternals();
  if (!internals || typeof internals.invoke !== "function") {
    return () => {};
  }

  let unlistened = false;
  let eventId: number | null = null;
  let callbackId: number | null = null;

  if (typeof internals.transformCallback === "function") {
    callbackId = internals.transformCallback((raw: unknown) => {
      if (unlistened) return;
      if (typeof raw === "object" && raw !== null && "payload" in raw) {
        handler((raw as { payload: T }).payload);
      } else {
        handler(raw as T);
      }
    });

    internals
      .invoke("plugin:event|listen", {
        event,
        target: { kind: "Any" },
        handler: callbackId,
      })
      .then((id) => {
        if (typeof id === "number") {
          eventId = id;
        }
        if (unlistened && eventId !== null && internals.invoke) {
          internals.invoke("plugin:event|unlisten", { event, eventId }).catch(() => {});
        }
      })
      .catch(() => {
        // Fallback without target if plugin:event|listen expects { event, handler }
        internals
          .invoke?.("plugin:event|listen", { event, handler: callbackId })
          .then((id) => {
            if (typeof id === "number") {
              eventId = id;
            }
            if (unlistened && eventId !== null && internals.invoke) {
              internals.invoke("plugin:event|unlisten", { event, eventId }).catch(() => {});
            }
          })
          .catch(() => {});
      });
  }

  return () => {
    unlistened = true;
    if (eventId !== null && internals.invoke) {
      internals.invoke("plugin:event|unlisten", { event, eventId }).catch(() => {});
    }
    if (callbackId !== null && typeof internals.unregisterCallback === "function") {
      internals.unregisterCallback(callbackId);
    }
  };
}

// MARK: - Public Bridge API

/** Fetches current state without modifying it. */
export async function getState(): Promise<UiState> {
  const internals = getInternals();
  if (!internals || typeof internals.invoke !== "function") {
    return getMockState();
  }
  const reply = await internals.invoke("app_state");
  return parseStateReply(reply);
}

/** Sends a command JSON string to the backend and returns the new `UiState`. */
export async function send(cmd: Command): Promise<UiState> {
  const internals = getInternals();
  if (!internals || typeof internals.invoke !== "function") {
    if (import.meta.env.MODE !== "production" && typeof window !== "undefined" && window.__annote) {
      window.__annote.sent.push(cmd);
    }
    const next = mockHandleCommand(cmd);
    for (const listener of localStateListeners) {
      listener(next);
    }
    return next;
  }
  const json = serializeCommand(cmd);
  const reply = await internals.invoke("app_command", { json, command: json });
  return parseStateReply(reply);
}

/** Subscribes to state updates from Tauri event `app://state` or mock state changes. */
export function onState(cb: (state: UiState) => void): () => void {
  localStateListeners.add(cb);
  const unlistenTauri = listenTauriEvent<unknown>("app://state", (payload) => {
    try {
      const state = parseStateReply(payload);
      cb(state);
    } catch {
      // Ignore malformed event payload
    }
  });

  return () => {
    localStateListeners.delete(cb);
    unlistenTauri();
  };
}

/** Subscribes to backend effects: `app://open-settings` and `app://open-library`. */
export function onEffect(cb: (effect: AppEffect) => void): () => void {
  localEffectListeners.add(cb);

  const unlistenSettings = listenTauriEvent<unknown>("app://open-settings", () => {
    cb({ type: "openSettings" });
  });

  const unlistenLibrary = listenTauriEvent<unknown>("app://open-library", (payload) => {
    let item: number | null = null;
    if (typeof payload === "number") {
      item = payload;
    } else if (typeof payload === "object" && payload !== null && "item" in payload) {
      const rawItem = (payload as { item: unknown }).item;
      item = typeof rawItem === "number" ? rawItem : null;
    }
    cb({ type: "openLibrary", item });
  });

  return () => {
    localEffectListeners.delete(cb);
    unlistenSettings();
    unlistenLibrary();
  };
}

/** Calls any Tauri command by name. Rejects outside Tauri: the callers have their own browser mock. */
export function invokeTauri(command: string, args?: Record<string, unknown>): Promise<unknown> {
  const internals = getInternals();
  if (!internals || typeof internals.invoke !== "function") return Promise.reject(new Error("not inside Tauri"));
  return internals.invoke(command, args);
}

/** Tells the backend how big the island's content is, in logical pixels, and which view kind it measured (a late report is still filed under the view it measured). Command `island_size_report(width, height, view)`. No-op in a browser. */
export function reportIslandSize(width: number, height: number, view: string): void {
  const internals = getInternals();
  if (!internals || typeof internals.invoke !== "function") return;
  internals.invoke("island_size_report", { width, height, view }).catch(() => {});
}

/** The address the page can load a file from the vault with. Tauri builds the right form for the platform (`http://asset.localhost/..` on Windows). A plain path outside Tauri. */
export function fileSrc(path: string): string {
  const internals = getInternals();
  if (internals && typeof internals.convertFileSrc === "function") return internals.convertFileSrc(path, "asset");
  return path;
}
