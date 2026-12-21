import { useCallback, useEffect, useRef, useState } from "react";
import { getState, onState, send as sendCommand } from "./appBridge.ts";
import { emptyUiState } from "./appTypes.ts";
import type { Command, UiState } from "./appTypes.ts";

/**
 * The one way a page reads the model. The page holds no rules: it draws `state` and sends `Command`s.
 * Reads once on mount, then follows `app://state`. `ready` turns true when the first state has arrived.
 * Every state from the backend (a read, a push, a reply) gets a sequence number; a reply or read is dropped when a
 * later command or push has happened since, so a late answer never overwrites a newer state.
 */
export function useAppState(): { state: UiState; send: (cmd: Command) => void; ready: boolean } {
  const [state, setState] = useState<UiState>(emptyUiState());
  const [ready, setReady] = useState(false);
  const seq = useRef(0);
  useEffect(() => {
    let alive = true;
    const apply = (s: UiState) => {
      setState(s);
      setReady(true);
    };
    const first = seq.current;
    getState()
      .then((s) => alive && seq.current === first && apply(s))
      .catch(() => {});
    const off = onState((s) => {
      if (!alive) return;
      seq.current += 1;
      apply(s);
    });
    return () => {
      alive = false;
      off();
    };
  }, []);
  const send = useCallback((cmd: Command) => {
    const mine = ++seq.current;
    sendCommand(cmd)
      .then((s) => {
        if (seq.current === mine) {
          setState(s);
          setReady(true);
        }
      })
      .catch(() => {});
  }, []);
  return { state, send, ready };
}
