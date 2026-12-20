// Thin wrapper over Tauri's invoke. `@tauri-apps/api` is not installed, so this uses the global
// that Tauri puts on every page. In a plain browser (npm run dev) it falls back to a mock.

import { normaliseCatalogue, normaliseReport } from "./protoLabLogic";
import type { Catalogue, Report } from "./protoLabLogic";

type Invoke = (command: string, args?: Record<string, unknown>) => Promise<unknown>;

interface TauriGlobal {
  __TAURI_INTERNALS__?: { invoke?: Invoke };
}

function realInvoke(): Invoke | null {
  const internals = (window as unknown as TauriGlobal).__TAURI_INTERNALS__;
  return internals && typeof internals.invoke === "function" ? internals.invoke.bind(internals) : null;
}

export function insideTauri(): boolean {
  return realInvoke() !== null;
}

const NOT_TAURI = "Not running inside Tauri";

/** Two placeholder rows so the page can be built in a browser. Only used outside Tauri. */
const MOCK_CATALOGUE: Catalogue = [["browser_preview", ["first_example", "second_example"]]];

export async function loadCatalogue(): Promise<Catalogue> {
  const invoke = realInvoke();
  if (!invoke) return MOCK_CATALOGUE;
  return normaliseCatalogue(await invoke("proto_catalogue"));
}

export async function runStep(module: string, step: string): Promise<Report> {
  const invoke = realInvoke();
  if (!invoke) return { module, step, outcome: "skipped", detail: NOT_TAURI, data: null };
  try {
    return normaliseReport(await invoke("proto_run", { module, step }), module, step);
  } catch (err) {
    const why = typeof err === "string" ? err : err instanceof Error ? err.message : "no reason given";
    return { module, step, outcome: "fail", detail: `The step could not run: ${why}`, data: null };
  }
}
