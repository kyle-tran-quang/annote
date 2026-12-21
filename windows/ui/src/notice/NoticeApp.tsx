import { useEffect, useRef } from "react";
import { w } from "../words.ts";
import { send as sendApp } from "../appBridge.ts";
import { sendLib } from "../library/libBridge.ts";
import "./notice.css";

export default function NoticeApp() {
  const primary = useRef<HTMLButtonElement>(null);
  // The window opens with the keyboard on its main button, so Enter or Space works at once.
  useEffect(() => primary.current?.focus(), []);

  const handleClose = () => {
    sendApp({ type: "closeHotkeyNotice" }).catch(() => {});
    if (typeof window !== "undefined" && typeof window.close === "function") {
      window.close();
    }
  };

  const handleOpenSettings = () => {
    sendLib({ area: "frame", op: "showSettings" }).catch(() => {});
    handleClose();
  };

  return (
    <div className="notice-page" data-testid="notice-page">
      <div className="notice-content">
        <div className="lib-settings-keycaps" style={{ gap: "6px" }}>
          <span className="lib-settings-cap large">Ctrl</span>
          <span className="lib-settings-cap large">Alt</span>
          <span className="lib-settings-cap large">Space</span>
        </div>
        <div style={{ display: "flex", flexDirection: "column", gap: "4px" }}>
          <h1 className="notice-title">{w("notice_title")}</h1>
          <p className="notice-cause">{w("hotkey_taken")}</p>
        </div>
        <p className="notice-fix">{w("notice_fix")}</p>
      </div>
      <div className="notice-footer">
        <button
          type="button"
          className="notice-btn"
          data-testid="notice-btn-settings-ms"
          onClick={() => {
            window.open("ms-settings:keyboard");
          }}
        >
          {w("open_keyboard_shortcuts")}
        </button>
        <div style={{ display: "flex", gap: "8px" }}>
          <button
            type="button"
            className="notice-btn"
            data-testid="notice-btn-close"
            onClick={handleClose}
          >
            {w("close")}
          </button>
          <button
            type="button"
            className="notice-btn primary"
            ref={primary}
            data-testid="notice-btn-open-settings"
            onClick={handleOpenSettings}
          >
            {w("open_settings")}
          </button>
        </div>
      </div>
    </div>
  );
}
