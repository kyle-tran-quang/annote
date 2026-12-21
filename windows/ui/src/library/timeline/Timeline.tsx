import "./timeline.css";
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import type { KeyboardEvent, MouseEvent } from "react";
import type { LibProps } from "../props.ts";
import type { LibItem } from "../libTypes.ts";
import { itemById } from "../libTypes.ts";
import type { StopView, View } from "./types.ts";
import { fileSrc } from "../../appBridge.ts";
import { itemCount, t, w } from "../../words.ts";

// The room around the cards, as on the Mac: left padding, the date column, its gap, the rail, and the right padding.
const SIDE = 24 + 112 + 6 + 28 + 44;
const MIN_AVAILABLE = 120;

/** True when the keyboard is in something the person types into, so a window key must leave it alone. */
function typingTarget(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false;
  return target.isContentEditable || target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.tagName === "SELECT";
}

/** The model sends the numbers of every stop. The page only cuts the measured width with them. */
function cut(v: View, stop: StopView, width: number): { columns: number; cell: number } {
  const available = Math.max(MIN_AVAILABLE, width - SIDE);
  const gap = stop.gap;
  if (stop.cellWidth !== null) {
    return { columns: Math.max(1, Math.floor((available + gap) / (stop.cellWidth + gap))), cell: stop.cellWidth };
  }
  const columns = available >= v.layout.twoColumnsFrom ? 2 : 1;
  return { columns, cell: Math.max(v.layout.minCellWidth, (available - gap * (columns - 1)) / columns) };
}

/**
 * The Timeline (PRD 5.8, 5.16, 5.17). Owner: the timeline agent. Draws `state.timeline`: groups of cards cut into columns from the
 * measured width. Every rule (grouping, search, Starred, picks, headings) is in the model. "Ask about N items" is not drawn: Ask is not ported.
 */
