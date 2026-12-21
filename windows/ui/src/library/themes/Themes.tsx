/**
 * Themes.tsx — the Themes canvas (PRD 5.9). Owner: the themes agent.
 *
 * Absolutely-positioned canvas inside a clipped container. The CSS transform (translate + scale,
 * applied to .lib-themes-canvas) handles pan and zoom without any layout thrash. The page never
 * does geometry — all positions come from `state.themes` (computed by the core).
 *
 * Interactions:
 *  - Pointer drag → pan
 *  - Wheel + Ctrl/Meta → zoom by step
 *  - Wheel alone → pan
 *  - Plus / minus buttons in the zoom pill → setThemeStop
 *  - Arrow keys → pan (while canvas is focused)
 *  - +/- keys → zoom (while canvas is focused)
 *  - Click a card → frame.selectItem
 *  - Reports viewport size to the model on mount and resize
 */

import { useCallback, useEffect, useRef, useState } from "react";
import { fileSrc } from "../../appBridge.ts";
import { w, itemCount } from "../../words.ts";
import type { LibProps } from "../props.ts";
import type { ViewCard, ViewGroup } from "./types.ts";
import "./themes.css";

// Stop names from words.ts (library.close_up / small / medium / big_picture)
const STOP_NAMES: readonly string[] = [
  /* 0 */ "library.close_up",
  /* 1 */ "library.small",
  /* 2 */ "library.medium",
  /* 3 */ "library.big_picture",
];

/** Minimum card width to show note text. */
const NOTE_MIN_W = 140;
/** Minimum card width to show an image. */
const IMAGE_MIN_W = 44;
/** Canvas pan step per arrow key press (screen pixels). */
const ARROW_STEP = 60;
/** Canvas pan step per wheel tick (screen pixels). */
const WHEEL_STEP = 8;

