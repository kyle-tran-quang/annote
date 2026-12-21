import { useEffect, useRef } from "react";
import "./tokens.css";
import { reportIslandSize } from "../appBridge.ts";
import { useAppState } from "../useAppState.ts";
import Pill from "./Pill.tsx";
import NoteCard from "./NoteCard.tsx";
import Panel from "./Panel.tsx";

/**
 * The island window page (`index.html#island`). Holds no rules: it draws `UiState.view` and sends commands.
 * The root element is measured and its size sent to the backend, which sizes and places the window.
 * Which surface draws which view:
 *   Pill.tsx      collapsed, peek, selecting, error, confirm, nudge, undo
 *   NoteCard.tsx  card
 *   Panel.tsx     panel
 */
export default function IslandApp() {
  const { state, send, ready } = useAppState();
  const shape = useRef<HTMLDivElement>(null);

  useEffect(() => {
    document.documentElement.classList.add("island");
  }, []);

  // The hidden island and the visible one are different elements, and the backend keeps one size per view kind. So the
  // observer is attached again whenever either changes, the size is sent at once (a view of the same size as the last
  // one never resizes, so nothing else would send it), and an empty element is never reported (the backend would store 1px).
  const hidden = state.hidden;
  const kind = state.view.kind;
  useEffect(() => {
    const el = shape.current;
    if (!el || hidden || !ready) return;
    const report = () => {
      if (el.offsetWidth > 0 && el.offsetHeight > 0) reportIslandSize(el.offsetWidth, el.offsetHeight, kind);
    };
    report();
    const ro = new ResizeObserver(report);
    ro.observe(el);
    return () => ro.disconnect();
  }, [hidden, kind, ready]);

  // Nothing is drawn until the backend has sent its first state, so the empty starting state never flashes.
  if (!ready) return null;
  if (hidden) return <div ref={shape} data-testid="island-hidden" />;

  return (
    <div ref={shape} style={{ display: "flex", width: "fit-content", minWidth: 0 }} data-testid="island" data-view={kind}>
      {state.view.kind === "card" ? (
        <NoteCard state={state} send={send} />
      ) : state.view.kind === "panel" ? (
        <Panel state={state} send={send} />
      ) : (
        <Pill state={state} send={send} />
      )}
    </div>
  );
}
