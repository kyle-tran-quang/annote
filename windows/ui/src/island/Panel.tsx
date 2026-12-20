import { useEffect, useMemo, useRef, useState } from "react";
import type { KeyboardEvent, ReactNode } from "react";
import type { Command, ItemView, PanelTab } from "../appTypes.ts";
import { w } from "../words.ts";
import "./panel.css";
import { cancelEdit, canStepBack, formatCreated, parseSummary, useDraft, useFlash } from "./panelLogic.ts";
import type { SurfaceProps } from "./props.ts";

type Send = (cmd: Command) => void;

const TABS: PanelTab[] = ["timeline", "summary"];

/** A key press that belongs to a text being composed (an input method), not to the panel. */
function composing(e: KeyboardEvent): boolean {
  return e.nativeEvent.isComposing;
}

/**
 * The panel (Mac `PanelView.swift`): project, two tabs, a note field focused on open, the Timeline or the Summary, a footer.
 * It holds no rules. It draws `state` and sends Commands.
 */
export default function Panel({ state, send }: SurfaceProps) {
  const noteRef = useRef<HTMLInputElement>(null);
  const tabRefs = useRef<Record<PanelTab, HTMLButtonElement | null>>({ timeline: null, summary: null });
  const note = useDraft(state.panelDraft, (text) => send({ type: "setPanelDraft", text }));
  const wantsFocus = state.editingId === null && !state.namingProject;

  // The top field has the keyboard on open, and gets it back when a row edit or the project name field ends (as on the Mac).
  useEffect(() => {
    if (wantsFocus) noteRef.current?.focus();
  }, [wantsFocus]);

  const closeKeys = (e: KeyboardEvent) => {
    if (e.key !== "Escape" || e.defaultPrevented || composing(e)) return;
    e.preventDefault();
    if (state.editingId !== null) cancelEdit(send);
    else send({ type: "closePanel", keepText: false });
  };

  const tabKeys = (e: KeyboardEvent, i: number) => {
    const step = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0;
    const to = e.key === "Home" ? 0 : e.key === "End" ? TABS.length - 1 : step ? (i + step + TABS.length) % TABS.length : -1;
    if (to < 0) return;
    e.preventDefault();
    tabRefs.current[TABS[to]]?.focus();
    send({ type: "openPanel", tab: TABS[to] });
  };

  return (
    <div className="island-shape panel" data-testid="panel" onKeyDown={closeKeys}>
      <div className="panel-header">
        {state.namingProject ? (
          <ProjectNameField draft={state.projectDraft} send={send} />
        ) : (
          <ProjectMenu state={state} send={send} onChosen={() => noteRef.current?.focus()} />
        )}
        <div className="panel-tabs" role="tablist">
          {TABS.map((tab, i) => (
            <button
              key={tab}
              ref={(el) => {
                tabRefs.current[tab] = el;
              }}
              type="button"
              role="tab"
              id={`panel-tab-${tab}`}
              aria-selected={state.tab === tab}
              aria-controls="panel-tabpanel"
              tabIndex={state.tab === tab ? 0 : -1}
              className="panel-text-button"
              data-active={state.tab === tab}
              data-testid={`panel-tab-${tab}`}
              onClick={() => state.tab !== tab && send({ type: "openPanel", tab })}
              onKeyDown={(e) => tabKeys(e, i)}
            >
              {w(tab)}
            </button>
          ))}
        </div>
      </div>

      <div className="panel-field">
        <input
          ref={noteRef}
          className="panel-input"
          type="text"
          autoComplete="off"
          spellCheck={false}
          placeholder={w("placeholder")}
          aria-label={w("placeholder")}
          value={note.value}
          data-testid="panel-note"
          onChange={(e) => note.change(e.target.value)}
          onKeyDown={(e) => {
            if (e.key !== "Enter" || composing(e)) return;
            e.preventDefault();
            note.reset();
            send({ type: "submitPanelNote" });
          }}
        />
        <button
          type="button"
          className="panel-mic"
          data-testid="panel-mic"
          aria-label={w("island_mic_idle")}
          title={w("island_mic_idle")}
          onClick={() => noteRef.current?.focus()}
        >
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
            <path d="M12 1a3 3 0 0 0-3 3v8a3 3 0 0 0 6 0V4a3 3 0 0 0-3-3z" />
            <path d="M19 10v2a7 7 0 0 1-14 0v-2" />
            <line x1="12" y1="19" x2="12" y2="23" />
            <line x1="8" y1="23" x2="16" y2="23" />
          </svg>
        </button>
      </div>

      <div className="panel-body" role="tabpanel" id="panel-tabpanel" aria-labelledby={`panel-tab-${state.tab}`}>
        {state.tab === "timeline" ? <Timeline state={state} send={send} /> : <Summary state={state} send={send} />}
      </div>

      <div className="panel-footer">
        <button type="button" className="panel-text-button" data-testid="panel-close" onClick={() => send({ type: "closePanel", keepText: false })}>
          <span className="keycap" aria-hidden="true">
            {w("hint_empty_cap")}
          </span>
          {w("close")}
        </button>
      </div>
    </div>
  );
}

