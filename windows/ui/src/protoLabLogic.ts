// Pure helpers for the Proto Lab page. No React, no DOM, no Tauri, so they can be checked with plain node.
// Type-only imports and no enums, so `node` can run this file directly (see protoLabLogic.check.mjs).

export type Outcome = "pass" | "fail" | "manual" | "skipped";
/** What the person saw for a manual step. Null until they say. */
export type Observed = "pass" | "fail" | null;

export interface Report {
  module: string;
  step: string;
  outcome: Outcome;
  detail: string;
  data: unknown;
}

/** `[module, steps]` pairs, as `proto_catalogue` returns them. */
export type Catalogue = Array<[string, string[]]>;

export interface StepState {
  report: Report;
  observed: Observed;
}

/** Keyed by `stepKey(module, step)`. A missing key means the step has not been run. */
export type LabState = Record<string, StepState>;

export interface ExportResult {
  module: string;
  step: string;
  outcome: Outcome;
  observed: Observed;
  detail: string;
  data: unknown;
}

export interface ExportDoc {
  generated: string;
  userAgent: string;
  results: ExportResult[];
}

export interface Counts {
  total: number;
  run: number;
  pass: number;
  fail: number;
  manual: number;
  skipped: number;
}

const OUTCOMES: readonly string[] = ["pass", "fail", "manual", "skipped"];

export function stepKey(module: string, step: string): string {
  return `${module}/${step}`;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isOutcome(value: unknown): value is Outcome {
  return typeof value === "string" && OUTCOMES.includes(value);
}

/** Accept whatever the backend returns and keep only well formed `[module, [step, ...]]` pairs. */
export function normaliseCatalogue(raw: unknown): Catalogue {
  if (!Array.isArray(raw)) return [];
  const out: Catalogue = [];
  for (const entry of raw) {
    if (!Array.isArray(entry) || typeof entry[0] !== "string") continue;
    const steps = Array.isArray(entry[1]) ? entry[1].filter((s): s is string => typeof s === "string") : [];
    out.push([entry[0], steps]);
  }
  return out;
}

/** Turn a backend reply into a `Report`. A malformed reply becomes a fail so it is visible, never dropped. */
export function normaliseReport(raw: unknown, module: string, step: string): Report {
  if (!isRecord(raw) || !isOutcome(raw.outcome)) {
    return { module, step, outcome: "fail", detail: "The reply from the app was not a report.", data: null };
  }
  return {
    module,
    step,
    outcome: raw.outcome,
    detail: typeof raw.detail === "string" ? raw.detail : "",
    data: raw.data === undefined ? null : raw.data,
  };
}

/** Record a fresh report. Running a step again clears what the person saw before. */
export function withReport(state: LabState, report: Report): LabState {
  return { ...state, [stepKey(report.module, report.step)]: { report, observed: null } };
}

/** Record what the person saw. Choosing the same answer twice clears it. Unknown steps are ignored. */
export function withObserved(state: LabState, module: string, step: string, observed: "pass" | "fail"): LabState {
  const key = stepKey(module, step);
  const current = state[key];
  if (!current) return state;
  return { ...state, [key]: { ...current, observed: current.observed === observed ? null : observed } };
}

/** Steps a run-all button should run: every step except those whose last outcome was manual,
 *  because a manual step needs a person to act first. Optionally limited to one module. */
export function runnableSteps(catalogue: Catalogue, state: LabState, onlyModule?: string): Array<[string, string]> {
  const out: Array<[string, string]> = [];
  for (const [module, steps] of catalogue) {
    if (onlyModule !== undefined && module !== onlyModule) continue;
    for (const step of steps) {
      if (state[stepKey(module, step)]?.report.outcome === "manual") continue;
      out.push([module, step]);
    }
  }
  return out;
}

export function countOutcomes(catalogue: Catalogue, state: LabState): Counts {
  const counts: Counts = { total: 0, run: 0, pass: 0, fail: 0, manual: 0, skipped: 0 };
  for (const [module, steps] of catalogue) {
    for (const step of steps) {
      counts.total += 1;
      const entry = state[stepKey(module, step)];
      if (!entry) continue;
      counts.run += 1;
      counts[entry.report.outcome] += 1;
    }
  }
  return counts;
}

/** The file the owner sends back. Only steps that have been run are listed, in catalogue order.
 *  Everything comes from the reports and from the person's pass or fail choice. */
export function buildExport(catalogue: Catalogue, state: LabState, generated: string, userAgent: string): ExportDoc {
  const results: ExportResult[] = [];
  for (const [module, steps] of catalogue) {
    for (const step of steps) {
      const entry = state[stepKey(module, step)];
      if (!entry) continue;
      results.push({
        module,
        step,
        outcome: entry.report.outcome,
        observed: entry.observed,
        detail: entry.report.detail,
        data: entry.report.data,
      });
    }
  }
  return { generated, userAgent, results };
}

export function exportToText(doc: ExportDoc): string {
  return JSON.stringify(doc, null, 2);
}

/** Read the saved state back. Anything malformed is dropped, a bad save never breaks the page. */
export function parseStored(raw: string | null): LabState {
  if (!raw) return {};
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    return {};
  }
  if (!isRecord(parsed)) return {};
  const state: LabState = {};
  for (const [key, value] of Object.entries(parsed)) {
    if (!isRecord(value) || !isRecord(value.report)) continue;
    const r = value.report;
    if (typeof r.module !== "string" || typeof r.step !== "string" || !isOutcome(r.outcome)) continue;
    const observed: Observed = value.observed === "pass" || value.observed === "fail" ? value.observed : null;
    state[key] = {
      report: {
        module: r.module,
        step: r.step,
        outcome: r.outcome,
        detail: typeof r.detail === "string" ? r.detail : "",
        data: r.data === undefined ? null : r.data,
      },
      observed,
    };
  }
  return state;
}
