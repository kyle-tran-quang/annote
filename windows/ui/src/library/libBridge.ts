// The Library page's way to the model. Same shape as `appBridge.ts`, on its own channel (`library_command`, `library_state`, `app://library`).
// Outside Tauri it keeps a mock: `window.__annoteLib = { sent, setState, getState }`. `send` records the command and changes nothing,
// so a test sets a state and reads what the page sent. Lead-owned.

import { invokeTauri, insideTauri, listenTauriEvent } from "../appBridge.ts";
import { emptyLibState } from "./libTypes.ts";
import type { LibCommand, LibState } from "./libTypes.ts";

declare global {
  interface Window {
    __annoteLib?: { sent: LibCommand[]; setState: (s: LibState) => void; getState: () => LibState };
  }
}

let mock: LibState = emptyLibState();
const listeners = new Set<(s: LibState) => void>();

function setMock(s: LibState): void {
  mock = s;
  for (const l of listeners) l(mock);
}

if (typeof window !== "undefined" && !insideTauri() && import.meta.env.MODE !== "production") {
  window.__annoteLib = { sent: [], setState: setMock, getState: () => mock };
}

function parse(raw: unknown): LibState {
  const v = typeof raw === "string" ? JSON.parse(raw) : raw;
  if (typeof v === "object" && v !== null && "error" in v) {
    const e = (v as { error: unknown }).error;
    throw new Error(typeof e === "string" ? e : "Backend error");
  }
  return v as LibState;
}

export async function getLibState(): Promise<LibState> {
  if (!insideTauri()) return mock;
  return parse(await invokeTauri("library_state"));
}

/** Sends one command and returns the new state. */
export async function sendLib(cmd: LibCommand): Promise<LibState> {
  if (!insideTauri()) {
    if (import.meta.env.MODE !== "production") window.__annoteLib?.sent.push(cmd);
    return mock;
  }
  return parse(await invokeTauri("library_command", { json: JSON.stringify(cmd) }));
}

export function onLibState(cb: (s: LibState) => void): () => void {
  listeners.add(cb);
  const off = listenTauriEvent<unknown>("app://library", (payload) => {
    try {
      cb(parse(payload));
    } catch {
      // A malformed event is ignored. The next one replaces it.
    }
  });
  return () => {
    listeners.delete(cb);
    off();
  };
}

/** The bytes of a file the person chose or dropped, as base64 for a command field. */
export function readFileAsBase64(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const r = new FileReader();
    r.onerror = () => reject(r.error ?? new Error("read failed"));
    r.onload = () => {
      const url = String(r.result);
      resolve(url.slice(url.indexOf(",") + 1));
    };
    r.readAsDataURL(file);
  });
}