// MARK: header

function Chevron() {
  return <span className="panel-chevron" aria-hidden="true" />;
}

/** The project name with the list of projects and the New project entry. The list opens in the flow so the window grows with it. */
function ProjectMenu({ state, send, onChosen }: SurfaceProps & { onChosen: () => void }) {
  const [open, setOpen] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  const list = useRef<HTMLDivElement>(null);
  const items = () => Array.from(list.current?.querySelectorAll<HTMLButtonElement>("[role^='menuitem']") ?? []);

  useEffect(() => {
    if (!open) return;
    const all = items();
    (all.find((el) => el.getAttribute("aria-checked") === "true") ?? all[0])?.focus();
  }, [open]);

  const close = (focusButton: boolean) => {
    setOpen(false);
    if (focusButton) button.current?.focus();
  };

  const menuKeys = (e: KeyboardEvent) => {
    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      close(true);
      return;
    }
    const all = items();
    const at = all.indexOf(document.activeElement as HTMLButtonElement);
    const to = e.key === "ArrowDown" ? (at + 1) % all.length : e.key === "ArrowUp" ? (at - 1 + all.length) % all.length : e.key === "Home" ? 0 : e.key === "End" ? all.length - 1 : -1;
    if (to < 0) return;
    e.preventDefault();
    all[to]?.focus();
  };

  return (
    <div
      className="panel-project"
      onBlur={(e) => {
        if (open && !e.currentTarget.contains(e.relatedTarget as Node | null)) setOpen(false);
      }}
    >
      <button
        ref={button}
        type="button"
        className="panel-project-button"
        aria-haspopup="menu"
        aria-expanded={open}
        data-testid="panel-project-menu"
        onClick={() => setOpen((o) => !o)}
        onKeyDown={(e) => {
          if (e.key === "ArrowDown" && !open) {
            e.preventDefault();
            setOpen(true);
          }
        }}
      >
        <span className="panel-project-name">{state.activeName}</span>
        <Chevron />
      </button>
      {open && (
        <div ref={list} className="panel-menu" role="menu" onKeyDown={menuKeys}>
          {state.projects.map((p) => (
            <button
              key={p.id}
              type="button"
              role="menuitemradio"
              aria-checked={p.id === state.activeProject}
              tabIndex={-1}
              className="panel-menu-item"
              data-testid={`panel-project-${p.id}`}
              onClick={() => {
                send({ type: "setActive", project: p.id });
                close(false);
                onChosen();
              }}
            >
              {p.name}
            </button>
          ))}
          <button
            type="button"
            role="menuitem"
            tabIndex={-1}
            className="panel-menu-item panel-menu-new"
            data-testid="panel-new-project"
            onClick={() => {
              close(false);
              send({ type: "beginNewProject" });
            }}
          >
            {w("new_project")}
          </button>
        </div>
      )}
    </div>
  );
}

