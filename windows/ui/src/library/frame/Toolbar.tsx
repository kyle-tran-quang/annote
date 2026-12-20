import { useEffect, useRef, useState } from "react";
import type { KeyboardEvent } from "react";
import type { LibProps } from "../props.ts";
import type { Mode } from "../libTypes.ts";
import ZoomControl from "../timeline/ZoomControl.tsx";
import { w } from "../../words.ts";

const MODES: { mode: Mode; word: string }[] = [
  { mode: "timeline", word: "timeline" },
  { mode: "themes", word: "library.themes" },
  { mode: "arrange", word: "library.arrange" },
];

/** True when the keyboard is in something the person types into, so a window key must leave it alone. */
function typingTarget(t: EventTarget | null): boolean {
  if (!(t instanceof HTMLElement)) return false;
  return t.isContentEditable || t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.tagName === "SELECT";
}

/**
 * The top bar. Owner: the frame agent. Holds no rules: each control sends one frame command and the model decides.
 *   sidebar toggle                      always
 *   Back                                while an item is open (hidden while the picture editor is up: its own close is the way out)
 *   mode switch, project settings       only with a project in view (`setMode` refuses otherwise)
 *   ZoomControl (timeline area)         timeline mode, a project in view, on the list (not an item, not a settings page)
 *   search                              always. Ctrl+F focuses it, Esc clears it, a word typed on Settings goes back to the items (as on the Mac)
 *   notice                              `frame.notice`, a live region
 * Window keys: Ctrl+F, and Esc to leave an open item when no text box has the keyboard. Ctrl+A and Ctrl+Z are not taken here.
 */
export default function Toolbar(props: LibProps) {
  const { state, send } = props;
  const { frame } = state;
  const inputRef = useRef<HTMLInputElement>(null);
  const [draft, setDraft] = useState(frame.query);

  // The model clears the query when an item opens from elsewhere. Follow it, but never while the person is typing in the field.
  useEffect(() => {
    if (document.activeElement !== inputRef.current) setDraft(frame.query);
  }, [frame.query]);

  const hasProject = frame.project !== null;
  const onList = frame.page === "library" && frame.selected === null;
  const editing = state.editor.open;
  const showBack = frame.selected !== null && !editing;

  // Window keys. Read through a ref so the listener is added once.
  const latest = useRef({ frame, editing, send });
  latest.current = { frame, editing, send };
  useEffect(() => {
    const onKey = (e: globalThis.KeyboardEvent) => {
      if (e.defaultPrevented) return;
      if (e.ctrlKey && !e.shiftKey && !e.altKey && !e.metaKey && e.key.toLowerCase() === "f") {
        e.preventDefault();
        inputRef.current?.focus();
        inputRef.current?.select();
        return;
      }
      const cur = latest.current;
      if (e.key === "Escape" && !e.ctrlKey && !e.altKey && !e.metaKey && cur.frame.selected !== null && cur.frame.page === "library" && !cur.editing && !typingTarget(e.target)) {
        e.preventDefault();
        cur.send({ area: "frame", op: "selectItem", id: null });
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  const onSearchChange = (text: string) => {
    setDraft(text);
    send({ area: "frame", op: "setQuery", text });
    if (text !== "" && frame.page === "settings") send({ area: "frame", op: "leaveSettings" });
  };

  const onSearchKey = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key !== "Escape") return;
    e.preventDefault();
    if (draft !== "") {
      e.stopPropagation();
      setDraft("");
      send({ area: "frame", op: "setQuery", text: "" });
    } else {
      // Nothing to clear: give the keyboard back, so the next Esc can leave an open item.
      e.currentTarget.blur();
    }
  };

  return (
    <header className="lib-frame-toolbar" data-testid="lib-frame-toolbar">
      <button
        type="button"
        className="lib-frame-btn lib-frame-icon-btn"
        aria-label={w("library.sidebar")}
        title={w("library.sidebar")}
        aria-pressed={frame.sidebar}
        data-testid="lib-frame-sidebar-toggle"
        onClick={() => send({ area: "frame", op: "setSidebar", visible: !frame.sidebar })}
      >
        <span className="lib-frame-sidebar-icon" aria-hidden="true" />
      </button>

      {showBack && (
        <button type="button" className="lib-frame-btn lib-frame-back" data-testid="lib-frame-back" onClick={() => send({ area: "frame", op: "selectItem", id: null })}>
          <span className="lib-frame-chevron" aria-hidden="true" />
          {w("library.back")}
        </button>
      )}

      {hasProject && onList && (
        <div className="lib-frame-modes" data-testid="lib-frame-modes">
          {MODES.map((m) => (
            <button
              key={m.mode}
              type="button"
              className="lib-frame-btn lib-frame-mode"
              aria-pressed={frame.mode === m.mode}
              data-testid={`lib-frame-mode-${m.mode}`}
              onClick={() => send({ area: "frame", op: "setMode", mode: m.mode })}
            >
              {w(m.word)}
            </button>
          ))}
        </div>
      )}

      {hasProject && onList && frame.mode === "timeline" && (
        <div className="lib-frame-zoom" data-testid="lib-frame-zoom">
          <ZoomControl {...props} />
        </div>
      )}

      <div className="lib-frame-notice" role="status" data-testid="lib-frame-notice">
        {frame.notice}
      </div>

      {hasProject && onList && (
        <button
          type="button"
          className="lib-frame-btn lib-frame-project-settings"
          data-testid="lib-frame-project-settings"
          onClick={() => send({ area: "frame", op: "showProjectSettings" })}
        >
          {w("library.project_settings")}
        </button>
      )}

      <input
        ref={inputRef}
        type="text"
        role="searchbox"
        className="lib-frame-search"
        placeholder={w("library.search")}
        aria-label={w("library.search")}
        value={draft}
        data-testid="lib-frame-search"
        onChange={(e) => onSearchChange(e.target.value)}
        onKeyDown={onSearchKey}
      />
    </header>
  );
}
