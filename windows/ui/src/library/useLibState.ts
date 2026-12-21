import { useCallback, useEffect, useState } from "react";
import { getLibState, onLibState, sendLib } from "./libBridge.ts";
import { emptyLibState } from "./libTypes.ts";
import type { LibCommand, LibState } from "./libTypes.ts";

/** The one way a Library component reads the model. Reads once on mount, then follows `app://library`. */
export function useLibState(): { state: LibState; send: (cmd: LibCommand) => void } {
  const [state, setState] = useState<LibState>(emptyLibState());
  useEffect(() => {
    let alive = true;
    getLibState().then((s) => alive && setState(s)).catch(() => {});
    const off = onLibState((s) => alive && setState(s));
    return () => {
      alive = false;
      off();
    };
  }, []);
  // Stable: a component that lists `send` in an effect must not re-run it on every state update (timers restarted, observers rebuilt).
  const send = useCallback((cmd: LibCommand) => void sendLib(cmd).then((s) => setState(s)).catch(() => {}), []);
  return { state, send };
}
