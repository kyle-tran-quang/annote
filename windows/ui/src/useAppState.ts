import { useEffect, useState } from "react";
import { getState, onState, send } from "./appBridge.ts";
import { emptyUiState } from "./appTypes.ts";
import type { Command, UiState } from "./appTypes.ts";

/**
 * The one way a page reads the model. The page holds no rules: it draws `state` and sends `Command`s.
 * Reads once on mount, then follows `app://state`.
 */
export function useAppState(): { state: UiState; send: (cmd: Command) => void } {
  const [state, setState] = useState<UiState>(emptyUiState());
  useEffect(() => {
    let alive = true;
    getState().then((s) => alive && setState(s)).catch(() => {});
    const off = onState((s) => alive && setState(s));
    return () => {
      alive = false;
      off();
    };
  }, []);
  return { state, send: (cmd) => void send(cmd).then(setState).catch(() => {}) };
}
