import { useState } from "react";
import type { LibProps } from "../props.ts";
import { itemCount, w } from "../../words.ts";
import type { Scope } from "./types.ts";
import "./handoff.css";

const SCOPES: { scope: Scope; word: string }[] = [
  { scope: "everything", word: "library.everything" },
  { scope: "thisWeek", word: "library.this_week" },
  { scope: "story", word: "library.story" },
];

/** Hand off: pick what goes in the folder, write it, copy the prompt, open the folder in a program. Mounted by `ProjectSettingsPage`. */
export default function HandoffSection({ state, send }: LibProps) {
  const h = state.handoff;
  const [path, setPath] = useState("");
  if (h.project === null) return <section data-area="handoff" data-part="HandoffSection" data-testid="lib-handoff-section" />;

  const cmd = (op: "copyPrompt" | "open" | "reveal") => send({ area: "handoff", op });
  const canAdd = path.trim() !== "";
  const add = () => {
    if (!canAdd) return;
    send({ area: "handoff", op: "addTarget", name: "", path: path.trim() });
    setPath("");
  };

  return (
    <section className="lib-handoff" data-area="handoff" data-part="HandoffSection" data-testid="lib-handoff-section" aria-labelledby="lib-handoff-heading">
      <h2 className="lib-handoff-heading" id="lib-handoff-heading">
        {w("library.hand_off")}
      </h2>
      <p className="lib-handoff-text">{w("library.point_agent")}</p>

      <div className="lib-handoff-scopes" role="radiogroup" aria-label={w("library.hand_off")}>
        {SCOPES.map(({ scope, word }) => {
          const n = h.counts[scope];
          const isSelected = h.scope === scope;
          return (
            <button
              key={scope}
              type="button"
              role="radio"
              className="lib-handoff-scope"
              data-testid={`lib-handoff-scope-${scope}`}
              aria-checked={isSelected}
              aria-pressed={isSelected}
              disabled={n === 0}
              onClick={() => send({ area: "handoff", op: "setScope", scope })}
            >
              <span className="lib-handoff-scope-name">{w(word)}</span>
              <span className="lib-handoff-scope-count">{n}</span>
            </button>
          );
        })}
      </div>

      <p className="lib-handoff-path" data-testid="lib-handoff-folder">
        {h.folderPath}
      </p>
      <details className="lib-handoff-details">
        <summary className="lib-handoff-summary">{w("library.in_folder")}</summary>
        <ul className="lib-handoff-contents">
          <li>
            <span className="lib-handoff-file">HANDOFF.md</span> {w("library.folder_log")}
          </li>
          <li>
            <span className="lib-handoff-file">items/</span> {w("library.folder_items")}
          </li>
          <li>
            <span className="lib-handoff-file">images/</span> {w("library.folder_images")}
          </li>
        </ul>
      </details>

      <pre className="lib-handoff-prompt" data-testid="lib-handoff-prompt" tabIndex={0} aria-label={w("library.copy_prompt")}>
        {h.prompt}
      </pre>

      <div className="lib-handoff-actions">
        <button type="button" className="lib-handoff-button" data-testid="lib-handoff-copy" disabled={h.counts[h.scope] === 0} onClick={() => cmd("copyPrompt")}>
          {w("library.copy_prompt")}
        </button>
        <button type="button" className="lib-handoff-button" data-testid="lib-handoff-reveal" disabled={h.counts[h.scope] === 0} onClick={() => cmd("reveal")}>
          {w("library.show_in_finder")}
        </button>
        <button
          type="button"
          className="lib-handoff-button lib-handoff-primary"
          data-testid="lib-handoff-open"
          aria-label={`${w("library.open_folder_in")} ${h.selectedName ?? ""}`.trim()}
          disabled={h.selected === null || h.counts[h.scope] === 0}
          onClick={() => cmd("open")}
        >
          {w("library.open")}
        </button>
      </div>

      <p
        className={h.statusIsError ? "lib-handoff-status lib-handoff-error" : "lib-handoff-status"}
        data-testid="lib-handoff-status"
        role={h.statusIsError ? "alert" : "status"}
        aria-live={h.statusIsError ? "assertive" : "polite"}
      >
        {h.status}
      </p>
      {h.result && (
        <p className="lib-handoff-result" data-testid="lib-handoff-result">
          {itemCount(h.result.count)} {h.result.folder}
        </p>
      )}

      <ul className="lib-handoff-targets" aria-label={w("library.open_folder_in")} data-testid="lib-handoff-targets">
        {h.targets.map((t) => {
          const targetLabel = t.name.trim() || t.path;
          return (
            <li key={t.path} className="lib-handoff-target">
              <button
                type="button"
                className="lib-handoff-target-pick"
                data-testid="lib-handoff-target"
                aria-pressed={h.selected === t.path}
                aria-label={targetLabel}
                title={t.path}
                onClick={() => send({ area: "handoff", op: "selectTarget", path: t.path })}
              >
                {targetLabel}
              </button>
              <button
                type="button"
                className="lib-handoff-button"
                data-testid="lib-handoff-target-remove"
                aria-label={`${w("library.remove")} ${targetLabel}`}
                onClick={() => send({ area: "handoff", op: "removeTarget", path: t.path })}
              >
                {w("library.remove")}
              </button>
            </li>
          );
        })}
      </ul>

      <div className="lib-handoff-add">
        <input
          className="lib-handoff-field"
          data-testid="lib-handoff-path"
          type="text"
          value={path}
          aria-label={w("library.add_app")}
          placeholder={w("library.add_app")}
          onChange={(e) => setPath(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter") add();
          }}
        />
        <button type="button" className="lib-handoff-button" data-testid="lib-handoff-add" disabled={!canAdd} onClick={add}>
          {w("library.add_app")}
        </button>
      </div>
    </section>
  );
}
