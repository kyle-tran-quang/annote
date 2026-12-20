import "./timeline.css";
import type { LibProps } from "../props.ts";
import type { KeyboardEvent } from "react";
import { w } from "../../words.ts";

/**
 * The zoom control and the Starred toggle (PRD 5.8, 5.17). Owner: the timeline agent. Holds no rules: the bar sends `setZoom`,
 * the two buttons send `zoomBy`, the toggle sends `setStarredOnly`, and the model decides what each does.
 * The bar runs Big picture at the left to Close-up at the right, like the Mac. Right or up is closer, left or down is farther,
 * Home is Close-up and End is Big picture.
 */
export default function ZoomControl({ state, send }: LibProps) {
  const v = state.timeline;
  const stops = v.layout.stops;
  const current = stops.find((s) => s.stop === v.zoom) ?? stops[0];
  const on = v.zoomEnabled;

  const onKey = (e: KeyboardEvent<HTMLInputElement>) => {
    let to: number | null = null;
    if (e.key === "ArrowRight" || e.key === "ArrowUp") to = Math.max(1, v.zoom - 1);
    else if (e.key === "ArrowLeft" || e.key === "ArrowDown") to = Math.min(stops.length, v.zoom + 1);
    else if (e.key === "Home") to = 1;
    else if (e.key === "End") to = stops.length;
    if (to === null) return;
    e.preventDefault();
    if (to !== v.zoom) send({ area: "timeline", op: "setZoom", stop: to });
  };

  return (
    <div className="lib-timeline-zoom" data-testid="lib-timeline-zoom" role="group" aria-label={w("library.zoom")}>
      <button
        type="button"
        className="lib-timeline-zoom-btn"
        aria-label={w("library.zoom_out")}
        title={w("library.zoom_out")}
        disabled={!on || v.zoom >= stops.length}
        data-testid="lib-timeline-zoom-out"
        onClick={() => send({ area: "timeline", op: "zoomBy", steps: 1 })}
      >
        <span className="lib-timeline-zoom-minus" aria-hidden="true" />
      </button>
      <input
        type="range"
        className="lib-timeline-zoom-bar"
        min={1}
        max={stops.length}
        step={1}
        value={current.slider}
        disabled={!on}
        aria-label={w("library.zoom")}
        aria-valuetext={current.spoken}
        title={current.name}
        data-testid="lib-timeline-zoom-bar"
        onKeyDown={onKey}
        onChange={(e) => {
          const s = stops.find((x) => x.slider === Number(e.target.value));
          if (s && s.stop !== v.zoom) send({ area: "timeline", op: "setZoom", stop: s.stop });
        }}
      />
      <button
        type="button"
        className="lib-timeline-zoom-btn"
        aria-label={w("library.zoom_in")}
        title={w("library.zoom_in")}
        disabled={!on || v.zoom <= 1}
        data-testid="lib-timeline-zoom-in"
        onClick={() => send({ area: "timeline", op: "zoomBy", steps: -1 })}
      >
        <span className="lib-timeline-zoom-plus" aria-hidden="true" />
      </button>
      <span className="lib-timeline-zoom-name" data-testid="lib-timeline-zoom-name">
        {current.name}
      </span>
      {v.canFilterStarred && (
        <button
          type="button"
          className="lib-timeline-starred"
          aria-pressed={v.starredOnly}
          data-testid="lib-timeline-starred-only"
          onClick={() => send({ area: "timeline", op: "setStarredOnly", on: !v.starredOnly })}
        >
          <span className="lib-timeline-star" aria-hidden="true" />
          {w("library.starred_only")}
        </button>
      )}
    </div>
  );
}
