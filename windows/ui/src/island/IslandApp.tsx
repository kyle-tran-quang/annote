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
  const { state, send } = useAppState();
  const shape = useRef<HTMLDivElement>(null);

  useEffect(() => {
    document.documentElement.classList.add("island");
  }, []);

  useEffect(() => {
    const el = shape.current;
    if (!el) return;
    const report = () => reportIslandSize(el.offsetWidth, el.offsetHeight);
    report();
    const ro = new ResizeObserver(report);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  if (state.hidden) return <div ref={shape} data-testid="island-hidden" />;

  return (
    <div ref={shape} style={{ display: "inline-block", minWidth: 0 }} data-testid="island" data-view={state.view.kind}>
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
