import { useEffect, useRef, useState } from "react";
import type { LibProps } from "../props.ts";
import { w, t } from "../../words.ts";
import { hotkeyFromEvent } from "./hotkeyKeys.ts";
import { invokeTauri, insideTauri } from "../../appBridge.ts";

import "./settings.css";
import {
  ShortcutDemo,
  HotCornerDemo,
  NudgeDemo,
  DisplayDemo,
  AutoHideDemo,
  LoginDemo,
  DockDemo,
  ScreenRecordingDemo,
} from "./SettingsDemos.tsx";

import { emptyView } from "./settingsTypes.ts";

export default function Settings({ state, send }: LibProps) {
  const s = state.settings ?? emptyView();
  const [feedbackText, setFeedbackText] = useState("");
  const [feedbackEmail, setFeedbackEmail] = useState("");
  const [selectedAgent, setSelectedAgent] = useState("Claude Code");
  const [mcpMenuOpen, setMcpMenuOpen] = useState(false);
  const setupBtnRef = useRef<HTMLButtonElement>(null);
  const agentMenuRef = useRef<HTMLDivElement>(null);
  const latest = useRef({ s, send });
  latest.current = { s, send };

  const handleSendFeedback = () => {
    if (!feedbackText.trim()) return;
    send({ area: "settings", op: "sendFeedback", message: feedbackText, email: feedbackEmail });
  };

  // While recording, listen on the window: the Change button is replaced by Cancel, so focus falls to the page body
  // and a handler on the section would never see a key.
  useEffect(() => {
    if (!s.hotkeyRecording) return;
    const onKey = (e: KeyboardEvent) => {
      const { send: out } = latest.current;
      e.preventDefault();
      e.stopPropagation();
      // A held key, an input method in the middle of a word, and a dead key are not a shortcut.
      if (e.repeat || e.isComposing || e.key === "Process" || e.key === "Dead") return;
      if (e.key === "Escape") {
        out({ area: "settings", op: "setHotkeyRecording", recording: false });
        return;
      }
      const h = hotkeyFromEvent(e);
      // A shortcut needs a modifier, except a function key (core/src/hotkey.rs validate).
      if (!h || (h.modifiers === 0 && !/^F\d+$/.test(h.key))) return;
      out({ area: "settings", op: "assignHotkey", ...h, doubleTap: false });
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [s.hotkeyRecording]);

  // The agent menu closes on Esc and on a click outside, and gives the keyboard back to its button.
  useEffect(() => {
    if (!mcpMenuOpen) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      e.stopPropagation();
      setMcpMenuOpen(false);
      setupBtnRef.current?.focus();
    };
    const onDown = (e: MouseEvent) => {
      const n = e.target as Node;
      if (agentMenuRef.current?.contains(n) || setupBtnRef.current?.contains(n)) return;
      setMcpMenuOpen(false);
    };
    window.addEventListener("keydown", onKey, true);
    window.addEventListener("mousedown", onDown, true);
    return () => {
      window.removeEventListener("keydown", onKey, true);
      window.removeEventListener("mousedown", onDown, true);
    };
  }, [mcpMenuOpen]);

  // The setup guide closes on Esc.
  useEffect(() => {
    if (!s.guideAgent) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      e.stopPropagation();
      latest.current.send({ area: "settings", op: "closeGuide" });
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [s.guideAgent]);

  const updateState = typeof s.updateState === "object" ? s.updateState : { type: s.updateState };

  return (
    <section className="lib-settings-page" data-testid="lib-frame-settings">
      <header className="lib-settings-header">
        <button
          type="button"
          className="lib-frame-btn lib-frame-back"
          data-testid="lib-frame-settings-back"
          onClick={() => send({ area: "frame", op: "leaveSettings" })}
        >
          <span className="lib-frame-chevron" aria-hidden="true" />
          {w("library.back")}
        </button>
        <h1 className="lib-settings-title">{w("menu_settings")}</h1>
      </header>

      {/* SAVING */}
      <div className="lib-settings-section" data-testid="lib-settings-sec-saving">
        <h2 className="lib-settings-section-title">{w("sec_saving")}</h2>
        <div className="lib-settings-card">
          {/* Save shortcut */}
          <div className="lib-settings-group" data-testid="lib-settings-row-shortcut">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("set_shortcut")}</span>
            </div>
            <div className="lib-settings-control">
              {s.hotkeyRecording ? (
                <>
                  <span className="lib-settings-row-detail">{w("hotkey_recording")}</span>
                  <button
                    type="button"
                    className="lib-btn"
                    data-testid="lib-settings-shortcut-cancel"
                    onClick={() => send({ area: "settings", op: "setHotkeyRecording", recording: false })}
                  >
                    {w("cancel")}
                  </button>
                </>
              ) : (
                <>
                  <div className="lib-settings-keycaps" data-testid="lib-settings-keycaps">
                    {s.hotkeyCaps.map((c, i) => (
                      <span key={i} className="lib-settings-cap">
                        {c}
                      </span>
                    ))}
                  </div>
                  <button
                    type="button"
                    className="lib-btn"
                    data-testid="lib-settings-shortcut-change"
                    onClick={() => send({ area: "settings", op: "setHotkeyRecording", recording: true })}
                  >
                    {w("hotkey_change")}
                  </button>
                  <button
                    type="button"
                    className="lib-btn"
                    data-testid="lib-settings-shortcut-reset"
                    onClick={() => send({ area: "settings", op: "resetHotkey" })}
                  >
                    {w("hotkey_reset")}
                  </button>
                </>
              )}
              <ShortcutDemo caps={s.hotkeyCaps} recording={s.hotkeyRecording} />
            </div>
          </div>
          {s.hotkeyProblem && (
            <div className="lib-settings-message" data-testid="lib-settings-shortcut-problem">
              {s.hotkeyProblem}
            </div>
          )}

          <div className="lib-settings-divider" />

          {/* Hot corner */}
          <div className="lib-settings-group" data-testid="lib-settings-row-corner">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("set_corner")}</span>
            </div>
            <div className="lib-settings-control">
              <select
                className="lib-settings-select"
                aria-label={w("set_corner")}
                data-testid="lib-settings-corner-select"
                value={s.corner ?? ""}
                onChange={(e) =>
                  send({
                    area: "settings",
                    op: "setCorner",
                    corner: e.target.value ? e.target.value : null,
                  })
                }
              >
                <option value="">{w("off")}</option>
                {s.corners.map((c) => (
                  <option key={c.corner} value={c.corner} disabled={!c.free}>
                    {c.title} {c.takenBy ? `(${c.takenBy})` : ""}
                  </option>
                ))}
              </select>
              <HotCornerDemo corner={s.corner} />
            </div>
          </div>

          <div className="lib-settings-divider" />

          {/* Nudge */}
          <div className="lib-settings-group" data-testid="lib-settings-row-nudge">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("set_nudge")}</span>
            </div>
            <div className="lib-settings-control">
              <label className="lib-settings-switch" data-testid="lib-settings-nudge-switch">
                <input
                  type="checkbox"
                  aria-label={w("set_nudge")}
                  checked={s.nudgeOn}
                  onChange={(e) => send({ area: "settings", op: "setNudge", on: e.target.checked })}
                />
                <span className="lib-settings-slider" />
              </label>
              <NudgeDemo isOn={s.nudgeOn} />
            </div>
          </div>
        </div>
      </div>

      {/* APP */}
      <div className="lib-settings-section" data-testid="lib-settings-sec-app">
        <h2 className="lib-settings-section-title">{w("sec_app")}</h2>
        <div className="lib-settings-card">
          {/* Display */}
          <div className="lib-settings-group" data-testid="lib-settings-row-display">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("set_display")}</span>
            </div>
            <div className="lib-settings-control">
              <div className="lib-settings-segmented" data-testid="lib-settings-display-picker">
                {(["automatic", "notch", "island", "off"] as const).map((mode) => (
                  <button
                    key={mode}
                    type="button"
                    aria-pressed={s.display === mode}
                    className={`lib-settings-segment-btn ${s.display === mode ? "active" : ""}`}
                    onClick={() => send({ area: "settings", op: "setDisplay", display: mode })}
                  >
                    {w(mode)}
                  </button>
                ))}
              </div>
              <DisplayDemo display={s.display} />
            </div>
          </div>

          <div className="lib-settings-divider" />

          {/* Auto-hide */}
          <div className="lib-settings-group" data-testid="lib-settings-row-autohide">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("set_auto_hide")}</span>
            </div>
            <div className="lib-settings-control">
              <label className="lib-settings-switch" data-testid="lib-settings-autohide-switch">
                <input
                  type="checkbox"
                  aria-label={w("set_auto_hide")}
                  checked={s.hideWhenIdle}
                  onChange={(e) => send({ area: "settings", op: "setHideWhenIdle", on: e.target.checked })}
                />
                <span className="lib-settings-slider" />
              </label>
              <AutoHideDemo isOn={s.hideWhenIdle} />
            </div>
          </div>

          <div className="lib-settings-divider" />

          {/* Open at login */}
          <div className="lib-settings-group" data-testid="lib-settings-row-login">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("set_login")}</span>
            </div>
            <div className="lib-settings-control">
              <label className="lib-settings-switch" data-testid="lib-settings-login-switch">
                <input
                  type="checkbox"
                  aria-label={w("set_login")}
                  checked={s.openAtLogin}
                  onChange={(e) => send({ area: "settings", op: "setLogin", on: e.target.checked })}
                />
                <span className="lib-settings-slider" />
              </label>
              <LoginDemo isOn={s.openAtLogin} />
            </div>
          </div>

          <div className="lib-settings-divider" />

          {/* Show in Taskbar/Dock */}
          <div className="lib-settings-group" data-testid="lib-settings-row-dock">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("set_dock")}</span>
            </div>
            <div className="lib-settings-control">
              <label className="lib-settings-switch" data-testid="lib-settings-dock-switch">
                <input
                  type="checkbox"
                  aria-label={w("set_dock")}
                  checked={s.showInDock}
                  onChange={(e) => send({ area: "settings", op: "setDock", on: e.target.checked })}
                />
                <span className="lib-settings-slider" />
              </label>
              <DockDemo isOn={s.showInDock} />
            </div>
          </div>
        </div>
      </div>

      {/* ACCESS */}
      <div className="lib-settings-section" data-testid="lib-settings-sec-access">
        <h2 className="lib-settings-section-title">{w("sec_access")}</h2>
        <div className="lib-settings-card">
          {/* Screen Recording */}
          <div className="lib-settings-group" data-testid="lib-settings-row-screen">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("set_access")}</span>
              <span className="lib-settings-row-detail">{s.screenAccess ? w("on") : w("off")}</span>
            </div>
            <div className="lib-settings-control">
              <button
                type="button"
                className="lib-btn"
                data-testid="lib-settings-screen-btn"
                onClick={() =>
                  send({ area: "settings", op: s.screenAccess ? "openSystemSettings" : "resetScreenAccess" })
                }
              >
                {s.screenAccess ? w("open_system_settings") : w("reset_screen")}
              </button>
              <ScreenRecordingDemo allowed={s.screenAccess} />
            </div>
          </div>

          <div className="lib-settings-divider" />

          {/* Save folder */}
          <div className="lib-settings-group" data-testid="lib-settings-row-folder">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("library.save_folder")}</span>
              <span className={`lib-settings-row-detail ${s.saveFolderMissing ? "is-error" : ""}`}>
                {s.saveFolder}
              </span>
            </div>
            <div className="lib-settings-control">
              <button
                type="button"
                className="lib-btn"
                data-testid="lib-settings-folder-change"
                onClick={async () => {
                  if (insideTauri()) {
                    try {
                      const target = (await invokeTauri("pick_folder")) as string | null;
                      if (target) {
                        send({ area: "settings", op: "chooseSaveFolder", path: target });
                      }
                      return;
                    } catch {
                      // Fallback to prompt if dialog invocation fails
                    }
                  }
                  const target = prompt("Enter folder path:", s.saveFolder);
                  if (target) {
                    send({ area: "settings", op: "chooseSaveFolder", path: target });
                  }
                }}
              >
                {w("library.change")}
              </button>
              {s.canUseDefaultFolder && (
                <button
                  type="button"
                  className="lib-btn"
                  data-testid="lib-settings-folder-default"
                  onClick={() => send({ area: "settings", op: "useDefaultFolder" })}
                >
                  {w("library.use_default")}
                </button>
              )}
              <button
                type="button"
                className="lib-btn"
                data-testid="lib-settings-folder-reveal"
                onClick={() => send({ area: "settings", op: "showInExplorer" })}
              >
                {w("show_in_finder")}
              </button>
            </div>
          </div>
          {s.saveFolderMissing && (
            <div className="lib-settings-message" data-testid="lib-settings-folder-missing">
              {w("library.save_folder_missing")}
            </div>
          )}
          {s.pendingMoveFolder && (
            <div className="lib-settings-message is-notice" data-testid="lib-settings-folder-move-ask">
              <span>{t("lib.move_ask_folder", s.pendingMoveFolder)}</span>
              <div style={{ display: "flex", gap: "8px" }}>
                <button
                  type="button"
                  className="lib-btn"
                  data-testid="lib-settings-move-files"
                  onClick={() => send({ area: "settings", op: "finishFolderChange", moveFiles: true })}
                >
                  {w("library.move_files")}
                </button>
                <button
                  type="button"
                  className="lib-btn"
                  data-testid="lib-settings-leave-files"
                  onClick={() => send({ area: "settings", op: "finishFolderChange", moveFiles: false })}
                >
                  {w("library.leave_them")}
                </button>
                <button
                  type="button"
                  className="lib-btn"
                  data-testid="lib-settings-cancel-move"
                  onClick={() => send({ area: "settings", op: "cancelFolderChange" })}
                >
                  {w("cancel")}
                </button>
              </div>
            </div>
          )}
        </div>
      </div>

      {/* CONNECTIONS */}
      <div className="lib-settings-section" data-testid="lib-settings-sec-connections">
        <h2 className="lib-settings-section-title">{w("sec_connections")}</h2>
        <div className="lib-settings-card">
          <div className="lib-settings-group" data-testid="lib-settings-row-agent">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("set_agent")}</span>
            </div>
            <div className="lib-settings-control">
              <button
                type="button"
                ref={setupBtnRef}
                className="lib-btn"
                aria-haspopup="true"
                aria-expanded={mcpMenuOpen}
                data-testid="lib-settings-copy-setup-btn"
                onClick={() => setMcpMenuOpen(!mcpMenuOpen)}
              >
                {w("copy_setup")}
              </button>
              <button
                type="button"
                className="lib-btn"
                data-testid="lib-settings-guide-btn"
                onClick={() => send({ area: "settings", op: "openGuide", agent: "Figma" })}
              >
                {w("set_guide")}
              </button>
            </div>
          </div>
          {mcpMenuOpen && (
            <div
              ref={agentMenuRef}
              style={{
                display: "flex",
                flexWrap: "wrap",
                gap: "8px",
                padding: "8px 16px 14px",
              }}
              data-testid="lib-settings-agent-menu"
            >
              {["Claude Code", "Codex", "Cursor", "VS Code", "Other"].map((agent) => (
                <button
                  key={agent}
                  type="button"
                  className="lib-btn"
                  data-testid={`lib-settings-agent-${agent.toLowerCase().replace(/\s+/g, "-")}`}
                  onClick={() => {
                    send({ area: "settings", op: "copyAgentSetup", agent });
                    setMcpMenuOpen(false);
                  }}
                >
                  {agent}
                </button>
              ))}
            </div>
          )}
        </div>
      </div>

      {/* FEEDBACK */}
      <div className="lib-settings-section" data-testid="lib-settings-sec-feedback">
        <h2 className="lib-settings-section-title">{w("sec_feedback")}</h2>
        <div className="lib-settings-card">
          <div className="lib-settings-feedback-form">
            <textarea
              className="lib-settings-textarea"
              aria-label={w("feedback_placeholder")}
              data-testid="lib-settings-feedback-text"
              placeholder={w("feedback_placeholder")}
              value={feedbackText}
              maxLength={5000}
              disabled={s.feedbackStatus === "sending"}
              onChange={(e) => setFeedbackText(e.target.value)}
            />
            <input
              type="email"
              className="lib-settings-input"
              aria-label={w("feedback_email_placeholder")}
              data-testid="lib-settings-feedback-email"
              placeholder={w("feedback_email_placeholder")}
              value={feedbackEmail}
              disabled={s.feedbackStatus === "sending"}
              onChange={(e) => setFeedbackEmail(e.target.value)}
            />
            <div className="lib-settings-feedback-footer">
              <span
                className={`lib-settings-feedback-status ${
                  s.feedbackStatus === "failed" || s.feedbackStatus === "badEmail" ? "is-error" : ""
                }`}
                data-testid="lib-settings-feedback-status"
              >
                {s.feedbackStatus === "sending" && w("feedback_sending")}
                {s.feedbackStatus === "sent" && w("feedback_sent")}
                {s.feedbackStatus === "badEmail" && w("feedback_bad_email")}
                {s.feedbackStatus === "failed" && w("feedback_failed")}
              </span>
              <button
                type="button"
                className="lib-btn"
                data-testid="lib-settings-feedback-send"
                disabled={!feedbackText.trim() || s.feedbackStatus === "sending"}
                onClick={handleSendFeedback}
              >
                {w("feedback_send")}
              </button>
            </div>
          </div>
        </div>
      </div>

      {/* ABOUT */}
      <div className="lib-settings-section" data-testid="lib-settings-sec-about">
        <h2 className="lib-settings-section-title">{w("sec_about")}</h2>
        <div className="lib-settings-card">
          {/* Version */}
          <div className="lib-settings-group" data-testid="lib-settings-row-version">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("about_version")}</span>
            </div>
            <div className="lib-settings-control">
              <span className="lib-settings-row-detail">{s.currentVersion}</span>
            </div>
          </div>

          <div className="lib-settings-divider" />

          {/* Developer */}
          <div className="lib-settings-group" data-testid="lib-settings-row-developer">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("about_developer")}</span>
            </div>
            <div className="lib-settings-control">
              <span className="lib-settings-row-detail">{w("about_developer_value")}</span>
            </div>
          </div>

          <div className="lib-settings-divider" />

          {/* Tutorial */}
          <div className="lib-settings-group" data-testid="lib-settings-row-tutorial">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("about_tutorial")}</span>
            </div>
            <div className="lib-settings-control">
              <button
                type="button"
                className="lib-btn"
                data-testid="lib-settings-view-tutorial"
                onClick={() => send({ area: "settings", op: "viewTutorial" })}
              >
                {w("about_view_tutorial")}
              </button>
            </div>
          </div>

          <div className="lib-settings-divider" />

          {/* Updates */}
          <div className="lib-settings-group" data-testid="lib-settings-row-updates">
            <div className="lib-settings-row-main">
              <span className="lib-settings-row-title">{w("about_updates")}</span>
            </div>
            <div className="lib-settings-control">
              <span className="lib-settings-row-detail" data-testid="lib-settings-update-status">
                {updateState.type === "checking" && w("about_checking")}
                {updateState.type === "upToDate" && w("about_up_to_date")}
                {updateState.type === "preparing" && w("about_downloading")}
                {updateState.type === "restarting" && w("about_restarting")}
                {updateState.type === "available" && t("about_available", (updateState as any).version)}
                {updateState.type === "ready" && t("about_ready", (updateState as any).version)}
              </span>

              {updateState.type === "available" && (updateState as any).canInstall && (
                <button
                  type="button"
                  className="lib-btn"
                  data-testid="lib-settings-update-btn"
                  onClick={() => send({ area: "settings", op: "installUpdate" })}
                >
                  {w("about_update")}
                </button>
              )}

              {((updateState.type === "available" && !(updateState as any).canInstall) ||
                updateState.type === "installFailed") && (
                <button
                  type="button"
                  className="lib-btn"
                  data-testid="lib-settings-download-btn"
                  onClick={() => send({ area: "settings", op: "openReleasePage" })}
                >
                  {w("about_download")}
                </button>
              )}

              {updateState.type === "ready" && (
                <button
                  type="button"
                  className="lib-btn"
                  data-testid="lib-settings-restart-btn"
                  onClick={() => send({ area: "settings", op: "restartToUpdate" })}
                >
                  {w("about_restart")}
                </button>
              )}

              <button
                type="button"
                className="lib-btn"
                data-testid="lib-settings-check-updates-btn"
                disabled={updateState.type === "checking"}
                onClick={() => send({ area: "settings", op: "checkForUpdates" })}
              >
                {w("about_check")}
              </button>
            </div>
          </div>
          {updateState.type === "installFailed" && (
            <div className="lib-settings-message" data-testid="lib-settings-install-failed">
              {w("about_install_failed")}
            </div>
          )}
          {updateState.type === "failed" && (
            <div className="lib-settings-message" data-testid="lib-settings-update-failed">
              {w("about_check_failed")}
            </div>
          )}
        </div>
      </div>

      {/* MCP Guide Modal */}
      {s.guideAgent && (
        <div className="lib-settings-guide-modal" data-testid="lib-settings-guide-modal">
          <div className="lib-settings-guide-dialog" role="dialog" aria-modal="true" aria-label={w("guide_title")}>
            <div className="lib-settings-guide-header">
              <h2>{w("guide_title")}</h2>
              <button
                type="button"
                className="lib-btn"
                autoFocus
                data-testid="lib-settings-guide-close"
                onClick={() => send({ area: "settings", op: "closeGuide" })}
              >
                {w("close")}
              </button>
            </div>
            <div style={{ display: "flex", gap: "8px" }}>
              {["Claude Code", "Cursor", "VS Code"].map((agent) => (
                <button
                  key={agent}
                  type="button"
                  className={`lib-btn ${selectedAgent === agent ? "active" : ""}`}
                  aria-pressed={selectedAgent === agent}
                  onClick={() => setSelectedAgent(agent)}
                >
                  {agent}
                </button>
              ))}
            </div>
            <div className="lib-settings-guide-snippet" data-testid="lib-settings-guide-snippet">
              {selectedAgent === "Claude Code"
                ? "claude mcp add --transport http figma https://mcp.figma.com/mcp"
                : selectedAgent === "Cursor"
                ? '{\n  "mcpServers": {\n    "figma": {\n      "url": "https://mcp.figma.com/mcp"\n    }\n  }\n}'
                : '{\n  "inputs": [],\n  "servers": {\n    "figma": {\n      "url": "https://mcp.figma.com/mcp",\n      "type": "http"\n    }\n  }\n}'}
            </div>
            <span style={{ fontSize: "12px", color: "rgba(255,255,255,0.6)" }}>{w("guide_step_sign_in")}</span>
          </div>
        </div>
      )}
    </section>
  );
}
