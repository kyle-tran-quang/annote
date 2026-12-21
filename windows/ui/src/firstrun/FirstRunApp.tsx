import { useEffect, useRef, useState } from "react";
import { w } from "../words.ts";
import { send } from "../appBridge.ts";
import { useAppState } from "../useAppState.ts";
import "./firstrun.css";

export type FirstRunStep = "welcome" | "allow" | "model" | "tryIt";

export default function FirstRunApp() {
  const [step, setStep] = useState<FirstRunStep>("welcome");
  const [screenGranted, setScreenGranted] = useState(true);
  const [voiceGranted, setVoiceGranted] = useState(true);
  const page = useRef<HTMLDivElement>(null);
  const { state } = useAppState();

  // A step button unmounts when it is used, which drops focus to the page body. Put it on the new step's main button.
  useEffect(() => {
    const root = page.current;
    (root?.querySelector<HTMLElement>("button.primary") ?? root?.querySelector<HTMLElement>("button"))?.focus();
  }, [step]);

  const handleClose = () => {
    send({ type: "closeCard", mode: "idle" }).catch(() => {});
    if (typeof window !== "undefined" && typeof window.close === "function") {
      window.close();
    }
  };

  return (
    <div className="firstrun-page" data-testid="firstrun-page" ref={page}>
      {/* WELCOME */}
      {step === "welcome" && (
        <>
          <div className="firstrun-content" data-testid="firstrun-step-welcome">
            <h1 className="firstrun-title">{w("welcome_title")}</h1>
            <div className="firstrun-examples-heading">{w("welcome_examples")}</div>
            <div className="firstrun-examples-grid">
              <div className="firstrun-example-card">
                <span className="firstrun-example-head">{w("welcome_uses.0.head")}</span>
                <span className="firstrun-example-body">{w("welcome_uses.0.line")}</span>
              </div>
              <div className="firstrun-example-card">
                <span className="firstrun-example-head">{w("welcome_uses.1.head")}</span>
                <span className="firstrun-example-body">{w("welcome_uses.1.line")}</span>
              </div>
              <div className="firstrun-example-card">
                <span className="firstrun-example-head">{w("welcome_uses.2.head")}</span>
                <span className="firstrun-example-body">{w("welcome_uses.2.line")}</span>
              </div>
            </div>
            <div className="firstrun-private-box">
              <span className="firstrun-private-head">{w("welcome_private_head")}</span>
              <span className="firstrun-private-body">{w("welcome_private")}</span>
            </div>
          </div>
          <div className="firstrun-footer" style={{ justifyContent: "flex-end" }}>
            <button
              type="button"
              className="firstrun-btn primary"
              data-testid="firstrun-btn-start"
              onClick={() => setStep("allow")}
            >
              {w("welcome_start")}
            </button>
          </div>
        </>
      )}

      {/* ALLOW */}
      {step === "allow" && (
        <>
          <div className="firstrun-content" data-testid="firstrun-step-allow">
            <h1 className="firstrun-title">{w("first_run_allow_title")}</h1>
            <div className="firstrun-perm-card">
              <div className="firstrun-perm-row">
                <div className="firstrun-perm-main">
                  <span className="firstrun-perm-name">{w("set_access")}</span>
                  <span className="firstrun-perm-why">{w("perm_screen_why")}</span>
                </div>
                {screenGranted ? (
                  <span style={{ fontSize: "13px", color: "var(--lib-text-2)" }}>{w("on")}</span>
                ) : (
                  <button
                    type="button"
                    className="firstrun-btn"
                    data-testid="firstrun-btn-allow-screen"
                    onClick={() => setScreenGranted(true)}
                  >
                    {w("first_run_allow")}
                  </button>
                )}
              </div>
              <div style={{ height: "1px", background: "var(--lib-hairline)", margin: "0 16px" }} />
              <div className="firstrun-perm-row">
                <div className="firstrun-perm-main">
                  <span className="firstrun-perm-name">{w("perm_voice")}</span>
                  <span className="firstrun-perm-why">{w("perm_voice_why")}</span>
                </div>
                {voiceGranted ? (
                  <span style={{ fontSize: "13px", color: "var(--lib-text-2)" }}>{w("on")}</span>
                ) : (
                  <button
                    type="button"
                    className="firstrun-btn"
                    data-testid="firstrun-btn-allow-voice"
                    onClick={() => setVoiceGranted(true)}
                  >
                    {w("first_run_allow")}
                  </button>
                )}
              </div>
            </div>
          </div>
          <div className="firstrun-footer" style={{ justifyContent: "flex-end" }}>
            <button
              type="button"
              className="firstrun-btn primary"
              data-testid="firstrun-btn-continue-allow"
              onClick={() => setStep("model")}
            >
              {w("first_run_continue")}
            </button>
          </div>
        </>
      )}

      {/* MODEL */}
      {step === "model" && (
        <>
          <div className="firstrun-content" data-testid="firstrun-step-model">
            <h1 className="firstrun-title">{w("first_run_model_title")}</h1>
            <p className="firstrun-subtitle">{w("first_run_model_why")}</p>
            <div className="firstrun-private-box">
              <span className="firstrun-private-body">{w("first_run_model_private")}</span>
            </div>
          </div>
          <div className="firstrun-footer">
            <button
              type="button"
              className="firstrun-btn"
              data-testid="firstrun-btn-skip-model"
              onClick={() => setStep("tryIt")}
            >
              {w("first_run_skip")}
            </button>
            <button
              type="button"
              className="firstrun-btn primary"
              data-testid="firstrun-btn-continue-model"
              onClick={() => setStep("tryIt")}
            >
              {w("first_run_continue")}
            </button>
          </div>
        </>
      )}

      {/* TRY IT */}
      {step === "tryIt" && (
        <>
          <div className="firstrun-content" data-testid="firstrun-step-try">
            <h1 className="firstrun-title">{w("first_run_try")}</h1>
            <div className="firstrun-try-box">
              <div className="lib-settings-keycaps" style={{ gap: "8px" }}>
                {state.hotkeyCaps.map((c, i) => (
                  <span key={i} className="lib-settings-cap large">{c}</span>
                ))}
              </div>
              <span className="firstrun-subtitle">{w("first_run_line")}</span>
            </div>
          </div>
          <div className="firstrun-footer" style={{ justifyContent: "flex-end" }}>
            <button
              type="button"
              className="firstrun-btn"
              data-testid="firstrun-btn-skip-try"
              onClick={handleClose}
            >
              {w("first_run_skip")}
            </button>
          </div>
        </>
      )}
    </div>
  );
}
