import { useEffect, useRef, useState } from "react";
import type { LibProps } from "../props.ts";
import { itemCount, w } from "../../words.ts";
import { ProjectTile } from "./ProjectTile.tsx";
import "./projects.css";

/**
 * Owner: the projects agent. The project grid (All projects). The first tile makes a project: it turns into a name field.
 * Return sends `createProject`, Esc or leaving an empty field closes it. A tile opens the project (`frame.selectProject`).
 */
export default function ProjectGrid({ state, send }: LibProps) {
  const [naming, setNaming] = useState(false);
  const [name, setName] = useState("");
  const input = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (naming) input.current?.focus();
  }, [naming]);

  const close = () => {
    setNaming(false);
    setName("");
  };

  return (
    <section className="lib-projects-grid" data-area="projects" data-part="ProjectGrid" data-testid="lib-projects-grid">
      {naming ? (
        <div className="lib-projects-card lib-projects-card-new" data-testid="lib-projects-new-tile">
          <span className="lib-projects-plus lib-projects-plus-large" aria-hidden="true" />
          <input
            ref={input}
            className="lib-projects-field"
            data-testid="lib-projects-new-name"
            type="text"
            value={name}
            placeholder={w("library.new_project")}
            aria-label={w("library.new_project")}
            onChange={(e) => setName(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter") {
                e.preventDefault();
                if (name.trim() !== "") {
                  send({ area: "projects", op: "createProject", name });
                  close();
                }
              } else if (e.key === "Escape") {
                e.preventDefault();
                close();
              }
            }}
            onBlur={() => {
              if (name.trim() === "") close();
            }}
          />
        </div>
      ) : (
        <button type="button" className="lib-projects-card lib-projects-card-new" data-testid="lib-projects-new-tile" onClick={() => setNaming(true)}>
          <span className="lib-projects-plus lib-projects-plus-large" aria-hidden="true" />
          <span className="lib-projects-card-name">{w("library.new_project")}</span>
        </button>
      )}
      {state.projects.map((p) => {
        const date = state.projectsArea.newestDates[p.id];
        return (
          <button
            key={p.id}
            type="button"
            className="lib-projects-card"
            data-testid={`lib-projects-tile-${p.id}`}
            data-active={p.active ? "true" : undefined}
            onClick={() => send({ area: "frame", op: "selectProject", project: p.id })}
          >
            <ProjectTile state={state} project={p} size={96} />
            <span className="lib-projects-card-name">{p.name}</span>
            <span className="lib-projects-card-facts">{date ? `${itemCount(p.itemCount)}, ${date}` : itemCount(p.itemCount)}</span>
          </button>
        );
      })}
      <ProjectUndo {...{ state, send }} />
    </section>
  );
}

/** The bar after a project was deleted: the words and Undo. It goes by itself after 6 seconds (the model stops honouring it then too). */
function ProjectUndo({ state, send }: LibProps) {
  const text = state.projectsArea.undoProject;
  const [visible, setVisible] = useState(false);

  useEffect(() => {
    if (!text) {
      setVisible(false);
      return;
    }
    setVisible(true);
    const timer = setTimeout(() => {
      setVisible(false);
      send({ area: "projects", op: "dismissProjectUndo" });
    }, 6000);
    return () => clearTimeout(timer);
    // `send` changes on every render of the hook, the text is what starts a new life for the bar.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [text]);

  if (!text || !visible) return null;
  return (
    <div className="lib-projects-undo" data-testid="lib-projects-undo" role="status">
      <span>{text}</span>
      <button type="button" className="lib-projects-undo-button" data-testid="lib-projects-undo-button" onClick={() => send({ area: "projects", op: "undoDeleteProject" })}>
        {w("undo")}
      </button>
      <button
        type="button"
        className="lib-projects-undo-dismiss"
        data-testid="lib-projects-undo-dismiss"
        aria-label={w("dismiss")}
        onClick={() => {
          setVisible(false);
          send({ area: "projects", op: "dismissProjectUndo" });
        }}
      >
        <span className="lib-projects-cross" aria-hidden="true" />
      </button>
    </div>
  );
}