export default function Themes({ state, send }: LibProps) {
  const th = state.themes;
  const [hoveredCardId, setHoveredCardId] = useState<number | null>(null);
  const rootRef = useRef<HTMLDivElement>(null);
  const canvasRef = useRef<HTMLDivElement>(null);

  // Track last reported viewport size to avoid redundant commands.
  const lastVp = useRef<{ w: number; h: number }>({ w: 0, h: 0 });

  // Drag state: pointer position when drag started.
  const dragRef = useRef<{ px: number; py: number } | null>(null);
  // How far the pointer went since it went down. A press that stayed put is a click, not a drag.
  const movedRef = useRef(0);
  // Prevent click after drag (like the Mac's `justDragged`).
  const justDragged = useRef(false);
  const dragEndTimer = useRef<number | null>(null);

  // Report viewport on mount and resize.
  const reportSize = useCallback(
    (el: Element) => {
      const { clientWidth: w, clientHeight: h } = el;
      if (w === lastVp.current.w && h === lastVp.current.h) return;
      lastVp.current = { w, h };
      send({ area: "themes", op: "setView", width: w, height: h });
    },
    [send],
  );

  useEffect(() => {
    const el = rootRef.current;
    if (!el) return;
    reportSize(el);
    const obs = new ResizeObserver((entries) => {
      if (entries[0]) reportSize(entries[0].target);
    });
    obs.observe(el);
    return () => obs.disconnect();
  }, [reportSize]);

  // --- pointer drag for pan ---
  const onPointerDown = useCallback(
    (e: React.PointerEvent) => {
      if (e.button !== 0) return;
      // No capture yet: capturing at press time sends the click to the canvas and a card never gets it. It is taken once the pointer moves.
      dragRef.current = { px: e.clientX, py: e.clientY };
      movedRef.current = 0;
      justDragged.current = false;
    },
    [],
  );

  const onPointerMove = useCallback(
    (e: React.PointerEvent) => {
      if (!dragRef.current) return;
      const dx = e.clientX - dragRef.current.px;
      const dy = e.clientY - dragRef.current.py;
      dragRef.current = { px: e.clientX, py: e.clientY };
      const before = movedRef.current;
      movedRef.current += Math.abs(dx) + Math.abs(dy);
      if (before <= 3 && movedRef.current > 3) (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
      send({ area: "themes", op: "pan", dx, dy });
    },
    [send],
  );

  const onPointerUp = useCallback((_e: React.PointerEvent) => {
    if (dragRef.current && movedRef.current > 3) {
      justDragged.current = true;
      if (dragEndTimer.current !== null) window.clearTimeout(dragEndTimer.current);
      dragEndTimer.current = window.setTimeout(() => {
        justDragged.current = false;
      }, 250);
    }
    dragRef.current = null;
  }, []);

  // --- wheel: pan or zoom ---
  // A native, non-passive listener: React's onWheel is passive, so preventDefault in it fails with a console error.
  const hasCanvas = th.placed && th.groups.length > 0;
  useEffect(() => {
    const el = rootRef.current;
    if (!el || !hasCanvas) return;
    const onWheel = (e: WheelEvent) => {
      e.preventDefault();
      if (e.ctrlKey || e.metaKey) {
        // Zoom: a positive deltaY means scroll down = zoom out = larger stop.
        const steps = e.deltaY > 0 ? 1 : -1;
        send({ area: "themes", op: "zoomBy", steps });
      } else {
        const precise = Math.abs(e.deltaX) > 0 || Math.abs(e.deltaY) < 50;
        const k = precise ? 1 : WHEEL_STEP;
        send({ area: "themes", op: "pan", dx: -e.deltaX * k, dy: -e.deltaY * k });
      }
    };
    el.addEventListener("wheel", onWheel, { passive: false });
    return () => el.removeEventListener("wheel", onWheel);
  }, [send, hasCanvas]);

  // --- keyboard ---
  const onKeyDown = useCallback(
    (e: React.KeyboardEvent) => {
      switch (e.key) {
        case "ArrowLeft":
          send({ area: "themes", op: "pan", dx: ARROW_STEP, dy: 0 });
          e.preventDefault();
          break;
        case "ArrowRight":
          send({ area: "themes", op: "pan", dx: -ARROW_STEP, dy: 0 });
          e.preventDefault();
          break;
        case "ArrowUp":
          send({ area: "themes", op: "pan", dx: 0, dy: ARROW_STEP });
          e.preventDefault();
          break;
        case "ArrowDown":
          send({ area: "themes", op: "pan", dx: 0, dy: -ARROW_STEP });
          e.preventDefault();
          break;
        case "+":
        case "=":
          // Zoom in = smaller stop number = negative steps.
          send({ area: "themes", op: "zoomBy", steps: -1 });
          e.preventDefault();
          break;
        case "-":
          // Zoom out = larger stop number = positive steps.
          send({ area: "themes", op: "zoomBy", steps: 1 });
          e.preventDefault();
          break;
        default:
          break;
      }
    },
    [send],
  );

  // The canvas transform string.
  const transform = `translate(${th.offsetX}px, ${th.offsetY}px) scale(${th.scale})`;

  // Current stop name for the zoom pill label.
  const stopNameKey = STOP_NAMES[th.stop] ?? STOP_NAMES[3];

  // Empty state.
  if (!th.placed || th.groups.length === 0) {
    return (
      <section
        data-testid="lib-themes-root"
        data-area="themes"
        className="lib-themes-root"
        ref={rootRef}
      >
        <div className="lib-themes-empty" aria-label={w("library.no_themes")}>
          {w("library.no_themes")}
        </div>
      </section>
    );
  }

  return (
    <section
      data-testid="lib-themes-root"
      data-area="themes"
      className="lib-themes-root"
      ref={rootRef}
      tabIndex={0}
      aria-label={w("library.themes")}
      onKeyDown={onKeyDown}
      onPointerDown={onPointerDown}
      onPointerMove={onPointerMove}
      onPointerUp={onPointerUp}
      onPointerCancel={onPointerUp}
    >
      {/* The moving world layer */}
      <div
        className="lib-themes-canvas"
        ref={canvasRef}
        style={{ transform }}
      >
        {/* SVG link layer: drawn on card hover/focus */}
        <svg className="lib-themes-links" aria-hidden="true">
          {(() => {
            if (hoveredCardId === null) return null;
            const activeCard = th.cards.find((c) => c.id === hoveredCardId);
            if (!activeCard) return null;
            const related = th.cards.filter((c) => c.id !== activeCard.id && c.themeId === activeCard.themeId);
            const ax = activeCard.x + activeCard.width / 2;
            const ay = activeCard.y + activeCard.height / 2;
            return related.map((rc) => {
              const rx = rc.x + rc.width / 2;
              const ry = rc.y + rc.height / 2;
              return (
                <line
                  key={`${activeCard.id}-${rc.id}`}
                  x1={ax}
                  y1={ay}
                  x2={rx}
                  y2={ry}
                  className="lib-themes-link-line"
                />
              );
            });
          })()}
        </svg>

        {/* Cards */}
        {th.cards.map((card) => (
          <ThemeCard
            key={card.id}
            card={card}
            state={state}
            justDragged={justDragged}
            send={send}
            onHover={setHoveredCardId}
          />
        ))}

        {/* Theme title labels */}
        {th.groups.map((group) => (
          <GroupTitle
            key={group.themeId}
            group={group}
            cardCount={th.cards.filter((c) => c.themeId === group.themeId).length}
            scale={th.scale}
          />
        ))}
      </div>

      {/* Zoom pill */}
      <ZoomPill
        stop={th.stop}
        stopNameKey={stopNameKey}
        send={send}
      />
    </section>
  );
}

// MARK: ThemeCard

function ThemeCard({ card, state, justDragged, send, onHover }: {
  card: ViewCard;
  state: LibProps["state"];
  justDragged: React.MutableRefObject<boolean>;
  send: LibProps["send"];
  onHover: (id: number | null) => void;
}) {
  const item = state.items.find((i) => i.id === card.id);
  const [failed, setFailed] = useState<string | null>(null);
  const w_px = card.width;
  const h_px = card.height;
  const isTiny = w_px < IMAGE_MIN_W;
  const showNote = w_px >= NOTE_MIN_W;
  const showImage = w_px >= IMAGE_MIN_W && item?.imagePath && failed !== item.imagePath;

  const handleClick = () => {
    if (justDragged.current) return;
    send({ area: "frame", op: "selectItem", id: card.id });
  };

  const handleKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === "Enter" || e.key === " ") {
      e.preventDefault();
      send({ area: "frame", op: "selectItem", id: card.id });
    }
  };

  const label = item ? `#${item.id} ${item.note || item.title}` : `#${card.id}`;

  return (
    <button
      data-testid={`lib-themes-card-${card.id}`}
      className={`lib-themes-card ${isTiny ? "lib-themes-card-tiny" : ""}`}
      style={{
        left: card.x + card.width / 2,
        top: card.y + card.height / 2,
        width: w_px,
        height: h_px,
      }}
      aria-label={label}
      onClick={handleClick}
      onKeyDown={handleKeyDown}
      onMouseEnter={() => onHover(card.id)}
      onMouseLeave={() => onHover(null)}
      onFocus={() => onHover(card.id)}
      onBlur={() => onHover(null)}
      type="button"
    >
      {showImage && (
        <img
          className="lib-themes-card-image"
          src={fileSrc(item!.imagePath!)}
          alt=""
          aria-hidden="true"
          draggable={false}
          onError={() => setFailed(item!.imagePath)}
        />
      )}
      {showNote && item && (
        <div className="lib-themes-card-note" aria-hidden="true">
          {item.note || item.title}
        </div>
      )}
    </button>
  );
}

