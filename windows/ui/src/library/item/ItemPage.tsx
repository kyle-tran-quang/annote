import { useEffect, useRef, useState, useCallback } from "react";
import type { LibProps } from "../props.ts";
import { itemById } from "../libTypes.ts";
import { fileSrc } from "../../appBridge.ts";
import { w } from "../../words.ts";
import PictureEditor from "../editor/PictureEditor.tsx";
import "./item.css";

/**
 * Owner: the item agent. The full-page item view:
 * - Picture large on the left (or PictureEditor when editing), with carousel strip and prev/next navigation
 * - Title/note editable in-place on the right
 * - Quieter facts (date, item, project, file, link, repo, branch, changed, site, quote, window)
 * - Copy as prompt accordion
 * - Star, Edit picture, Copy, Copy image, Reveal, Move, Delete action buttons
 */
export default function ItemPage(props: LibProps) {
  const { state, send } = props;
  const item = itemById(state, state.frame.selected);

  const [noteDraft, setNoteDraft] = useState("");
  const [promptOpen, setPromptOpen] = useState(false);
  const [flash, setFlash] = useState<"prompt" | "image" | null>(null);
  const [failedSrc, setFailedSrc] = useState<string | null>(null);
  const flashTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const noteInputRef = useRef<HTMLTextAreaElement>(null);
  const carouselRef = useRef<HTMLDivElement>(null);
  const hasFocusedRef = useRef<number | null>(null);
  const sentNoteRef = useRef<string | null>(null);

  // Sync draft whenever selected item changes
  useEffect(() => {
    if (item) {
      sentNoteRef.current = item.note;
      setNoteDraft(item.note);
    }
  }, [item?.id, item?.note]);

  // One timer for the Copied feedback: a second click restarts it, leaving the page clears it.
  useEffect(() => () => { if (flashTimer.current) clearTimeout(flashTimer.current); }, []);

  // Keep the current picture visible in a long carousel
  useEffect(() => {
    carouselRef.current?.querySelector('[aria-current="true"]')?.scrollIntoView({ block: "nearest", inline: "nearest" });
  }, [item?.id]);

  // Focus note field once when frame.focusNote === item.id
  useEffect(() => {
    if (item && state.frame.focusNote === item.id && hasFocusedRef.current !== item.id) {
      hasFocusedRef.current = item.id;
      noteInputRef.current?.focus();
      noteInputRef.current?.select();
    }
  }, [item?.id, state.frame.focusNote]);

  // Left and Right keys navigate when no text box is focused
  const handleKeyDown = useCallback(
    (e: KeyboardEvent) => {
      const active = document.activeElement;
      if (state.editor.open || e.ctrlKey || e.altKey || e.metaKey || e.shiftKey) return;
      const isInput =
        active instanceof HTMLInputElement ||
        active instanceof HTMLSelectElement ||
        active instanceof HTMLTextAreaElement ||
        (active instanceof HTMLElement && active.isContentEditable);
      if (isInput) return;

      if (e.key === "ArrowLeft" && state.item.neighbours.prev !== null) {
        e.preventDefault();
        send({ area: "frame", op: "selectItem", id: state.item.neighbours.prev });
      } else if (e.key === "ArrowRight" && state.item.neighbours.next !== null) {
        e.preventDefault();
        send({ area: "frame", op: "selectItem", id: state.item.neighbours.next });
      }
    },
    [state.item.neighbours.prev, state.item.neighbours.next, state.editor.open, send]
  );

  useEffect(() => {
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [handleKeyDown]);

  if (!item) {
    return (
      <section className="lib-item-page lib-item-empty" data-area="item" data-part="ItemPage">
        <p className="lib-item-placeholder-text">{w("library.select_an_item")}</p>
      </section>
    );
  }

  const isEditingPicture = state.editor.open && state.editor.itemId === item.id;
  if (isEditingPicture) {
    return (
      <section className="lib-item-page" data-area="item" data-part="ItemPage" data-testid="lib-item-page">
        <div className="lib-item-editor-container">
          <PictureEditor {...props} />
        </div>
      </section>
    );
  }
  const hasPicture = Boolean(item.imagePath || item.savedImagePath);
  const wantsPicture = hasPicture || /^(frame|image)$/i.test(item.kind);
  const imgSrc = item.imagePath ? fileSrc(item.imagePath) : item.savedImagePath ? fileSrc(item.savedImagePath) : null;

  // Only a changed note is sent, so Enter then blur, or a blur with no edit, sends nothing extra.
  const commitNote = () => {
    if (noteDraft === sentNoteRef.current) return;
    sentNoteRef.current = noteDraft;
    send({ area: "item", op: "setNote", id: item.id, text: noteDraft });
  };

  const showFlash = (which: "prompt" | "image") => {
    setFlash(which);
    if (flashTimer.current) clearTimeout(flashTimer.current);
    flashTimer.current = setTimeout(() => setFlash(null), 2000);
  };
  const handleCopy = () => {
    send({ area: "item", op: "copy", id: item.id });
    showFlash("prompt");
  };
  const handleCopyImage = () => {
    send({ area: "item", op: "copyImage", id: item.id });
    showFlash("image");
  };

  // Facts computation
  const projectName = state.projects.find((p) => p.id === item.project)?.name ?? item.project;
  const propsMap = item.props || {};

  const factRows: Array<{ label: string; value: string; multiline?: boolean }> = [];
  // Date
  const dateStr = item.created
    ? new Date(item.created * 1000).toLocaleDateString(undefined, {
        month: "short",
        day: "numeric",
        year: "numeric",
      })
    : "";
  factRows.push({ label: w("library.row_date"), value: dateStr });
  // Item
  factRows.push({ label: w("library.row_item"), value: `#${item.id} ${item.kind}` });
  // Project
  factRows.push({ label: w("library.prop_project"), value: projectName });

  if (propsMap.file) {
    factRows.push({ label: w("library.prop_file"), value: propsMap.file });
  } else if (propsMap.dropped) {
    factRows.push({ label: w("library.prop_file"), value: propsMap.dropped });
  }
  if (propsMap.link) {
    factRows.push({ label: w("library.prop_link"), value: propsMap.link });
  }
  if (propsMap.site) {
    factRows.push({ label: w("library.prop_site"), value: propsMap.site });
  }
  if (propsMap.quote) {
    factRows.push({ label: w("library.prop_quote"), value: propsMap.quote });
  }
  if (propsMap.repo) {
    factRows.push({ label: w("library.prop_repo"), value: propsMap.repo });
  }
  if (propsMap.branch) {
    factRows.push({ label: w("library.prop_branch"), value: propsMap.branch });
  }
  if (item.files && item.files.length > 0) {
    factRows.push({ label: w("library.prop_changed"), value: item.files.join("\n"), multiline: true });
  }
  if (propsMap.window) {
    factRows.push({ label: w("library.prop_window"), value: propsMap.window });
  }

  const projectItems = state.items.filter((i) => i.project === item.project);
  const moveTargets =
    state.item.moveTargets.length > 0
      ? state.item.moveTargets
      : state.projects.filter((p) => p.id !== item.project).map((p) => ({ id: p.id, name: p.name }));

  return (
    <section className="lib-item-page" data-area="item" data-part="ItemPage" data-testid="lib-item-page">
      <div className="lib-item-stage">
        {(
          <div className="lib-item-preview-area">
            <div className="lib-item-image-wrapper">
              {imgSrc && imgSrc !== failedSrc ? (
                <img
                  src={imgSrc}
                  alt={item.title || w("library.picture_section")}
                  className="lib-item-image"
                  data-testid="lib-item-image"
                  onError={() => setFailedSrc(imgSrc)}
                />
              ) : wantsPicture ? (
                <div className="lib-item-no-image">{w("library.no_image")}</div>
              ) : (
                <div className="lib-item-text-card">
                  {propsMap.quote ? (
                    <blockquote className="lib-item-quote-preview">{propsMap.quote}</blockquote>
                  ) : item.files && item.files.length > 0 ? (
                    <div className="lib-item-files-preview">
                      <div className="lib-item-files-heading">{w("library.prop_changed")}</div>
                      {item.files.map((f, idx) => (
                        <div key={idx} className="lib-item-file-entry">
                          {f}
                        </div>
                      ))}
                    </div>
                  ) : (
                    <div className="lib-item-note-preview">{item.note || w("no_note")}</div>
                  )}
                </div>
              )}
            </div>

            {/* Navigation carousel strip */}
            <div className="lib-item-carousel-strip" data-testid="lib-item-carousel">
              <button
                type="button"
                className="lib-item-nav-button lib-item-nav-prev"
                data-testid="lib-item-prev-button"
                aria-label={state.item.neighbours.prev === null ? w("library.other_items") : `${w("library.other_items")} #${state.item.neighbours.prev}`}
                disabled={state.item.neighbours.prev === null}
                onClick={() => {
                  if (state.item.neighbours.prev !== null) {
                    send({ area: "frame", op: "selectItem", id: state.item.neighbours.prev });
                  }
                }}
              >
                <span className="lib-item-nav-chevron lib-item-nav-chevron-left" aria-hidden="true" />
              </button>

              <div className="lib-item-carousel-items" ref={carouselRef}>
                {projectItems.map((pi) => {
                  const isCurrent = pi.id === item.id;
                  const piImg = pi.imagePath ? fileSrc(pi.imagePath) : pi.savedImagePath ? fileSrc(pi.savedImagePath) : null;
                  return (
                    <button
                      key={pi.id}
                      type="button"
                      className={`lib-item-carousel-cell ${isCurrent ? "lib-item-cell-active" : ""}`}
                      data-testid={`lib-item-cell-${pi.id}`}
                      aria-current={isCurrent ? "true" : undefined}
                      aria-label={`#${pi.id} ${pi.kind}`}
                      onClick={() => send({ area: "frame", op: "selectItem", id: pi.id })}
                    >
                      {piImg ? (
                        <img src={piImg} alt="" className="lib-item-cell-thumb" />
                      ) : (
                        <div className="lib-item-cell-placeholder">#{pi.id}</div>
                      )}
                    </button>
                  );
                })}
              </div>

              <button
                type="button"
                className="lib-item-nav-button lib-item-nav-next"
                data-testid="lib-item-next-button"
                aria-label={state.item.neighbours.next === null ? w("library.other_items") : `${w("library.other_items")} #${state.item.neighbours.next}`}
                disabled={state.item.neighbours.next === null}
                onClick={() => {
                  if (state.item.neighbours.next !== null) {
                    send({ area: "frame", op: "selectItem", id: state.item.neighbours.next });
                  }
                }}
              >
                <span className="lib-item-nav-chevron lib-item-nav-chevron-right" aria-hidden="true" />
              </button>
            </div>
          </div>
        )}
      </div>

      <div className="lib-item-detail">
        {/* Note / Title Editor */}
        <div className="lib-item-note-section">
          <textarea
            ref={noteInputRef}
            className="lib-item-note-field"
            data-testid="lib-item-note-input"
            value={noteDraft}
            placeholder={w("placeholder")}
            aria-label={w("library.edit_note")}
            rows={2}
            onChange={(e) => {
              setNoteDraft(e.target.value);
              send({ area: "item", op: "draftNote", id: item.id, text: e.target.value });
            }}
            onBlur={commitNote}
            onKeyDown={(e) => {
              if (e.key === "Enter" && (e.metaKey || e.ctrlKey || !e.shiftKey)) {
                e.preventDefault();
                commitNote();
                (e.target as HTMLTextAreaElement).blur();
              }
            }}
          />
        </div>

        {/* Quieter Facts */}
        <div className="lib-item-facts-section" data-testid="lib-item-facts">
          {factRows.map((r, i) => (
            <div key={i} className="lib-item-fact-row">
              <span className="lib-item-fact-label">{r.label}</span>
              <span className={`lib-item-fact-value ${r.multiline ? "lib-item-fact-multiline" : ""}`}>
                {r.value}
              </span>
            </div>
          ))}
          {state.item.linked && (
            <div className="lib-item-fact-row lib-item-linked-row">
              <span className="lib-item-fact-value">{state.item.linked}</span>
            </div>
          )}
        </div>

        {/* Copy as prompt for agents accordion */}
        <div className="lib-item-prompt-section">
          <div className="lib-item-prompt-header">
            <button
              type="button"
              className="lib-item-prompt-toggle"
              data-testid="lib-item-prompt-toggle"
              aria-expanded={promptOpen}
              onClick={() => setPromptOpen((o) => !o)}
            >
              <span
                className={`lib-item-chevron-icon ${promptOpen ? "lib-item-chevron-open" : ""}`}
                aria-hidden="true"
              />
              <span className="lib-item-prompt-title">{w("library.copy_as_prompt")}</span>
            </button>
            <button
              type="button"
              className="lib-item-action-icon-button"
              data-testid="lib-item-copy-prompt-button"
              aria-label={w("copy")}
              title={w("copy")}
              onClick={handleCopy}
            >
              <span className="lib-item-btn-text">{flash === "prompt" ? w("copied") : w("copy")}</span>
            </button>
          </div>
          {promptOpen && (
            <div className="lib-item-prompt-content" data-testid="lib-item-prompt-text">
              <pre className="lib-item-prompt-code">{item.note || item.title || w("no_note")}</pre>
            </div>
          )}
        </div>

        {/* Action Buttons */}
        <div className="lib-item-actions-section" data-testid="lib-item-actions">
          <span className="lib-item-sr" role="status">
            {flash ? w("copied") : ""}
          </span>

          {/* Star Button */}
          <button
            type="button"
            className={`lib-item-action-btn ${item.starred ? "lib-item-starred" : ""}`}
            data-testid="lib-item-star-button"
            aria-label={item.starred ? w("library.unstar") : w("library.star")}
            title={item.starred ? w("library.unstar") : w("library.star")}
            onClick={() => send({ area: "item", op: "toggleStar", id: item.id })}
          >
            {item.starred ? w("library.unstar") : w("library.star")}
          </button>

          {/* Edit Picture Button */}
          {hasPicture && (
            <button
              type="button"
              className="lib-item-action-btn"
              data-testid="lib-item-edit-picture-button"
              aria-label={w("library.edit_picture")}
              title={w("library.edit_picture")}
              onClick={() => send({ area: "editor", op: "open", id: item.id })}
            >
              {w("library.edit_picture")}
            </button>
          )}

          {/* Copy Image Button */}
          {hasPicture && (
            <button
              type="button"
              className="lib-item-action-btn"
              data-testid="lib-item-copy-image-button"
              aria-label={w("library.copy_image")}
              title={w("library.copy_image")}
              onClick={handleCopyImage}
            >
              {flash === "image" ? w("copied") : w("library.copy_image")}
            </button>
          )}

          {/* Reveal in Folder Button */}
          <button
            type="button"
            className="lib-item-action-btn"
            data-testid="lib-item-reveal-button"
            aria-label={w("library.show_in_finder")}
            title={w("library.show_in_finder")}
            onClick={() => send({ area: "item", op: "reveal", id: item.id })}
          >
            {w("library.show_in_finder")}
          </button>

          {/* Move to Project dropdown menu */}
          <div className="lib-item-move-container">
            <select
              className="lib-item-move-select"
              data-testid="lib-item-move-select"
              aria-label={w("library.move_to")}
              value=""
              disabled={moveTargets.length === 0}
              onChange={(e) => {
                if (e.target.value) {
                  send({ area: "item", op: "move", id: item.id, project: e.target.value });
                }
              }}
            >
              <option value="" disabled>
                {w("library.move_to")}
              </option>
              {moveTargets.map((tgt) => (
                <option key={tgt.id} value={tgt.id}>
                  {tgt.name}
                </option>
              ))}
            </select>
          </div>

          {/* Delete Button */}
          <button
            type="button"
            className="lib-item-action-btn lib-item-delete-btn"
            data-testid="lib-item-delete-button"
            aria-label={w("library.delete")}
            title={w("library.delete")}
            onClick={() => send({ area: "item", op: "delete", id: item.id })}
          >
            {w("library.delete")}
          </button>
        </div>
      </div>
    </section>
  );
}

