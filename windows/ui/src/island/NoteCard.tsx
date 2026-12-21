import { useEffect, useRef, useState } from "react";
import "./noteCard.css";
import { fileSrc } from "../appBridge.ts";
import { w } from "../words.ts";
import type { SurfaceProps } from "./props.ts";

type MenuKind = "save" | "project";
type Restore = "trigger" | "note" | "none";

const ITEM_SELECTOR = "[role^='menuitem']";

/** Arrow keys, Home and End move between the items of an open menu. */
function moveInMenu(e: React.KeyboardEvent<HTMLElement>) {
  const items = Array.from(e.currentTarget.querySelectorAll<HTMLElement>(ITEM_SELECTOR));
  if (items.length === 0) return;
  const at = items.indexOf(document.activeElement as HTMLElement);
  let next = -1;
  if (e.key === "ArrowDown") next = at < 0 ? 0 : (at + 1) % items.length;
  else if (e.key === "ArrowUp") next = at < 0 ? items.length - 1 : (at - 1 + items.length) % items.length;
  else if (e.key === "Home") next = 0;
  else if (e.key === "End") next = items.length - 1;
  if (next < 0) return;
  e.preventDefault();
  items[next].focus();
}

/**
 * The note card (island view `card`). Holds no rules: it draws `UiState` and sends `Command`s. The item is already saved when it opens.
 * Keys (only while the page has the keyboard): Return saves, Ctrl+Return saves and copies, Esc skips, Shift+Return is a new line.
 */
