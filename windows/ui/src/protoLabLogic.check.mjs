// Plain node check for protoLabLogic.ts. Run from windows/ui:
//   node --experimental-strip-types src/protoLabLogic.check.mjs
// No packages. Needs a node that can strip types (22.6 or newer).
import assert from "node:assert/strict";
import {
  buildExport,
  countOutcomes,
  normaliseCatalogue,
  normaliseReport,
  parseStored,
  runnableSteps,
  stepKey,
  withObserved,
  withReport,
} from "./protoLabLogic.ts";

const cat = normaliseCatalogue([["island", ["a", "b"]], ["hotkey", []], ["bad"], 7, ["theme", ["x", 3]]]);
assert.deepEqual(cat, [["island", ["a", "b"]], ["hotkey", []], ["bad", []], ["theme", ["x"]]]);
assert.deepEqual(normaliseCatalogue(null), []);

const ok = normaliseReport({ module: "island", step: "a", outcome: "manual", detail: "Look.", data: { ms: 3 } }, "island", "a");
assert.equal(ok.outcome, "manual");
assert.deepEqual(ok.data, { ms: 3 });
assert.equal(normaliseReport({ outcome: "weird" }, "m", "s").outcome, "fail");
assert.equal(normaliseReport("text", "m", "s").outcome, "fail");

let state = {};
state = withReport(state, ok);
state = withReport(state, normaliseReport({ outcome: "pass", detail: "Fine." }, "island", "b"));
assert.equal(state[stepKey("island", "a")].observed, null);

// Merge observed state: set, toggle off, switch, unknown step ignored.
state = withObserved(state, "island", "a", "pass");
assert.equal(state["island/a"].observed, "pass");
state = withObserved(state, "island", "a", "fail");
assert.equal(state["island/a"].observed, "fail");
state = withObserved(state, "island", "a", "fail");
assert.equal(state["island/a"].observed, null);
assert.equal(withObserved(state, "island", "zzz", "pass"), state);
state = withObserved(state, "island", "a", "pass");
// Re-running clears what the person saw.
const rerun = withReport(state, ok);
assert.equal(rerun["island/a"].observed, null);

// Run-all skips steps whose last outcome was manual.
assert.deepEqual(runnableSteps(cat, state), [["island", "b"], ["theme", "x"]]);
assert.deepEqual(runnableSteps(cat, state, "theme"), [["theme", "x"]]);

assert.deepEqual(countOutcomes(cat, state), { total: 3, run: 2, pass: 1, fail: 0, manual: 1, skipped: 0 });

// Export: catalogue order, run steps only, exact shape.
const doc = buildExport(cat, state, "2026-01-01T00:00:00.000Z", "UA");
assert.deepEqual(Object.keys(doc), ["generated", "userAgent", "results"]);
assert.deepEqual(doc.results.map((r) => `${r.module}/${r.step}`), ["island/a", "island/b"]);
assert.deepEqual(Object.keys(doc.results[0]), ["module", "step", "outcome", "observed", "detail", "data"]);
assert.equal(doc.results[0].observed, "pass");
assert.equal(doc.results[1].observed, null);

// Storage round trip and bad input.
const back = parseStored(JSON.stringify(state));
assert.deepEqual(back, state);
assert.deepEqual(parseStored(null), {});
assert.deepEqual(parseStored("{not json"), {});
assert.deepEqual(parseStored(JSON.stringify({ k: { report: { outcome: "nope" } } })), {});

console.log("protoLabLogic: all checks passed");
