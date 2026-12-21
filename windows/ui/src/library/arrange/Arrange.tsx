import { useEffect, useRef, useState } from "react";
import type { KeyboardEvent, PointerEvent } from "react";
import type { LibProps } from "../props.ts";
import { itemById } from "../libTypes.ts";
import type { LibItem } from "../libTypes.ts";
import type { Cmd, Row } from "./types.ts";
import { fileSrc } from "../../appBridge.ts";
import { itemCount, t, w } from "../../words.ts";
import "./arrange.css";

/** An item with no title is named by its kind, so a row is never blank (Swift `LibraryGrouping.title`). */
function itemTitle(it: LibItem): string {
  return it.title.trim() === "" ? it.kind : it.title;
}

/** The picture of a row, or its kind when it has none or fails to load. */
function Pic({ item }: { item: LibItem }) {
  const [failed, setFailed] = useState<string | null>(null);
  if (item.imagePath && failed !== item.imagePath) {
    const path = item.imagePath;
    return <img className="lib-arrange-pic" src={fileSrc(path)} alt="" loading="lazy" draggable={false} onError={() => setFailed(path)} />;
  }
  return <span className="lib-arrange-pic lib-arrange-pic-none">{item.kind}</span>;
}

/** What a drag was picked up from, and where it would land now. */
type Drag = { from: { kind: "story"; index: number } | { kind: "unplaced"; id: number }; over: Over | null };
type Over = { zone: "row"; index: number; after: boolean } | { zone: "empty" } | { zone: "notPlaced" };

const DRAG_START_PX = 4;

/**
 * Arrange (PRD 5.13). Owner: the arrange agent. Holds no rules: it draws `state.arrange` and sends `{ area: "arrange", op }`.
 * The story (sections and items) is on top, "Not placed" items under a divider. A row moves by drag (pointer events), by Alt+Up and
 * Alt+Down on a focused row, and by its own buttons. Arrow keys move the focus between rows. Moves are announced in a live region.
 */