function ProjectNameField({ draft, send }: { draft: string; send: Send }) {
  const field = useDraft(draft, (text) => send({ type: "setProjectDraft", text }));
  const ref = useRef<HTMLInputElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <input
      ref={ref}
      className="panel-input panel-project-input"
      type="text"
      autoComplete="off"
      spellCheck={false}
      placeholder={w("new_project")}
      aria-label={w("new_project")}
      value={field.value}
      data-testid="panel-project-name"
      onChange={(e) => field.change(e.target.value)}
      onKeyDown={(e) => {
        if (composing(e)) return;
        if (e.key === "Enter") {
          e.preventDefault();
          send({ type: "submitNewProject" });
        } else if (e.key === "Escape") {
          e.preventDefault();
          e.stopPropagation();
          send({ type: "cancelNewProject" });
        }
      }}
    />
  );
}

// MARK: timeline

function Timeline({ state, send }: SurfaceProps) {
  const [flashed, flash] = useFlash();
  if (state.timeline.length === 0) {
    return (
      <p className="panel-empty" data-testid="panel-empty">
        {w("nothing_yet")}
      </p>
    );
  }
  return (
    <div className="panel-scroll">
      <ul className="panel-rows" role="list" aria-label={w("timeline")}>
        {state.timeline.map((item) =>
          state.editingId === item.id ? (
            <EditRow key={item.id} item={item} draft={state.editDraft} send={send} />
          ) : (
            <li key={item.id} className="panel-row">
              <button
                type="button"
                className="panel-row-open"
                data-testid={`panel-row-${item.id}`}
                onClick={() => send({ type: "openItem", id: item.id })}
              >
                <span className={item.hasNote ? "panel-row-note" : "panel-row-note panel-muted"}>{item.hasNote ? item.note : w("no_note")}</span>
                <RowMeta item={item} />
              </button>
              {!item.hasNote && (
                <button
                  type="button"
                  className="panel-text-button"
                  aria-label={`${w("add_note")} #${item.id}`}
                  data-testid={`panel-row-add-note-${item.id}`}
                  onClick={(e) => {
                    e.stopPropagation();
                    send({ type: "startEdit", id: item.id });
                  }}
                >
                  {w("add_note")}
                </button>
              )}
              <button
                type="button"
                className="panel-button"
                aria-label={`${flashed === `row${item.id}` ? w("copied") : w("copy")} #${item.id}`}
                data-testid={`panel-row-copy-${item.id}`}
                onClick={(e) => {
                  e.stopPropagation();
                  send({ type: "copyItem", id: item.id });
                  flash(`row${item.id}`);
                }}
              >
                {flashed === `row${item.id}` ? w("copied") : w("copy")}
              </button>
            </li>
          ),
        )}
      </ul>
    </div>
  );
}

/** `#101 Image: Screenshot of Slack` and the time. A Note's title is its note, so only its kind shows. */
function RowMeta({ item }: { item: ItemView }) {
  const what = item.kind === "Note" ? item.kind : `${item.kind}: ${item.title}`;
  return (
    <span className="panel-row-meta panel-muted">
      <span className="panel-row-what">{`#${item.id} ${what}`}</span>
      <time dateTime={new Date(item.created * 1000).toISOString()}>{formatCreated(item.created)}</time>
    </span>
  );
}

