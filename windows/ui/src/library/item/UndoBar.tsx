import { useEffect, useState } from "react";
import type { LibProps } from "../props.ts";
import { w } from "../../words.ts";
import "./item.css";

/**
 * Owner: the item agent. The bar at the bottom of the window after a delete: the words, and an Undo button.
 * Shows nothing when `state.item.undo` is null.
 * The frame mounts it on every page, so an Undo works from the Timeline after an item page deletes.
 */
export default function UndoBar({ state, send }: LibProps) {
  const undo = state.item.undo;
  const [visible, setVisible] = useState(false);

  useEffect(() => {
    if (!undo) {
      setVisible(false);
      return;
    }
    setVisible(true);
    const timer = setTimeout(() => {
      setVisible(false);
      send({ area: "item", op: "dismissUndo" });
    }, 6000);
    return () => clearTimeout(timer);
  }, [undo?.id, undo?.text, send]);

  if (!undo || !visible) {
    return null;
  }

  return (
    <div
      className="lib-item-undo-bar"
      data-area="item"
      data-part="UndoBar"
      data-testid="lib-item-undo-bar"
      role="status"
    >
      <span className="lib-item-undo-text">{undo.text}</span>
      <button
        type="button"
        className="lib-item-undo-button"
        data-testid="lib-item-undo-button"
        onClick={() => send({ area: "item", op: "undo" })}
      >
        {w("undo")}
      </button>
      <button
        type="button"
        className="lib-item-undo-dismiss"
        data-testid="lib-item-undo-dismiss"
        aria-label={w("dismiss")}
        onClick={() => {
          setVisible(false);
          send({ area: "item", op: "dismissUndo" });
        }}
      >
        <span className="lib-item-dismiss-icon" aria-hidden="true" />
      </button>
    </div>
  );
}