// MARK: GroupTitle

function GroupTitle({
  group,
  cardCount,
  scale,
}: {
  group: ViewGroup;
  cardCount: number;
  scale: number;
}) {
  // Font size clamped to [9, 22] as per title_style in the core.
  const TITLE_FONT_WORLD = 40.0;
  const MIN_FONT = 9;
  const MAX_FONT = 22;
  const fontSize = Math.max(MIN_FONT, Math.min(MAX_FONT, TITLE_FONT_WORLD * scale));
  const countFont = Math.max(8, Math.min(10, fontSize * 0.42));

  return (
    <div
      className="lib-themes-title"
      style={{ left: group.hubX, top: group.hubY }}
      aria-label={`${group.title}, ${itemCount(cardCount)}`}
    >
      <span
        className="lib-themes-title-name"
        style={{ fontSize, maxWidth: group.titleRect.width }}
      >
        {group.title}
      </span>
      <span className="lib-themes-title-count" style={{ fontSize: countFont }}>
        {itemCount(cardCount)}
      </span>
    </div>
  );
}

// MARK: ZoomPill

function ZoomPill({
  stop,
  stopNameKey,
  send,
}: {
  stop: number;
  stopNameKey: string;
  send: LibProps["send"];
}) {
  const canZoomIn = stop > 0;
  const canZoomOut = stop < 3;

  const zoomIn = () => send({ area: "themes", op: "zoomBy", steps: -1 });
  const zoomOut = () => send({ area: "themes", op: "zoomBy", steps: 1 });

  return (
    <div className="lib-themes-zoom" data-testid="lib-themes-zoom-pill" role="group" aria-label={w("library.zoom")}>
      <button
        data-testid="lib-themes-zoom-in"
        className={`lib-themes-zoom-btn lib-themes-zoom-btn--in ${canZoomIn ? "" : "lib-themes-zoom-btn--active"}`}
        aria-label={w("library.zoom_in")}
        aria-disabled={!canZoomIn}
        onClick={zoomIn}
        type="button"
      />
      <span className="lib-themes-zoom-label" data-testid="lib-themes-zoom-label">
        {w(stopNameKey)}
      </span>
      <button
        data-testid="lib-themes-zoom-out"
        className={`lib-themes-zoom-btn lib-themes-zoom-btn--out ${canZoomOut ? "" : "lib-themes-zoom-btn--active"}`}
        aria-label={w("library.zoom_out")}
        aria-disabled={!canZoomOut}
        onClick={zoomOut}
        type="button"
      />
    </div>
  );
}
