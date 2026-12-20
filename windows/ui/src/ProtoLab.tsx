import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { insideTauri, loadCatalogue, runStep } from "./tauriBridge";
import {
  buildExport,
  countOutcomes,
  exportToText,
  parseStored,
  runnableSteps,
  stepKey,
  withObserved,
  withReport,
} from "./protoLabLogic";
import type { Catalogue, LabState, Outcome } from "./protoLabLogic";
import "./protoLab.css";

const STORAGE_KEY = "annote-proto-lab";

const OUTCOME_LABEL: Record<Outcome, string> = {
  pass: "Pass",
  fail: "Fail",
  manual: "Manual",
  skipped: "Skipped",
};

function readStored(): LabState {
  try {
    return parseStored(window.localStorage.getItem(STORAGE_KEY));
  } catch {
    return {};
  }
}

function Chip({ outcome }: { outcome: Outcome | null }) {
  const label = outcome ? OUTCOME_LABEL[outcome] : "Not run";
  return <span className={`lab-chip lab-chip-${outcome ?? "none"}`}>{label}</span>;
}

export default function ProtoLab() {
  const [catalogue, setCatalogue] = useState<Catalogue | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [state, setState] = useState<LabState>(readStored);
  const [running, setRunning] = useState<string | null>(null);
  const [batch, setBatch] = useState<string | null>(null);
  const [status, setStatus] = useState("");
  const stateRef = useRef(state);
  const stopRef = useRef(false);

  useEffect(() => {
    stateRef.current = state;
    try {
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
    } catch {
      // Saving is a convenience. The page still works without it.
    }
  }, [state]);

  useEffect(() => {
    let live = true;
    loadCatalogue().then(
      (c) => {
        if (live) setCatalogue(c);
      },
      (e: unknown) => {
        if (live) setLoadError(e instanceof Error ? e.message : "The list of prototypes did not load.");
      },
    );
    return () => {
      live = false;
    };
  }, []);

  const runOne = useCallback(async (module: string, step: string) => {
    setRunning(stepKey(module, step));
    const report = await runStep(module, step);
    setState((s) => withReport(s, report));
    setRunning(null);
    setStatus(`${module} ${step}: ${OUTCOME_LABEL[report.outcome]}.`);
  }, []);

  const runMany = useCallback(
    async (label: string, onlyModule?: string) => {
      if (!catalogue) return;
      stopRef.current = false;
      setBatch(label);
      const queue = runnableSteps(catalogue, stateRef.current, onlyModule);
      let done = 0;
      for (const [module, step] of queue) {
        if (stopRef.current) break;
        await runOne(module, step);
        done += 1;
      }
      setBatch(null);
      setStatus(`${stopRef.current ? "Stopped after" : "Finished"} ${done} of ${queue.length} steps.`);
    },
    [catalogue, runOne],
  );

  const counts = useMemo(() => (catalogue ? countOutcomes(catalogue, state) : null), [catalogue, state]);

  const exportText = useCallback(
    () => exportToText(buildExport(catalogue ?? [], state, new Date().toISOString(), navigator.userAgent)),
    [catalogue, state],
  );

  const copyResults = async () => {
    try {
      await navigator.clipboard.writeText(exportText());
      setStatus("Results copied.");
    } catch {
      setStatus("Copy did not work. Use Download results.json instead.");
    }
  };

  const downloadResults = () => {
    const url = URL.createObjectURL(new Blob([exportText()], { type: "application/json" }));
    const link = document.createElement("a");
    link.href = url;
    link.download = "results.json";
    document.body.appendChild(link);
    link.click();
    link.remove();
    URL.revokeObjectURL(url);
    setStatus("Results saved as results.json.");
  };

  const clearAll = () => {
    if (!window.confirm("Clear all saved results on this page?")) return;
    setState({});
    setStatus("Saved results cleared.");
  };

  const busy = running !== null || batch !== null;
  // Whatever the shell and theme steps said about this machine. Nothing here depends on those steps existing.
  const envLines = Object.values(state)
    .filter((e) => (e.report.module === "shell" || e.report.module === "theme") && e.report.outcome !== "skipped")
    .map((e) => `${e.report.module} ${e.report.step}: ${e.report.detail}`);

  return (
    <main className="lab">
      <h1>Proto Lab</h1>

      <section className="lab-block" aria-labelledby="lab-env">
        <h2 id="lab-env">This machine</h2>
        <dl className="lab-env">
          <dt>Running in</dt>
          <dd>{insideTauri() ? "Annote for Windows" : "A browser preview. Steps will report Skipped."}</dd>
          <dt>User agent</dt>
          <dd className="lab-mono">{navigator.userAgent}</dd>
          <dt>Colour scheme</dt>
          <dd>{window.matchMedia("(prefers-color-scheme: dark)").matches ? "Dark" : "Light"}</dd>
        </dl>
        {envLines.length > 0 && (
          <ul className="lab-env-lines">
            {envLines.map((line) => (
              <li key={line}>{line}</li>
            ))}
          </ul>
        )}
      </section>

      <section className="lab-block" aria-labelledby="lab-all">
        <h2 id="lab-all">All steps</h2>
        {counts && (
          <p>
            {counts.run} of {counts.total} run. Pass {counts.pass}, fail {counts.fail}, manual {counts.manual},
            skipped {counts.skipped}.
          </p>
        )}
        <div className="lab-actions">
          <button type="button" disabled={busy || !catalogue} onClick={() => runMany("all")}>
            Run all non-manual steps
          </button>
          {batch !== null && (
            <button
              type="button"
              onClick={() => {
                stopRef.current = true;
              }}
            >
              Stop after this step
            </button>
          )}
          <button type="button" disabled={!catalogue} onClick={copyResults}>
            Copy results JSON
          </button>
          <button type="button" disabled={!catalogue} onClick={downloadResults}>
            Download results.json
          </button>
          <button type="button" disabled={busy} onClick={clearAll}>
            Clear saved results
          </button>
        </div>
        <p className="lab-note">
          A step is treated as manual once it has reported Manual, and run all skips it. On a first run every step
          goes once, so be ready for steps that ask for a key press or a pointer move.
        </p>
      </section>

      <div aria-live="polite" role="status" className="lab-status">
        {status}
      </div>

      {loadError && <p className="lab-error">{loadError}</p>}
      {!catalogue && !loadError && <p>Loading the list of prototypes.</p>}

      {catalogue?.map(([module, steps]) => (
        <section key={module} className="lab-block" aria-labelledby={`lab-m-${module}`}>
          <div className="lab-module-head">
            <h2 id={`lab-m-${module}`} className="lab-mono">
              {module}
            </h2>
            <button
              type="button"
              disabled={busy || steps.length === 0}
              onClick={() => runMany(module, module)}
              aria-label={`Run all non-manual steps in ${module}`}
            >
              Run all non-manual steps
            </button>
          </div>
          {steps.length === 0 && <p className="lab-note">No steps yet.</p>}
          <ul className="lab-steps">
            {steps.map((step) => {
              const key = stepKey(module, step);
              const entry = state[key];
              const isRunning = running === key;
              return (
                <li key={key} className="lab-step">
                  <div className="lab-step-head">
                    <span className="lab-mono lab-step-name">{step}</span>
                    {isRunning ? (
                      <span className="lab-chip lab-chip-running">Running</span>
                    ) : (
                      <Chip outcome={entry?.report.outcome ?? null} />
                    )}
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() => runOne(module, step)}
                      aria-label={`Run ${module} ${step}`}
                    >
                      Run
                    </button>
                  </div>
                  {entry && (
                    <div className="lab-step-body">
                      <p className="lab-detail">{entry.report.detail}</p>
                      {entry.report.outcome === "manual" && (
                        <div className="lab-observed" role="group" aria-label={`What you saw for ${module} ${step}`}>
                          <span>What did you see?</span>
                          <button
                            type="button"
                            aria-pressed={entry.observed === "pass"}
                            onClick={() => setState((s) => withObserved(s, module, step, "pass"))}
                          >
                            Pass
                          </button>
                          <button
                            type="button"
                            aria-pressed={entry.observed === "fail"}
                            onClick={() => setState((s) => withObserved(s, module, step, "fail"))}
                          >
                            Fail
                          </button>
                          <span className="lab-observed-word">
                            {entry.observed === null ? "Not recorded" : `Recorded ${entry.observed}`}
                          </span>
                        </div>
                      )}
                      {entry.report.data !== null && entry.report.data !== undefined && (
                        <details className="lab-data">
                          <summary>Data</summary>
                          <pre>{JSON.stringify(entry.report.data, null, 2)}</pre>
                        </details>
                      )}
                    </div>
                  )}
                </li>
              );
            })}
          </ul>
        </section>
      ))}
    </main>
  );
}