export default function Arrange({ state, send }: LibProps) {
  const a = state.arrange;
  const ro = a.readOnly;
  const cmd = (c: Cmd) => send({ area: "arrange", ...c });

  const [drag, setDrag] = useState<Drag | null>(null);
  const [said, setSaid] = useState("");
  const [addText, setAddText] = useState("");
  const [renameText, setRenameText] = useState("");
  const [invalid, setInvalid] = useState(false);
  const [showCopied, setShowCopied] = useState(false);
  const [titleText, setTitleText] = useState(a.title);
  const listRef = useRef<HTMLUListElement>(null);
  const keyMoved = useRef(false);
  const swallowClick = useRef(false);
  const copiedSeen = useRef(a.copied);

  const label = (id: number) => {
    const it = itemById(state, id);
    return it ? `#${id} ${itemTitle(it)}` : `#${id}`;
  };
  const rowLabel = (r: Row) => (r.kind === "section" ? r.text : label(r.id));

  // The title follows the model unless the person is typing in it.
  useEffect(() => {
    setTitleText(a.title);
  }, [a.title]);

  // Copy outline says "Copied" for a moment, as the Mac button does.
  useEffect(() => {
    if (a.copied === copiedSeen.current) return;
    copiedSeen.current = a.copied;
    setShowCopied(true);
    const h = window.setTimeout(() => setShowCopied(false), 1400);
    return () => window.clearTimeout(h);
  }, [a.copied]);

  // A move by keyboard puts the row somewhere else in the list: the keyboard goes with it.
  useEffect(() => {
    if (!keyMoved.current) return;
    keyMoved.current = false;
    if (a.selected === null) return;
    listRef.current?.querySelector<HTMLElement>(`[data-index="${a.selected}"]`)?.focus();
  }, [a.rows, a.selected]);

  // A section title being edited, or the Add section field, closes a refusal.
  useEffect(() => {
    setInvalid(false);
    setRenameText(a.editing !== null && a.rows[a.editing]?.kind === "section" ? (a.rows[a.editing] as Extract<Row, { kind: "section" }>).text : "");
  }, [a.editing, a.adding]);

  const count = a.rows.length;
  const empty = count === 0;

  // MARK: moves

  const moveBy = (index: number, by: number) => {
    if (ro) return;
    const to = Math.min(Math.max(index + by, 0), count - 1);
    if (to === index) return;
    const r = a.rows[index];
    if (!r) return;
    setSaid(`${w(by < 0 ? "library.move_up" : "library.move_down")} ${rowLabel(r)}`);
    cmd({ op: "move", from: index, to });
  };
  const place = (id: number, at?: number) => {
    setSaid(`${w("library.add_to_story")} ${label(id)}`);
    cmd({ op: "place", id, at: at ?? null });
  };
  const removeRow = (index: number) => {
    const r = a.rows[index];
    if (!r) return;
    setSaid(r.kind === "item" ? t("lib.removed_number", r.id) : t("lib.removed_name", r.text));
    cmd({ op: "remove", index });
  };

  const onRowKey = (e: KeyboardEvent<HTMLElement>, index: number) => {
    if (e.target !== e.currentTarget) return;
    if (e.altKey && (e.key === "ArrowUp" || e.key === "ArrowDown")) {
      e.preventDefault();
      keyMoved.current = true;
      moveBy(index, e.key === "ArrowUp" ? -1 : 1);
      return;
    }
    if (!e.altKey && !e.ctrlKey && !e.metaKey && (e.key === "ArrowUp" || e.key === "ArrowDown")) {
      e.preventDefault();
      const next = Math.min(Math.max(index + (e.key === "ArrowUp" ? -1 : 1), 0), count - 1);
      listRef.current?.querySelector<HTMLElement>(`[data-index="${next}"]`)?.focus();
    } else if (!e.altKey && !e.ctrlKey && !e.metaKey && (e.key === "Delete" || e.key === "Backspace")) {
      e.preventDefault();
      removeRow(index);
    }
  };

  // MARK: drag (pointer events)

  const overAt = (x: number, y: number): Over | null => {
    const el = document.elementFromPoint(x, y)?.closest<HTMLElement>("[data-drop]");
    if (!el) return null;
    if (el.dataset.drop === "row") {
      const box = el.getBoundingClientRect();
      return { zone: "row", index: Number(el.dataset.index), after: y > box.top + box.height / 2 };
    }
    return { zone: el.dataset.drop === "empty" ? "empty" : "notPlaced" };
  };

  const drop = (d: Drag) => {
    const o = d.over;
    if (!o || ro) return;
    if (d.from.kind === "unplaced") {
      if (o.zone === "empty") place(d.from.id, 0);
      else if (o.zone === "row") place(d.from.id, o.index + (o.after ? 1 : 0));
      return;
    }
    const from = d.from.index;
    const r = a.rows[from];
    if (!r) return;
    if (r.kind === "section") {
      if (o.zone === "row") {
        setSaid(`${w(o.index < from ? "library.move_up" : "library.move_down")} ${r.text}`);
        cmd({ op: "moveSection", from, row: o.index, after: o.after });
      }
      return;
    }
    if (o.zone === "notPlaced") removeRow(from);
    else if (o.zone === "row") {
      const at = o.index + (o.after ? 1 : 0);
      // The item is taken out first, so a target below it shifts up by one.
      const to = from < at ? at - 1 : at;
      if (to !== from) {
        setSaid(`${w(to < from ? "library.move_up" : "library.move_down")} ${label(r.id)}`);
        cmd({ op: "move", from, to });
      }
    }
  };

  const startDrag = (e: PointerEvent<HTMLElement>, from: Drag["from"]) => {
    if (ro || e.button !== 0 || (e.target as HTMLElement).closest("[data-nodrag]")) return;
    const x0 = e.clientX;
    const y0 = e.clientY;
    let live: Drag | null = null;
    const move = (m: globalThis.PointerEvent) => {
      if (!live && Math.hypot(m.clientX - x0, m.clientY - y0) < DRAG_START_PX) return;
      live = { from, over: overAt(m.clientX, m.clientY) };
      setDrag(live);
    };
    const end = (u: globalThis.PointerEvent) => {
      document.removeEventListener("pointermove", move);
      document.removeEventListener("pointerup", end);
      document.removeEventListener("pointercancel", end);
      if (live) {
        // The click that follows a drag is not a click on the row.
        swallowClick.current = true;
        window.setTimeout(() => (swallowClick.current = false), 0);
        if (u.type === "pointerup") drop({ from, over: overAt(u.clientX, u.clientY) });
      }
      setDrag(null);
    };
    document.addEventListener("pointermove", move);
    document.addEventListener("pointerup", end);
    document.addEventListener("pointercancel", end);
  };

  // MARK: parts

  const lineAt = (index: number, after: boolean) => {
    const on = drag?.over?.zone === "row" && drag.over.index === index && drag.over.after === after;
    return `lib-arrange-line ${after ? "lib-arrange-line-after" : "lib-arrange-line-before"}${on ? " lib-arrange-line-on" : ""}`;
  };
  const isDragged = (from: Drag["from"]) =>
    drag !== null && drag.from.kind === from.kind && (from.kind === "story" ? (drag.from as { index: number }).index === from.index : (drag.from as { id: number }).id === (from as { id: number }).id);

  const iconButton = (name: string, glyph: "up" | "down" | "minus", onClick: () => void, disabled: boolean, testid: string) => (
    <button type="button" className="lib-arrange-icon" data-nodrag="" aria-label={name} title={name} disabled={disabled} onClick={onClick} data-testid={testid}>
      <span className={`lib-arrange-glyph lib-arrange-glyph-${glyph}`} aria-hidden="true" />
    </button>
  );

  const picture = (it: LibItem) => <Pic item={it} />;

  const itemBody = (it: LibItem) => (
    <button
      type="button"
      className="lib-arrange-open"
      onClickCapture={(e) => {
        if (swallowClick.current) e.stopPropagation();
      }}
      onClick={() => send({ area: "frame", op: "selectItem", id: it.id })}
      data-testid={`lib-arrange-open-${it.id}`}
    >
      {picture(it)}
      <span className="lib-arrange-words">
        <span className="lib-arrange-name">
          <span className="lib-arrange-num">#{it.id}</span> {itemTitle(it)}
        </span>
        <span className={it.hasNote ? "lib-arrange-note" : "lib-arrange-note lib-arrange-note-none"}>{it.hasNote ? it.note : w("no_note")}</span>
      </span>
    </button>
  );

  const storyRow = (r: Row) => {
    const i = r.index;
    const focusable = (a.selected ?? 0) === i;
    const common = {
      "data-index": i,
      "data-drop": "row",
      "data-testid": `lib-arrange-row-${i}`,
      tabIndex: focusable ? 0 : -1,
      "aria-keyshortcuts": ro ? undefined : "Alt+ArrowUp Alt+ArrowDown",
      "aria-current": a.selected === i ? ("true" as const) : undefined,
      onKeyDown: (e: KeyboardEvent<HTMLElement>) => onRowKey(e, i),
      onFocus: (e: React.FocusEvent<HTMLElement>) => {
        if (e.target === e.currentTarget && a.selected !== i) cmd({ op: "select", index: i });
      },
      onPointerDown: (e: PointerEvent<HTMLElement>) => startDrag(e, { kind: "story", index: i }),
    };
    const buttons = (
      <span className="lib-arrange-buttons">
        {iconButton(w("library.move_up"), "up", () => moveBy(i, -1), ro || i === 0, `lib-arrange-up-${i}`)}
        {iconButton(w("library.move_down"), "down", () => moveBy(i, 1), ro || i === count - 1, `lib-arrange-down-${i}`)}
        {iconButton(r.kind === "section" ? w("library.remove_section") : w("library.remove_from_story"), "minus", () => removeRow(i), ro, `lib-arrange-remove-${i}`)}
      </span>
    );
    const cls = `lib-arrange-row${isDragged({ kind: "story", index: i }) ? " lib-arrange-row-dragged" : ""}${a.selected === i ? " lib-arrange-row-selected" : ""}`;
    if (r.kind === "section") {
      const editing = a.editing === i;
      return (
        <li key={r.key} {...common} className={`${cls} lib-arrange-section`}>
          <span className={lineAt(i, false)} aria-hidden="true" />
          {editing ? (
            <input
              className="lib-arrange-field"
              data-nodrag=""
              autoFocus
              aria-label={w("library.section_name")}
              aria-invalid={invalid || undefined}
              maxLength={200}
              value={renameText}
              onChange={(e) => {
                setRenameText(e.target.value);
                setInvalid(false);
              }}
              onKeyDown={(e) => {
                e.stopPropagation();
                if (e.key === "Enter") {
                  if (renameText.trim() === "") setInvalid(true);
                  cmd({ op: "renameSection", index: i, text: renameText });
                } else if (e.key === "Escape") cmd({ op: "edit", index: null });
              }}
              data-testid={`lib-arrange-rename-${i}`}
            />
          ) : (
            <button type="button" className="lib-arrange-heading" data-nodrag="" disabled={ro} title={w("rename")} onClick={() => cmd({ op: "edit", index: i })} data-testid={`lib-arrange-heading-${i}`}>
              {r.text}
            </button>
          )}
          {buttons}
          <span className={lineAt(i, true)} aria-hidden="true" />
        </li>
      );
    }
    const it = itemById(state, r.id);
    if (!it) return null;
    return (
      <li key={r.key} {...common} className={`${cls} lib-arrange-item`}>
        <span className={lineAt(i, false)} aria-hidden="true" />
        {itemBody(it)}
        {buttons}
        <span className={lineAt(i, true)} aria-hidden="true" />
      </li>
    );
  };

  const unplacedRow = (id: number) => {
    const it = itemById(state, id);
    if (!it) return null;
    return (
      <li
        key={`i${id}`}
        className={`lib-arrange-row lib-arrange-item${isDragged({ kind: "unplaced", id }) ? " lib-arrange-row-dragged" : ""}`}
        data-testid={`lib-arrange-unplaced-${id}`}
        onPointerDown={(e) => startDrag(e, { kind: "unplaced", id })}
      >
        {itemBody(it)}
        <button type="button" className="lib-arrange-place" data-nodrag="" disabled={ro} onClick={() => place(id)} data-testid={`lib-arrange-place-${id}`}>
          {w("library.add_to_story")}
        </button>
      </li>
    );
  };

  const submitSection = () => {
    if (addText.trim() === "") setInvalid(true);
    else setAddText("");
    cmd({ op: "addSection", text: addText });
  };

  const overEmpty = drag?.over?.zone === "empty";
  const overNotPlaced = drag?.over?.zone === "notPlaced";

  return (
    <section className="lib-arrange" data-area="arrange" data-part="Arrange" aria-label={w("library.arrange")} data-testid="lib-arrange">
      <div className="lib-arrange-toolbar">
        {a.adding ? (
          <input
            className="lib-arrange-field"
            autoFocus
            aria-label={w("library.section_name")}
            aria-invalid={invalid || undefined}
            maxLength={200}
            value={addText}
            onChange={(e) => {
              setAddText(e.target.value);
              setInvalid(false);
            }}
            onKeyDown={(e) => {
              if (e.key === "Enter") submitSection();
              else if (e.key === "Escape") {
                setAddText("");
                cmd({ op: "adding", on: false });
              }
            }}
            data-testid="lib-arrange-add-field"
          />
        ) : (
          <button type="button" className="lib-arrange-btn" disabled={ro} onClick={() => cmd({ op: "adding", on: true })} data-testid="lib-arrange-add-section">
            {w("library.add_section")}
          </button>
        )}
        <span className="lib-arrange-spacer" />
        <button type="button" className="lib-arrange-btn" disabled={empty} onClick={() => cmd({ op: "copyOutline" })} data-testid="lib-arrange-copy">
          {showCopied ? w("copied") : w("library.copy_outline")}
        </button>
      </div>

      <div className="lib-arrange-head">
        <input
          className="lib-arrange-title"
          aria-label={w("library.title_field")}
          disabled={ro}
          maxLength={60}
          value={titleText}
          onChange={(e) => setTitleText(e.target.value)}
          onBlur={() => {
            if (titleText !== a.title) cmd({ op: "setTitle", text: titleText });
          }}
          onKeyDown={(e) => {
            if (e.key === "Enter") e.currentTarget.blur();
            else if (e.key === "Escape") {
              setTitleText(a.title);
              e.currentTarget.blur();
            }
          }}
          data-testid="lib-arrange-title"
        />
        <span className="lib-arrange-count">{itemCount(a.counts.placed)}</span>
      </div>

      {empty && (
        <div className={`lib-arrange-empty${overEmpty ? " lib-arrange-empty-on" : ""}`} data-drop="empty" data-testid="lib-arrange-empty">
          {w("library.empty_story")}
        </div>
      )}
      <ul className="lib-arrange-list" ref={listRef} aria-label={w("library.story")} data-testid="lib-arrange-story">
        {a.rows.map(storyRow)}
      </ul>

      <div className={`lib-arrange-unplaced${overNotPlaced ? " lib-arrange-unplaced-on" : ""}`} data-drop="notPlaced" data-testid="lib-arrange-notplaced">
        <hr className="lib-arrange-divider" />
        <h2 className="lib-arrange-label">
          {w("library.not_placed")} <span className="lib-arrange-count">{itemCount(a.counts.notPlaced)}</span>
        </h2>
        <ul className="lib-arrange-list" aria-label={w("library.not_placed")}>
          {a.notPlaced.map(unplacedRow)}
        </ul>
      </div>

      <div className="lib-arrange-live" role="status" aria-live="polite" data-testid="lib-arrange-live">
        {said}
      </div>
    </section>
  );
}