function EditRow({ item, draft, send }: { item: ItemView; draft: string; send: Send }) {
  const field = useDraft(draft, (text) => send({ type: "setEditDraft", text }));
  const ref = useRef<HTMLInputElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <li className="panel-row panel-row-editing">
      <div className="panel-row-edit-column">
        <input
          ref={ref}
          className="panel-input panel-edit-input"
          type="text"
          autoComplete="off"
          spellCheck={false}
          placeholder={w("placeholder")}
          aria-label={`${w("add_note")} #${item.id}`}
          value={field.value}
          data-testid={`panel-row-edit-${item.id}`}
          onChange={(e) => field.change(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter" && !composing(e)) {
              e.preventDefault();
              send({ type: "submitEdit" });
            }
          }}
        />
        <RowMeta item={item} />
      </div>
      <button type="button" className="panel-text-button" data-testid={`panel-row-cancel-${item.id}`} onClick={() => cancelEdit(send)}>
        {w("cancel")}
      </button>
      <button
        type="button"
        className="panel-button panel-prominent"
        disabled={field.value.trim() === ""}
        data-testid={`panel-row-save-${item.id}`}
        onClick={() => send({ type: "submitEdit" })}
      >
        {w("save")}
      </button>
    </li>
  );
}

// MARK: summary

function Summary({ state, send }: SurfaceProps) {
  const [flashed, flash] = useFlash();
  const lines = useMemo(() => parseSummary(state.summaryText, state.weekLabel, w("no_note_prefix")), [state.summaryText, state.weekLabel]);
  const hasNotes = lines.some((l) => l.kind === "heading");
  const open = (id: number) => send({ type: "openItem", id });

  let body: ReactNode;
  if (lines.length === 0) {
    body = (
      <p className="panel-empty" data-testid="panel-empty">
        {w("nothing_yet")}
      </p>
    );
  } else {
    body = (
      <div className="panel-scroll" data-testid="panel-summary">
        <div className="panel-summary-lines">
          {lines.map((line, i) => {
            switch (line.kind) {
              case "heading":
                return (
                  <h3 key={i} className="panel-heading">
                    {line.text}
                  </h3>
                );
              case "item":
                return (
                  <button key={i} type="button" className="panel-summary-item" data-testid={`panel-summary-item-${line.id}`} onClick={() => open(line.id)}>
                    {line.text}
                    <span className="panel-muted">{` #${line.id}`}</span>
                  </button>
                );
              case "noNote":
                return (
                  <p key={i} className="panel-summary-nonote panel-muted">
                    {line.parts.map((part, j) =>
                      typeof part === "number" ? (
                        <button key={j} type="button" className="panel-id" data-testid={`panel-summary-item-${part}`} onClick={() => open(part)}>
                          {`#${part}`}
                        </button>
                      ) : (
                        <span key={j}>{part}</span>
                      ),
                    )}
                  </p>
                );
              default:
                return (
                  <p key={i} className="panel-summary-text">
                    {line.text}
                  </p>
                );
            }
          })}
          {!hasNotes && <p className="panel-muted">{w("no_notes_yet")}</p>}
        </div>
      </div>
    );
  }

  return (
    <>
      <div className="panel-week">
        <span className="panel-week-label">{state.weekLabel}</span>
        <button
          type="button"
          className="panel-text-button"
          disabled={!canStepBack(state.timeline, state.weekOffset)}
          data-testid="panel-week-older"
          onClick={() => send({ type: "setWeekOffset", offset: state.weekOffset - 1 })}
        >
          {w("older_week")}
        </button>
        <button
          type="button"
          className="panel-text-button"
          disabled={state.weekOffset >= 0}
          data-testid="panel-week-newer"
          onClick={() => send({ type: "setWeekOffset", offset: state.weekOffset + 1 })}
        >
          {w("newer_week")}
        </button>
        <button
          type="button"
          className="panel-button"
          disabled={!hasNotes}
          data-testid="panel-summary-copy"
          onClick={() => {
            send({ type: "copySummary" });
            flash("summary");
          }}
        >
          {flashed === "summary" ? w("copied") : w("copy")}
        </button>
      </div>
      {body}
    </>
  );
}
