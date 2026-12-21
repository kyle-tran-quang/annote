import { useRef, useEffect } from "react";
import type { LibProps } from "../props.ts";
import { readFileAsBase64 } from "../libBridge.ts";
import { w } from "../../words.ts";
import type { StyleDto } from "./types.ts";
import "./editor.css";

const PRESETS = [
  { id: "mist", name: "Mist" },
  { id: "paper", name: "Paper" },
  { id: "sand", name: "Sand" },
  { id: "clay", name: "Clay" },
  { id: "sage", name: "Sage" },
  { id: "fog", name: "Fog" },
  { id: "graphite", name: "Graphite" },
  { id: "midnight", name: "Midnight" },
  { id: "forest", name: "Forest" },
  { id: "umber", name: "Umber" },
  { id: "black", name: "Black" },
];

export default function PictureEditor({ state, send }: LibProps) {
  const ed = state.editor;
  const isCustom = ed.style.size === "custom";

  // Throttling for slider renders: at most one draft per 100ms window.
  const lastDraftRef = useRef(0);
  const pendingDraftRef = useRef<StyleDto | null>(null);
  const pendingTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const sendDraft = (newStyle: StyleDto) => {
    const now = Date.now();
    const elapsed = now - lastDraftRef.current;
    if (elapsed >= 100) {
      // Enough time has passed: send immediately.
      lastDraftRef.current = now;
      pendingDraftRef.current = null;
      if (pendingTimerRef.current !== null) {
        clearTimeout(pendingTimerRef.current);
        pendingTimerRef.current = null;
      }
      send({ area: "editor", op: "setStyle", style: newStyle });
      send({ area: "editor", op: "render", quality: "draft" });
    } else {
      // Too soon: queue and flush after the remaining window.
      pendingDraftRef.current = newStyle;
      if (pendingTimerRef.current === null) {
        pendingTimerRef.current = setTimeout(() => {
          pendingTimerRef.current = null;
          const next = pendingDraftRef.current;
          pendingDraftRef.current = null;
          if (next) {
            lastDraftRef.current = Date.now();
            send({ area: "editor", op: "setStyle", style: next });
            send({ area: "editor", op: "render", quality: "draft" });
          }
        }, 100 - elapsed);
      }
    }
  };

  const sendSharp = () => {
    // Flush any pending draft before the sharp render so the last drag value is not lost.
    if (pendingDraftRef.current) {
      const next = pendingDraftRef.current;
      pendingDraftRef.current = null;
      send({ area: "editor", op: "setStyle", style: next });
    }
    send({ area: "editor", op: "render", quality: "sharp" });
  };

  // Cancel pending throttle timer on unmount to avoid stale sends.
  useEffect(() => () => {
    if (pendingTimerRef.current !== null) clearTimeout(pendingTimerRef.current);
  }, []);

  const handleSliderChange = (key: keyof StyleDto, val: number) => {
    const nextStyle = { ...ed.style, [key]: val };
    sendDraft(nextStyle);
  };

  const handleCustomSizeChange = (width?: number, height?: number) => {
    const nextStyle = {
      ...ed.style,
      customWidth: width ?? ed.style.customWidth,
      customHeight: height ?? ed.style.customHeight,
    };
    send({ area: "editor", op: "setStyle", style: nextStyle });
    sendSharp();
  };

  const handleColorChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const hex = e.target.value;
    const r = parseInt(hex.slice(1, 3), 16) / 255;
    const g = parseInt(hex.slice(3, 5), 16) / 255;
    const b = parseInt(hex.slice(5, 7), 16) / 255;
    send({ area: "editor", op: "setBackgroundColor", r, g, b });
    sendSharp();
  };

  const handleAddFile = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    try {
      const data = await readFileAsBase64(file);
      send({ area: "editor", op: "addBackground", name: file.name, data });
    } catch {
      // FileReader error
    }
    e.target.value = "";
  };

  return (
    <section className="lib-editor-container" data-testid="lib-editor-container" data-area="editor" data-part="PictureEditor">
      {/* Preview Area */}
      <div className="lib-editor-preview-area" data-testid="lib-editor-preview">
        {ed.preview ? (
          <img
            src={ed.preview}
            alt={w("library.edit_title")}
            className="lib-editor-preview-img"
            data-testid="lib-editor-preview-image"
          />
        ) : (
          <div className="lib-editor-status-text">
            {ed.unreadable ? w("library.images_refused") : w("library.no_image")}
          </div>
        )}
      </div>

      {/* Control Panel */}
      <aside className="lib-editor-panel" data-testid="lib-editor-panel">
        <div className="lib-editor-scroll">
          <h2 className="lib-editor-title">{w("library.edit_title")}</h2>

          {/* Background Section */}
          <div className="lib-editor-section">
            <h3 className="lib-editor-section-title">{w("library.background")}</h3>
            <div className="lib-editor-bg-grid" role="group" aria-label={w("library.background")}>
              {PRESETS.map((p) => {
                const isSelected =
                  ed.style.background.kind === "preset" && ed.style.background.preset === p.id;
                return (
                  <button
                    key={p.id}
                    type="button"
                    className={`lib-editor-swatch-btn lib-editor-swatch-${p.id} ${
                      isSelected ? "lib-editor-swatch-selected" : ""
                    }`}
                    onClick={() => {
                      send({ area: "editor", op: "setBackgroundPreset", preset: p.id });
                      sendSharp();
                    }}
                    title={p.name}
                    aria-label={p.name}
                    aria-pressed={isSelected}
                    data-testid={`lib-editor-swatch-${p.id}`}
                  />
                );
              })}

              {/* Custom Color Tile */}
              <button
                type="button"
                className={`lib-editor-swatch-btn lib-editor-custom-color-btn ${
                  ed.style.background.kind === "color" ? "lib-editor-swatch-selected" : ""
                }`}
                title={w("library.custom_color")}
                aria-label={w("library.custom_color")}
                aria-pressed={ed.style.background.kind === "color"}
              >
                <div className="lib-editor-color-wheel-dot" />
                <input
                  type="color"
                  className="lib-editor-color-input"
                  onChange={handleColorChange}
                  aria-label={w("library.custom_color")}
                  data-testid="lib-editor-color-picker"
                />
              </button>

              {/* Add Background Tile */}
              <button
                type="button"
                className="lib-editor-swatch-btn lib-editor-add-bg-btn"
                title={w("library.add_background")}
                aria-label={w("library.add_background")}
              >
                <span className="lib-editor-plus-icon" aria-hidden="true" />
                <input
                  type="file"
                  accept="image/*"
                  className="lib-editor-file-input"
                  onChange={handleAddFile}
                  aria-label={w("library.add_background")}
                  data-testid="lib-editor-add-background"
                />
              </button>

              {/* Added Backgrounds */}
              {ed.added.map((name) => {
                const isSelected =
                  ed.style.background.kind === "image" && ed.style.background.name === name;
                return (
                  <button
                    key={name}
                    type="button"
                    className={`lib-editor-swatch-btn lib-editor-added-bg-tile ${
                      isSelected ? "lib-editor-swatch-selected" : ""
                    }`}
                    onClick={() => {
                      send({ area: "editor", op: "setBackgroundImage", name });
                      sendSharp();
                    }}
                    title={w("library.your_background")}
                    aria-label={w("library.your_background")}
                    aria-pressed={isSelected}
                  >
                    <span
                      role="button"
                      tabIndex={-1}
                      className="lib-editor-bg-remove-btn"
                      onClick={(e) => {
                        e.stopPropagation();
                        send({ area: "editor", op: "removeBackground", name });
                      }}
                      onKeyDown={(e) => {
                        if (e.key === "Enter" || e.key === " ") {
                          e.stopPropagation();
                          send({ area: "editor", op: "removeBackground", name });
                        }
                      }}
                      title={w("library.remove_background")}
                      aria-label={w("library.remove_background")}
                    >
                      <span className="lib-editor-cross-icon" aria-hidden="true" />
                    </span>
                  </button>
                );
              })}
            </div>
            {ed.addFailed && (
              <p className="lib-editor-error-msg">{w("library.background_refused")}</p>
            )}
          </div>

          {/* Picture Sliders Section */}
          <div className="lib-editor-section">
            <h3 className="lib-editor-section-title">{w("library.picture_section")}</h3>
            <div className="lib-editor-sliders-box">
              <div className="lib-editor-slider-row">
                <span className="lib-editor-slider-label">{w("library.padding")}</span>
                <input
                  type="range"
                  min="0"
                  max="100"
                  value={ed.style.padding}
                  className="lib-editor-slider-input"
                  aria-label={w("library.padding")}
                  onChange={(e) => handleSliderChange("padding", Number(e.target.value))}
                  onPointerUp={sendSharp}
                  onKeyUp={sendSharp}
                  data-testid="lib-editor-slider-padding"
                />
                <span className="lib-editor-slider-value">{Math.round(ed.style.padding)}</span>
              </div>

              <div className="lib-editor-slider-row">
                <span className="lib-editor-slider-label">{w("library.corners")}</span>
                <input
                  type="range"
                  min="0"
                  max="100"
                  value={ed.style.corners}
                  className="lib-editor-slider-input"
                  aria-label={w("library.corners")}
                  onChange={(e) => handleSliderChange("corners", Number(e.target.value))}
                  onPointerUp={sendSharp}
                  onKeyUp={sendSharp}
                  data-testid="lib-editor-slider-corners"
                />
                <span className="lib-editor-slider-value">{Math.round(ed.style.corners)}</span>
              </div>

              <div className="lib-editor-divider" />

              <div className="lib-editor-slider-row">
                <span className="lib-editor-slider-label">{w("library.shadow")}</span>
                <input
                  type="range"
                  min="0"
                  max="100"
                  value={ed.style.shadow}
                  className="lib-editor-slider-input"
                  aria-label={w("library.shadow")}
                  onChange={(e) => handleSliderChange("shadow", Number(e.target.value))}
                  onPointerUp={sendSharp}
                  onKeyUp={sendSharp}
                  data-testid="lib-editor-slider-shadow"
                />
                <span className="lib-editor-slider-value">{Math.round(ed.style.shadow)}</span>
              </div>

              <div className="lib-editor-slider-row">
                <span className="lib-editor-slider-label">{w("library.softness")}</span>
                <input
                  type="range"
                  min="0"
                  max="100"
                  value={ed.style.softness}
                  className="lib-editor-slider-input"
                  aria-label={w("library.softness")}
                  onChange={(e) => handleSliderChange("softness", Number(e.target.value))}
                  onPointerUp={sendSharp}
                  onKeyUp={sendSharp}
                  data-testid="lib-editor-slider-softness"
                />
                <span className="lib-editor-slider-value">{Math.round(ed.style.softness)}</span>
              </div>

              <div className="lib-editor-slider-row">
                <span className="lib-editor-slider-label">{w("library.distance")}</span>
                <input
                  type="range"
                  min="0"
                  max="100"
                  value={ed.style.distance}
                  className="lib-editor-slider-input"
                  aria-label={w("library.distance")}
                  onChange={(e) => handleSliderChange("distance", Number(e.target.value))}
                  onPointerUp={sendSharp}
                  onKeyUp={sendSharp}
                  data-testid="lib-editor-slider-distance"
                />
                <span className="lib-editor-slider-value">{Math.round(ed.style.distance)}</span>
              </div>
            </div>
          </div>

          {/* Size Section */}
          <div className="lib-editor-section">
            <h3 className="lib-editor-section-title">{w("library.size_section")}</h3>
            <div className="lib-editor-sizes-row" role="radiogroup" aria-label={w("library.size_section")}>
              {[
                { id: "auto", label: w("library.size_auto") },
                { id: "wide", label: w("library.size_16_9") },
                { id: "standard", label: w("library.size_4_3") },
                { id: "square", label: w("library.size_1_1") },
                { id: "custom", label: w("library.size_custom") },
              ].map((s) => {
                const isSelected = ed.style.size === s.id;
                return (
                  <button
                    key={s.id}
                    type="button"
                    className={`lib-editor-size-btn ${isSelected ? "lib-editor-size-selected" : ""}`}
                    onClick={() => {
                      send({ area: "editor", op: "setSize", size: s.id });
                      sendSharp();
                    }}
                    role="radio"
                    aria-checked={isSelected}
                    data-testid={`lib-editor-size-${s.id}`}
                  >
                    {s.label}
                  </button>
                );
              })}
            </div>

            {isCustom && (
              <div className="lib-editor-custom-size-fields">
                <label className="lib-editor-custom-size-field">
                  <span>{w("library.size_width")}</span>
                  <input
                    type="number"
                    min="64"
                    max="6144"
                    value={ed.style.customWidth}
                    className="lib-editor-custom-size-input"
                    onChange={(e) => handleCustomSizeChange(Number(e.target.value), undefined)}
                    data-testid="lib-editor-custom-width"
                  />
                </label>
                <label className="lib-editor-custom-size-field">
                  <span>{w("library.size_height")}</span>
                  <input
                    type="number"
                    min="64"
                    max="6144"
                    value={ed.style.customHeight}
                    className="lib-editor-custom-size-input"
                    onChange={(e) => handleCustomSizeChange(undefined, Number(e.target.value))}
                    data-testid="lib-editor-custom-height"
                  />
                </label>
              </div>
            )}
          </div>
        </div>

        {/* Footer */}
        <div className="lib-editor-footer">
          <div className="lib-editor-footer-top">
            <button
              type="button"
              className="lib-editor-reset-btn"
              disabled={ed.isDefault}
              onClick={() => {
                send({ area: "editor", op: "reset" });
                sendSharp();
              }}
              data-testid="lib-editor-reset"
            >
              {w("library.reset_to_default")}
            </button>
            <span className="lib-editor-readout" data-testid="lib-editor-readout">
              {ed.outputSize ?? ""}
            </span>
          </div>

          <div className="lib-editor-action-row">
            <button
              type="button"
              className="lib-editor-save-btn"
              disabled={!ed.canSave}
              onClick={() => send({ area: "editor", op: "save" })}
              title={w("library.save_in_note_hint")}
              data-testid="lib-editor-save"
            >
              {w("library.save")}
            </button>

            <button
              type="button"
              className="lib-editor-more-btn"
              disabled={!ed.canSave}
              onClick={() => send({ area: "editor", op: "saveToDownloads" })}
              title={w("library.save_to_downloads")}
              data-testid="lib-editor-save-downloads"
            >
              {w("library.save_to_downloads")}
            </button>

            {ed.hasEdit && (
              <button
                type="button"
                className="lib-editor-original-btn"
                onClick={() => send({ area: "editor", op: "revert" })}
                title={w("library.use_original")}
                data-testid="lib-editor-revert"
              >
                {w("library.use_original")}
              </button>
            )}

            <button
              type="button"
              className="lib-editor-cancel-btn"
              onClick={() => send({ area: "editor", op: "close" })}
              data-testid="lib-editor-cancel"
            >
              {w("cancel")}
            </button>
          </div>

          {ed.isSaved && (
            <span className="lib-editor-status-text" data-testid="lib-editor-saved-text">
              {w("library.saved_to_downloads")}
            </span>
          )}
          {state.frame.notice && (
            <span className="lib-editor-error-msg">{state.frame.notice}</span>
          )}
        </div>
      </aside>
    </section>
  );
}
