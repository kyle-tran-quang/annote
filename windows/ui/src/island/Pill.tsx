import type { ReactNode } from "react";
import type { Command, IslandError, UiState } from "../appTypes.ts";
import { t, w } from "../words.ts";
import type { SurfaceProps } from "./props.ts";
import "./pill.css";

/**
 * The small island states: collapsed, peek, selecting, error, confirm, nudge and undo.
 * Holds no rules. It draws `state.view` and sends commands, as Sources/AnnoteApp/Island/IslandViews.swift does.
 * Every root is a single element that sizes itself, because IslandApp measures it to size the window.
 */

/** The collapsed pill shows at most four words (AGENTS.md collapsed budget). The project name is the only thing in it. */
function collapsedName(title: string): string {
  return title.split(/\s+/).filter(Boolean).slice(0, 4).join(" ");
}

/** How long, in the island's words, as `nudge::ago` says it: minutes up to 89, then whole hours. The units come from the core. */
function ago(minutes: number): string {
  if (minutes < 90) return t(minutes === 1 ? "ago_minute" : "ago_minutes", String(minutes));
  return t("ago_hours", String(Math.round(minutes / 60)));
}

function Caps({ caps }: { caps: string[] }) {
  return (
    <>
      {caps.map((c, i) => (
        <kbd key={i} className="keycap">
          {c}
        </kbd>
      ))}
    </>
  );
}

function ToastShape({
  testid,
  role,
  className,
  children,
}: {
  testid: string;
  role?: "status";
  className: string;
  children: ReactNode;
}) {
  return (
    <div className={`island-shape pill ${className}`} data-testid={testid} role={role}>
      {children}
    </div>
  );
}

function Collapsed({ state, send }: SurfaceProps) {
  const name = collapsedName(state.activeName);
  const enter = () => send({ type: "pointerEntered" });
  const leave = () => send({ type: "pointerLeft" });
  // With notch gestures off the collapsed island is not a button: no click, no hint, no button role.
  if (!state.notchGestures) {
    return (
      <div
        className="island-shape pill pill-collapsed"
        data-testid="pill-collapsed"
        onPointerEnter={enter}
        onPointerLeave={leave}
      >
        <span className="pill-name">{name}</span>
      </div>
    );
  }
  return (
    <button
      type="button"
      className="island-shape pill pill-collapsed pill-whole"
      data-testid="pill-collapsed"
      aria-label={name === "" ? w("click_to_open") : `${name}, ${w("click_to_open")}`}
      onPointerEnter={enter}
      onPointerLeave={leave}
      onClick={() => send({ type: "clickIsland" })}
    >
      <span className="pill-name">{name}</span>
    </button>
  );
}

/** Hover: the project, how to open, and what the hotkey saves right now. The whole state is one button that opens the panel. */
function Peek({ state, send }: SurfaceProps) {
  return (
    <button
      type="button"
      className="island-shape pill pill-peek pill-whole"
      data-testid="pill-peek"
      onPointerEnter={() => send({ type: "pointerEntered" })}
      onPointerLeave={() => send({ type: "pointerLeft" })}
      onClick={() => send({ type: "clickIsland" })}
    >
      <span className="pill-peek-head">
        <span className="pill-project">{state.activeName}</span>
        <span className="pill-hint">{w("click_to_open")}</span>
      </span>
      <span className="pill-peek-row">
        <Caps caps={state.hotkeyCaps} />
        <span className="pill-does">
          {w("saves")} {state.doesNow}
        </span>
      </span>
    </button>
  );
}

function Selecting() {
  return (
    <ToastShape testid="pill-selecting" className="pill-toast pill-selecting">
      <span className="pill-line">{w("drag_or_click")}</span>
    </ToastShape>
  );
}

function Confirm({ text }: { text: string }) {
  return (
    <ToastShape testid="pill-confirm" role="status" className="pill-toast pill-confirm">
      <span className="pill-line">{text}</span>
    </ToastShape>
  );
}

function Undo({ text, send }: { text: string; send: (cmd: Command) => void }) {
  return (
    <div className="island-shape pill pill-toast pill-undo" data-testid="pill-undo">
      <span className="pill-line">{text}</span>
      <button type="button" className="pill-button" data-testid="pill-undo-button" onClick={() => send({ type: "undoFromIsland" })}>
        {w("undo")}
      </button>
    </div>
  );
}

/** The problem, the fix, and Dismiss. Errors stay until dismissed or acted on. */
function ErrorView({ error, send }: { error: IslandError; send: (cmd: Command) => void }) {
  return (
    <div className="island-shape pill pill-card pill-error" data-testid="pill-error" role="alert">
      <p className="pill-text">{error.text}</p>
      <div className="pill-actions">
        {error.fix !== null && (
          <button
            type="button"
            className="pill-button pill-button-prominent"
            data-testid="pill-error-fix"
            onClick={() => send({ type: "errorFix" })}
          >
            {error.fix}
          </button>
        )}
        <button type="button" className="pill-button" data-testid="pill-error-dismiss" onClick={() => send({ type: "dismissError" })}>
          {w("dismiss")}
        </button>
      </div>
    </div>
  );
}

/** The nudge: how much work since the last save, the shortcut that saves, and Dismiss. No Snooze, no focus taken. */
function Nudge({ minutes, state, send }: { minutes: number; state: UiState; send: (cmd: Command) => void }) {
  return (
    <div className="island-shape pill pill-card pill-nudge" data-testid="pill-nudge">
      <p className="pill-text">{t("nudge_line", ago(minutes))}</p>
      <div className="pill-actions pill-actions-nudge">
        <Caps caps={state.hotkeyCaps} />
        <span className="pill-does">{w("nudge_do")}</span>
        <button type="button" className="pill-button" data-testid="pill-nudge-dismiss" onClick={() => send({ type: "dismissNudge" })}>
          {w("dismiss")}
        </button>
      </div>
    </div>
  );
}

export default function Pill({ state, send }: SurfaceProps) {
  const v = state.view;
  switch (v.kind) {
    case "collapsed":
      return <Collapsed state={state} send={send} />;
    case "peek":
      return <Peek state={state} send={send} />;
    case "selecting":
      return <Selecting />;
    case "error":
      return <ErrorView error={v.value} send={send} />;
    case "confirm":
      return <Confirm text={v.value} />;
    case "nudge":
      return <Nudge minutes={v.value} state={state} send={send} />;
    case "undo":
      return <Undo text={v.value} send={send} />;
    default:
      return null;
  }
}