export default function Timeline({ state, send }: LibProps) {
  const view = state.timeline;
  const rootRef = useRef<HTMLElement>(null);
  const [width, setWidth] = useState(1000);
  const [heading, setHeading] = useState<{ key: string; draft: string } | null>(null);
  const [note, setNote] = useState<{ id: number; draft: string } | null>(null);
  /** Set when a field was closed by Enter or Esc, so the blur that follows its removal does not save again. */
  const done = useRef(false);

  useLayoutEffect(() => {
    const el = rootRef.current;
    if (!el) return;
    const measure = () => setWidth(el.clientWidth || 1000);
    measure();
    if (typeof ResizeObserver === "undefined") return;
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    return () => ro.disconnect();
  }, [view.empty, view.groups.length]);

  // Window keys, read through a ref so the listener is added once. Only while the Timeline is shown and no text box has the keyboard.
  const latest = useRef({ view, send });
  latest.current = { view, send };
  useEffect(() => {
    const onKey = (e: globalThis.KeyboardEvent) => {
      if (e.defaultPrevented || typingTarget(e.target)) return;
      const cur = latest.current;
      if (cur.view.groups.length === 0) return;
      if (e.ctrlKey && !e.shiftKey && !e.altKey && !e.metaKey && e.key.toLowerCase() === "a") {
        e.preventDefault();
        cur.send({ area: "timeline", op: "pickAll" });
      } else if (e.key === "Escape" && !e.ctrlKey && !e.altKey && !e.metaKey && cur.view.pickedCount > 0) {
        e.preventDefault();
        cur.send({ area: "timeline", op: "clearPicks" });
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  if (view.empty === "nothing") {
    return (
      <section className="lib-timeline lib-timeline-empty" data-area="timeline" data-testid="lib-timeline" ref={rootRef}>
        <p className="lib-timeline-empty-title" data-testid="lib-timeline-empty">
          {w("nothing_yet")}
        </p>
        <p className="lib-timeline-empty-sub">{w("library.saves_what_you_see")}</p>
      </section>
    );
  }
  if (view.empty === "noMatch") {
    return (
      <section className="lib-timeline lib-timeline-empty" data-area="timeline" data-testid="lib-timeline" ref={rootRef}>
        <p className="lib-timeline-empty-title" data-testid="lib-timeline-empty">
          {w("library.no_match")}
        </p>
      </section>
    );
  }
  if (view.groups.length === 0) {
    return <section className="lib-timeline" data-area="timeline" data-testid="lib-timeline" ref={rootRef} />;
  }

  const stop = view.layout.stops.find((s) => s.stop === view.zoom) ?? view.layout.stops[0];
  const { columns, cell } = cut(view, stop, width);
  const picked = new Set(view.picks);
  const anyPicked = view.pickedCount > 0;
  const showStrip = stop.stop <= 2;
  const showCaption = stop.stop <= 2;

  const saveHeading = () => {
    // An unchanged heading is not sent: the vault would store the default one as a custom heading.
    const group = heading ? view.groups.find((g) => g.key === heading.key) : undefined;
    if (heading && !done.current && heading.draft !== group?.heading) send({ area: "timeline", op: "setHeading", key: heading.key, text: heading.draft });
    done.current = true;
    setHeading(null);
  };
  const saveNote = () => {
    if (note && !done.current) send({ area: "timeline", op: "setNote", id: note.id, text: note.draft });
    done.current = true;
    setNote(null);
  };
  const onCardClick = (e: MouseEvent, id: number) => {
    if (e.shiftKey) send({ area: "timeline", op: "pick", id, mode: "range" });
    else if (e.ctrlKey || e.metaKey) send({ area: "timeline", op: "pick", id, mode: "toggle" });
    else send({ area: "frame", op: "selectItem", id });
  };
  const onBoxClick = (e: MouseEvent, id: number) => send({ area: "timeline", op: "pick", id, mode: e.shiftKey ? "range" : "toggle" });
  const onFieldKey = (e: KeyboardEvent, save: () => void, cancel: () => void) => {
    if (e.key === "Enter") {
      e.preventDefault();
      save();
    } else if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      cancel();
    }
  };

  const drawCard = (id: number) => {
    const item = itemById(state, id);
    if (!item) return null;
    const text = view.cards[String(id)];
    const isPicked = picked.has(id);
    const selected = state.frame.selected === id;
    const editing = note?.id === id;
    return (
      <li key={id} className="lib-timeline-card" data-picked={isPicked} data-selected={selected} data-testid={`lib-timeline-card-${id}`} style={{ width: cell }}>
        <div className="lib-timeline-frame">
          <button type="button" className="lib-timeline-open" aria-label={text?.title ?? item.title} title={`#${id} ${text?.title ?? item.title}`} data-testid={`lib-timeline-open-${id}`} onClick={(e) => onCardClick(e, id)}>
            <Picture item={item} />
          </button>
          <div className="lib-timeline-strip" data-always={item.starred || anyPicked}>
            <button
              type="button"
              className="lib-timeline-box"
              aria-pressed={isPicked}
              aria-label={isPicked ? w("library.deselect") : w("library.select")}
              title={isPicked ? w("library.deselect") : w("library.select")}
              data-visible={anyPicked}
              data-testid={`lib-timeline-pick-${id}`}
              onClick={(e) => onBoxClick(e, id)}
            >
              <span className="lib-timeline-tick" aria-hidden="true" />
            </button>
            {showStrip && (
              <>
                <button type="button" className="lib-timeline-tool" aria-label={item.hasNote ? w("library.edit_note") : w("add_note")} title={item.hasNote ? w("library.edit_note") : w("add_note")} data-testid={`lib-timeline-note-${id}`} onClick={() => { done.current = false; setNote({ id, draft: item.note }); }}>
                  <span className="lib-timeline-pencil" aria-hidden="true" />
                </button>
                <button type="button" className="lib-timeline-tool lib-timeline-text-tool" title={w("copy")} data-testid={`lib-timeline-copy-${id}`} onClick={() => send({ area: "timeline", op: "copyItem", id })}>
                  {w("copy")}
                </button>
              </>
            )}
            <button
              type="button"
              className="lib-timeline-tool lib-timeline-starbtn"
              data-on={item.starred}
              aria-label={item.starred ? w("library.unstar") : w("library.star")}
              title={item.starred ? w("library.unstar") : w("library.star")}
              data-testid={`lib-timeline-star-${id}`}
              onClick={() => send({ area: "timeline", op: "toggleStar", id })}
            >
              <span className="lib-timeline-star" aria-hidden="true" />
            </button>
          </div>
        </div>
        {showCaption && (
          <div className="lib-timeline-caption" data-testid={`lib-timeline-caption-${id}`}>
            {editing ? (
              <input
                type="text"
                className="lib-timeline-field"
                autoFocus
                value={note.draft}
                placeholder={w("placeholder")}
                aria-label={w("library.edit_note")}
                data-testid={`lib-timeline-note-field-${id}`}
                onChange={(e) => setNote({ id, draft: e.target.value })}
                onKeyDown={(e) => onFieldKey(e, saveNote, () => { done.current = true; setNote(null); })}
                onBlur={saveNote}
              />
            ) : item.hasNote ? (
              <span className="lib-timeline-note">{item.note}</span>
            ) : (
              <span className="lib-timeline-stamp">{text?.stamp}</span>
            )}
            {stop.stop === 1 && (
              <span className="lib-timeline-meta-line">
                #{id} {text?.title ?? item.title}
              </span>
            )}
          </div>
        )}
      </li>
    );
  };

  return (
    <section className="lib-timeline" data-area="timeline" data-zoom={view.zoom} data-testid="lib-timeline" ref={rootRef} style={{ "--tl-gap": `${stop.gap}px` } as React.CSSProperties}>
      {view.groups.map((g) => (
        <div className="lib-timeline-group" key={g.key} data-testid={`lib-timeline-group-${g.key}`}>
          <div className="lib-timeline-date">
            <span className="lib-timeline-label">{g.label}</span>
            <span className="lib-timeline-count">{itemCount(g.itemIds.length)}</span>
          </div>
          <div className="lib-timeline-rail" aria-hidden="true">
            <span className="lib-timeline-dot" />
          </div>
          <div className="lib-timeline-body">
            {heading?.key === g.key ? (
              <input
                type="text"
                className="lib-timeline-field lib-timeline-heading-field"
                autoFocus
                value={heading.draft}
                aria-label={w("library.title_field")}
                data-testid={`lib-timeline-heading-field-${g.key}`}
                onChange={(e) => setHeading({ key: g.key, draft: e.target.value })}
                onKeyDown={(e) => onFieldKey(e, saveHeading, () => { done.current = true; setHeading(null); })}
                onBlur={saveHeading}
              />
            ) : g.canRename ? (
              <button type="button" className="lib-timeline-heading lib-timeline-heading-btn" title={w("library.rename_item")} data-testid={`lib-timeline-heading-${g.key}`} onClick={() => { done.current = false; setHeading({ key: g.key, draft: g.heading }); }}>
                {g.heading}
              </button>
            ) : (
              <h2 className="lib-timeline-heading" data-testid={`lib-timeline-heading-${g.key}`}>
                {g.heading}
              </h2>
            )}
            <ul className="lib-timeline-cards" style={{ gridTemplateColumns: `repeat(${columns}, ${cell}px)` }}>
              {g.itemIds.map((id) => drawCard(id))}
            </ul>
          </div>
        </div>
      ))}
      {anyPicked && (
        <div className="lib-timeline-selection" role="status" data-testid="lib-timeline-selection">
          <span data-testid="lib-timeline-selected-count">{t("lib.selected", view.pickedCount)}</span>
          <button type="button" className="lib-timeline-clear" data-testid="lib-timeline-clear" onClick={() => send({ area: "timeline", op: "clearPicks" })}>
            {w("library.clear")}
          </button>
        </div>
      )}
    </section>
  );
}

/** The picture of a card, or the words it holds when it has none. */
function Picture({ item }: { item: LibItem }) {
  const [failed, setFailed] = useState<string | null>(null);
  if (item.imagePath && failed !== item.imagePath) {
    const path = item.imagePath;
    return <img className="lib-timeline-img" src={fileSrc(path)} alt="" loading="lazy" decoding="async" draggable={false} onError={() => setFailed(path)} />;
  }
  return <span className="lib-timeline-words">{item.hasNote ? item.note : item.title}</span>;
}
