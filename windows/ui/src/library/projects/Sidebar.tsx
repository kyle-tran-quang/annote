import { useEffect, useRef, useState } from "react";
import type { LibProps } from "../props.ts";
import { t, w } from "../../words.ts";
import { ProjectTile } from "./ProjectTile.tsx";
import "./projects.css";

/**
 * Owner: the projects agent. The sidebar: All projects, the Projects heading, one row per project with its item count, New project
 * (a name field in place) and Settings. Choosing a project shows it and does not make it the active one. The active one is told in words.
 */
export default function Sidebar({ state, send }: LibProps) {
  const { frame, projects } = state;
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
  const onAll = frame.page === "library" && frame.project === null;

  return (
    <nav className="lib-projects-sidebar" data-area="projects" data-part="Sidebar" data-testid="lib-projects-sidebar" aria-label={w("library.sidebar")}>
      <div className="lib-projects-sidebar-list">
        <button
          type="button"
          className="lib-projects-row"
          data-testid="lib-projects-all"
          aria-current={onAll ? "page" : undefined}
          onClick={() => send({ area: "frame", op: "selectProject", project: null })}
        >
          <span className="lib-projects-row-name">{w("library.all_projects")}</span>
        </button>
        <h2 className="lib-projects-heading">{w("library.projects_heading")}</h2>
        {projects.map((p) => {
          const here = frame.page === "library" && frame.project === p.id;
          return (
            <button
              key={p.id}
              type="button"
              className="lib-projects-row"
              data-testid={`lib-projects-row-${p.id}`}
              data-active={p.active ? "true" : undefined}
              aria-current={here ? "page" : undefined}
              onClick={() => send({ area: "frame", op: "selectProject", project: p.id })}
            >
              <ProjectTile state={state} project={p} size={20} />
              <span className="lib-projects-row-text">
                <span className="lib-projects-row-name">{p.name}</span>
                {p.active && (
                  <span className="lib-projects-row-sub" data-testid={`lib-projects-active-${p.id}`}>
                    {t("lib.saves_will_go", p.name)}
                  </span>
                )}
              </span>
              <span className="lib-projects-row-count">{p.itemCount}</span>
            </button>
          );
        })}
        {naming ? (
          <div className="lib-projects-row lib-projects-row-editing" data-testid="lib-projects-new-row">
            <span className="lib-projects-plus" aria-hidden="true" />
            <input
              ref={input}
              className="lib-projects-field"
              data-testid="lib-projects-sidebar-new-name"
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
          <button type="button" className="lib-projects-row" data-testid="lib-projects-new" onClick={() => setNaming(true)}>
            <span className="lib-projects-plus" aria-hidden="true" />
            <span className="lib-projects-row-name">{w("library.new_project")}</span>
          </button>
        )}
      </div>
      <div className="lib-projects-sidebar-foot">
        <button
          type="button"
          className="lib-projects-row"
          data-testid="lib-projects-settings"
          aria-current={frame.page === "settings" ? "page" : undefined}
          onClick={() => send({ area: "frame", op: "showSettings" })}
        >
          <span className="lib-projects-row-name">{w("menu_settings")}</span>
        </button>
      </div>
    </nav>
  );
}