export default function NoteCard({ state, send }: SurfaceProps) {
  const item = state.cardItem;
  const hasKeyboard = state.cardHasKeyboard;
  const naming = state.namingProject;

  // The text is mirrored locally so a reply from the backend never moves the caret while typing. It is the backend's `draft` on open.
  const [text, setText] = useState(state.draft);
  const [projectText, setProjectText] = useState(state.projectDraft);
  const [menu, setMenu] = useState<MenuKind | null>(null);

  const noteRef = useRef<HTMLTextAreaElement>(null);
  const saveTrigger = useRef<HTMLButtonElement>(null);
  const projectTrigger = useRef<HTMLButtonElement>(null);
  const saveRoot = useRef<HTMLDivElement>(null);
  const projectRoot = useRef<HTMLDivElement>(null);
  const hadProjectFocus = useRef(false);

  const focusNote = () => {
    const el = noteRef.current;
    if (!el) return;
    el.focus({ preventScroll: true });
    el.setSelectionRange(el.value.length, el.value.length);
  };

  const closeMenu = (restore: Restore) => {
    const was = menu;
    setMenu(null);
    if (restore === "trigger") (was === "project" ? projectTrigger : saveTrigger).current?.focus();
    else if (restore === "note") {
      if (hasKeyboard) focusNote();
      else (was === "project" ? projectTrigger : saveTrigger).current?.focus();
    }
  };

  // Arrow keys move in the menu. Tab closes it and puts focus on its trigger first, so Tab goes on from the trigger.
  const menuKeys = (e: React.KeyboardEvent<HTMLElement>) => {
    if (e.key === "Tab") closeMenu("trigger");
    else moveInMenu(e);
  };

  // The latest values for the listeners below, which are attached once.
  const live = useRef({ state, menu, closeMenu, send, focusNote });
  live.current = { state, menu, closeMenu, send, focusNote };

  // A different item starts from the backend's draft, with no menu left open from the last one.
  useEffect(() => {
    setText(state.draft);
    setMenu(null);
  }, [item?.id]);

  // The note field takes the keyboard when the card has it and nothing else (the name field, a menu) is using it.
  useEffect(() => {
    if (hasKeyboard && !naming && menu === null) focusNote();
  }, [hasKeyboard, naming]);

  useEffect(() => {
    if (naming) {
      hadProjectFocus.current = false;
      setProjectText(state.projectDraft);
    }
  }, [naming]);

  // The window becomes active a moment after the page is drawn. Ask for the focus again then, if nothing else holds it.
  useEffect(() => {
    const onFocus = () => {
      const s = live.current;
      const idle = document.activeElement === null || document.activeElement === document.body;
      if (idle && s.state.cardHasKeyboard && !s.state.namingProject && s.menu === null) s.focusNote();
    };
    window.addEventListener("focus", onFocus);
    return () => window.removeEventListener("focus", onFocus);
  }, []);

  // An open menu takes focus on its first item, and closes on a click outside it.
  useEffect(() => {
    if (menu === null) return;
    const root = (menu === "project" ? projectRoot : saveRoot).current;
    const items = root?.querySelectorAll<HTMLElement>(ITEM_SELECTOR);
    const current = root?.querySelector<HTMLElement>("[aria-checked='true']");
    (current ?? items?.[0])?.focus();
    const onDown = (e: PointerEvent) => {
      if (root && e.target instanceof Node && root.contains(e.target)) return;
      live.current.closeMenu("none");
    };
    document.addEventListener("pointerdown", onDown, true);
    return () => document.removeEventListener("pointerdown", onDown, true);
  }, [menu]);

  // The card's keys. Only these are taken; every other key is left alone.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const s = live.current;
      if (e.isComposing) return;
      const target = e.target instanceof HTMLElement ? e.target : null;
      if (e.key === "Escape") {
        // The first Esc closes a menu only, the next closes the name field, the next skips the note.
        if (s.menu !== null) {
          e.preventDefault();
          s.closeMenu("trigger");
        } else if (s.state.namingProject) {
          e.preventDefault();
          s.send({ type: "cancelNewProject" });
        } else if (s.state.cardHasKeyboard) {
          e.preventDefault();
          s.send({ type: "closeCard", mode: "skip" });
        }
        return;
      }
      if (e.key !== "Enter" || !s.state.cardHasKeyboard) return;
      if (target?.dataset.role === "project-field") return; // its own handler
      if (e.ctrlKey || e.metaKey) {
        e.preventDefault();
        s.send({ type: "saveAndCopyCard" });
        return;
      }
      if (e.shiftKey || e.altKey) return; // Shift+Return is a new line
      if (target?.closest("button, [role^='menuitem']")) return; // a focused button acts on Return itself
      e.preventDefault();
      s.send({ type: "closeCard", mode: "save" });
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  const typing = text.trim() !== "";
  const projectName = state.projects.find((p) => p.id === item?.project)?.name ?? state.activeName;

  const onNoteChange = (value: string) => {
    setText(value);
    send({ type: "setDraft", text: value });
  };

  const onProjectChange = (value: string) => {
    setProjectText(value);
    send({ type: "setProjectDraft", text: value });
  };

  const hint = () => {
    if (state.cardStatus !== null) return null;
    if (!hasKeyboard) {
      return (
        <span className="note-card-hint" data-testid="card-hint">
          {w("click_to_type")}
        </span>
      );
    }
    if (typing) {
      return (
        <span className="note-card-hint" data-testid="card-hint">
          <span className="keycap">{w("hint_typing_cap")}</span>
          <span>{w("hint_typing")}</span>
        </span>
      );
    }
    // Clicking "esc to dismiss" does what Esc does: skip the note, keep the item.
    return (
      <button type="button" className="note-card-hint note-card-hint-button" data-testid="card-hint" onClick={() => send({ type: "closeCard", mode: "skip" })}>
        <span className="keycap">{w("hint_empty_cap")}</span>
        <span>{w("hint_empty")}</span>
      </button>
    );
  };

  return (
    <div className="island-shape note-card" data-testid="card" data-project-menu={menu === "project" ? "open" : undefined}>
      <div className="note-card-header" data-testid="card-header">
        <span className="note-card-saved">{w("saved_to_prefix")}</span>
        {naming ? (
          <input
            className="note-card-name-field"
            data-role="project-field"
            data-testid="card-new-project"
            type="text"
            autoFocus
            value={projectText}
            placeholder={w("new_project")}
            aria-label={w("new_project")}
            onChange={(e) => onProjectChange(e.target.value)}
            onFocus={() => {
              hadProjectFocus.current = true;
            }}
            onBlur={() => {
              if (hadProjectFocus.current && projectText.trim() === "") send({ type: "cancelNewProject" });
            }}
            onKeyDown={(e) => {
              if (e.key === "Enter" && !e.nativeEvent.isComposing) {
                e.preventDefault();
                send({ type: "submitNewProject" });
              }
            }}
          />
        ) : (
          <div className="note-card-menu-root note-card-project-root" ref={projectRoot}>
            <button
              type="button"
              ref={projectTrigger}
              className="note-card-project"
              data-testid="card-project"
              aria-haspopup="menu"
              aria-expanded={menu === "project"}
              onClick={() => (menu === "project" ? closeMenu("none") : setMenu("project"))}
            >
              <span className="note-card-project-name">{projectName}</span>
              <span className="note-card-chevron" aria-hidden="true" />
            </button>
            {menu === "project" ? (
              <div className="note-card-popup note-card-popup-project" role="menu" aria-label={w("saved_to_prefix")} onKeyDown={menuKeys}>
                <div className="note-card-popup-list">
                  {state.projects.map((p) => (
                    <button
                      key={p.id}
                      type="button"
                      role="menuitemradio"
                      aria-checked={p.id === item?.project}
                      tabIndex={-1}
                      className="note-card-menu-item"
                      onClick={() => {
                        send({ type: "moveCardItem", project: p.id });
                        closeMenu("trigger");
                      }}
                    >
                      {p.name}
                    </button>
                  ))}
                </div>
                <div className="note-card-popup-rule" role="separator" />
                <button
                  type="button"
                  role="menuitem"
                  tabIndex={-1}
                  className="note-card-menu-item"
                  onClick={() => {
                    send({ type: "beginNewProject" });
                    closeMenu("none");
                  }}
                >
                  {w("new_project")}
                </button>
              </div>
            ) : null}
          </div>
        )}
      </div>

      {item?.imagePath ? (
        <button
          type="button"
          className="note-card-picture"
          data-testid="card-picture"
          aria-label={w("copy_image_label")}
          onClick={() => send({ type: "copyCardImage" })}
        >
          <img src={fileSrc(item.imagePath)} alt="" draggable={false} />
          <span className="note-card-picture-label" aria-hidden="true">
            {w("copy_image_label")}
          </span>
        </button>
      ) : null}

      <div className="note-card-note-box">
        <textarea
          ref={noteRef}
          className="note-card-note"
          data-testid="card-note"
          rows={2}
          value={text}
          placeholder={w("placeholder")}
          aria-label={w("placeholder")}
          readOnly={!hasKeyboard}
          tabIndex={hasKeyboard ? 0 : -1}
          onClick={() => {
            if (!hasKeyboard) send({ type: "cardClicked" });
          }}
          onChange={(e) => onNoteChange(e.target.value)}
        />
        <button
          type="button"
          className="note-card-mic"
          data-testid="card-mic"
          aria-label={w("island_mic_idle")}
          title={w("island_mic_idle")}
          onClick={() => {
            // With the keyboard, the note field keeps it, so Return still saves. Without it, the click asks the backend for it.
            if (hasKeyboard) focusNote();
            else send({ type: "cardClicked" });
          }}
        >
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
            <path d="M12 1a3 3 0 0 0-3 3v8a3 3 0 0 0 6 0V4a3 3 0 0 0-3-3z" />
            <path d="M19 10v2a7 7 0 0 1-14 0v-2" />
            <line x1="12" y1="19" x2="12" y2="23" />
            <line x1="8" y1="23" x2="16" y2="23" />
          </svg>
        </button>
      </div>

      <div className="note-card-hint-row">
        <span className="note-card-status" role="status" aria-live="polite" data-testid="card-status">
          {state.cardStatus ?? ""}
        </span>
        {hint()}
      </div>

      <div className="note-card-actions">
        <button type="button" className="note-card-delete" data-testid="card-delete" onClick={() => send({ type: "deleteCardItem" })}>
          {w("delete")}
        </button>
        <div className="note-card-split">
          <button type="button" className="note-card-save" data-testid="card-save" onClick={() => send({ type: "closeCard", mode: "save" })}>
            {w("save")}
          </button>
          <span className="note-card-split-rule" aria-hidden="true" />
          <div className="note-card-menu-root" ref={saveRoot}>
            <button
              type="button"
              ref={saveTrigger}
              className="note-card-save-menu"
              data-testid="card-save-menu"
              aria-label={w("save_options")}
              aria-haspopup="menu"
              aria-expanded={menu === "save"}
              onClick={() => (menu === "save" ? closeMenu("none") : setMenu("save"))}
            >
              <span className="note-card-chevron" aria-hidden="true" />
            </button>
            {menu === "save" ? (
              <div className="note-card-popup note-card-popup-save" role="menu" aria-label={w("save_options")} onKeyDown={menuKeys}>
                <button
                  type="button"
                  role="menuitem"
                  tabIndex={-1}
                  className="note-card-menu-item"
                  data-testid="card-save-and-copy"
                  onClick={() => {
                    send({ type: "saveAndCopyCard" });
                    closeMenu("none");
                  }}
                >
                  {w("save_and_copy")}
                </button>
                <button
                  type="button"
                  role="menuitem"
                  tabIndex={-1}
                  className="note-card-menu-item"
                  data-testid="card-copy-only"
                  onClick={() => {
                    send({ type: "copyCardOnly" });
                    closeMenu("note");
                  }}
                >
                  {w("copy_only")}
                </button>
              </div>
            ) : null}
          </div>
        </div>
      </div>
    </div>
  );
}
