import { useEffect, useRef, useState } from "react";
import { fileSrc } from "../../appBridge.ts";
import type { LibProps } from "../props.ts";
import { readFileAsBase64 } from "../libBridge.ts";
import { itemById } from "../libTypes.ts";
import { t, w } from "../../words.ts";
import HandoffSection from "../handoff/HandoffSection.tsx";
import { ProjectTile } from "./ProjectTile.tsx";
import "./projects.css";

const ABOUT_PAUSE_MS = 800;

/**
 * Owner: the projects agent. One project's settings page (PRD 5.18): Done, name, About, thumbnail, facts, Make active,
 * Show project folder, Delete project with its confirm, and Hand off as the last section.
 * The name is saved on Return or on leaving the field. About is saved on leaving it and after 800 ms without typing.
 */
export default function ProjectSettingsPage(props: LibProps) {
  const { state, send } = props;
  const project = state.projects.find((p) => p.id === state.frame.project);
  const v = state.projectsArea;

  const [nameDraft, setNameDraft] = useState("");
  const [aboutDraft, setAboutDraft] = useState("");
  const [picking, setPicking] = useState(false);
  const aboutTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const aboutDirty = useRef(false);
  const imageInput = useRef<HTMLInputElement>(null);

  const id = project?.id ?? null;
  const savedName = project?.name ?? "";
  const savedAbout = project?.about ?? "";

  // A renamed project has a new id: the drafts follow what the model holds.
  useEffect(() => setNameDraft(savedName), [id, savedName]);
  useEffect(() => {
    if (!aboutDirty.current) setAboutDraft(savedAbout);
  }, [id, savedAbout]);
  useEffect(() => {
    setPicking(false);
  }, [id]);

  const sendAbout = (text: string) => {
    if (aboutTimer.current) clearTimeout(aboutTimer.current);
    aboutTimer.current = null;
    aboutDirty.current = false;
    if (id !== null && text.trim() !== savedAbout) send({ area: "projects", op: "setAbout", project: id, text });
  };
  // Leaving the page keeps what was typed.
  const latest = useRef({ id, text: aboutDraft, saved: savedAbout, send });
  latest.current = { id, text: aboutDraft, saved: savedAbout, send };
  useEffect(
    () => () => {
      if (aboutTimer.current) clearTimeout(aboutTimer.current);
      const l = latest.current;
      if (aboutDirty.current && l.id !== null && l.text.trim() !== l.saved) l.send({ area: "projects", op: "setAbout", project: l.id, text: l.text });
    },
    [],
  );

  const commitName = () => {
    if (id === null) return;
    const t2 = nameDraft.trim();
    if (t2 === "" || t2 === savedName) {
      setNameDraft(savedName);
      return;
    }
    send({ area: "projects", op: "renameProject", project: id, name: nameDraft });
  };

  if (!project || id === null) return <section data-area="projects" data-part="ProjectSettingsPage" data-testid="lib-projects-settings-page" />;

  const pictures = v.pictures.map((n) => itemById(state, n)).filter((i) => i !== undefined);

  return (
    <section className="lib-projects-page" data-area="projects" data-part="ProjectSettingsPage" data-testid="lib-projects-settings-page" aria-label={w("library.project_settings")}>
      <div className="lib-projects-page-top">
        <button type="button" className="lib-projects-button" data-testid="lib-projects-done" onClick={() => send({ area: "frame", op: "leaveProjectSettings" })}>
          <span className="lib-projects-chevron" aria-hidden="true" />
          {w("library.step_done")}
        </button>
      </div>

      <div className="lib-projects-block lib-projects-identity">
        <ProjectTile state={state} project={project} size={64} />
        <div className="lib-projects-identity-text">
          <input
            className="lib-projects-name"
            data-testid="lib-projects-name"
            type="text"
            value={nameDraft}
            aria-label={w("library.name_label")}
            onChange={(e) => setNameDraft(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter") {
                e.preventDefault();
                commitName();
              } else if (e.key === "Escape") {
                setNameDraft(savedName);
              }
            }}
            onBlur={commitName}
          />
          <span className="lib-projects-muted" data-testid="lib-projects-summary">
            {v.summary}
          </span>
        </div>
      </div>

      <div className="lib-projects-block">
        <label className="lib-projects-label" htmlFor="lib-projects-about">
          {w("library.about_label")}
        </label>
        <textarea
          id="lib-projects-about"
          className="lib-projects-about"
          data-testid="lib-projects-about"
          rows={4}
          value={aboutDraft}
          placeholder={w("library.about")}
          onChange={(e) => {
            const text = e.target.value;
            setAboutDraft(text);
            aboutDirty.current = true;
            if (aboutTimer.current) clearTimeout(aboutTimer.current);
            aboutTimer.current = setTimeout(() => sendAbout(text), ABOUT_PAUSE_MS);
          }}
          onBlur={() => sendAbout(aboutDraft)}
        />
      </div>

      <div className="lib-projects-block">
        <h2 className="lib-projects-label">{w("library.thumbnail")}</h2>
        <div className="lib-projects-actions">
          <button
            type="button"
            className="lib-projects-button"
            data-testid="lib-projects-choose-from"
            aria-expanded={picking}
            disabled={pictures.length === 0}
            onClick={() => setPicking((p) => !p)}
          >
            {w("library.choose_from_project")}
          </button>
          <button type="button" className="lib-projects-button" data-testid="lib-projects-choose-image" onClick={() => imageInput.current?.click()}>
            {w("library.choose_image")}
          </button>
          <button
            type="button"
            className="lib-projects-button"
            data-testid="lib-projects-automatic"
            disabled={!v.hasChosenThumbnail}
            onClick={() => {
              send({ area: "projects", op: "setThumbnail", project: id, item: null });
              setPicking(false);
            }}
          >
            {w("library.use_automatic")}
          </button>
          <input
            ref={imageInput}
            type="file"
            accept="image/*"
            hidden
            aria-label={w("library.choose_image")}
            data-testid="lib-projects-thumbnail-file"
            onChange={async (e) => {
              const file = e.target.files?.[0];
              e.target.value = "";
              if (!file) return;
              send({ area: "projects", op: "setThumbnailImage", project: id, file: { name: file.name, data: await readFileAsBase64(file) } });
              setPicking(false);
            }}
          />
        </div>
        {picking && pictures.length > 0 && (
          <div className="lib-projects-pictures" data-testid="lib-projects-pictures">
            {pictures.map((it) => {
              const chosen = v.chosenThumbnail === it.id;
              return (
                <button
                  key={it.id}
                  type="button"
                  className="lib-projects-picture"
                  data-testid={`lib-projects-picture-${it.id}`}
                  aria-pressed={chosen}
                  aria-label={`#${it.id} ${it.title}`}
                  onClick={() => {
                    send({ area: "projects", op: "setThumbnail", project: id, item: it.id });
                    setPicking(false);
                  }}
                >
                  {it.imagePath && <img src={fileSrc(it.imagePath)} alt="" aria-hidden="true" draggable={false} />}
                </button>
              );
            })}
          </div>
        )}
      </div>

      <div className="lib-projects-block">
        <dl className="lib-projects-facts" data-testid="lib-projects-facts">
          <dt>{w("library.with_note")}</dt>
          <dd>{v.withNote}</dd>
          {v.kinds && (
            <>
              <dt>{w("library.items_label")}</dt>
              <dd>{v.kinds}</dd>
            </>
          )}
        </dl>
      </div>

      <div className="lib-projects-block">
        <div className="lib-projects-actions">
          {project.active ? (
            <span className="lib-projects-active" data-testid="lib-projects-active">
              {t("lib.saves_will_go", project.name)}
            </span>
          ) : (
            <button type="button" className="lib-projects-button" data-testid="lib-projects-make-active" onClick={() => send({ area: "projects", op: "setActive", project: id })}>
              {t("lib.saves_will_go", project.name)}
            </button>
          )}
          <button type="button" className="lib-projects-button" data-testid="lib-projects-show-folder" onClick={() => send({ area: "projects", op: "showFolder", project: id })}>
            {w("library.show_project_folder")}
          </button>
          <button
            type="button"
            className="lib-projects-button lib-projects-danger"
            data-testid="lib-projects-delete"
            disabled={!v.canDelete}
            aria-describedby={v.canDelete ? undefined : "lib-projects-only"}
            onClick={() => send({ area: "projects", op: "askDeleteProject", project: id })}
          >
            {w("library.delete_project")}
          </button>
        </div>
        {!v.canDelete && (
          <p id="lib-projects-only" className="lib-projects-muted" data-testid="lib-projects-only">
            {w("library.only_project")}
          </p>
        )}
        {v.confirmingDelete && (
          <div className="lib-projects-confirm" role="alertdialog" aria-label={v.deleteAsk ?? undefined} data-testid="lib-projects-confirm">
            <p className="lib-projects-confirm-ask">{v.deleteAsk}</p>
            {v.savesWillGo && <p className="lib-projects-muted">{v.savesWillGo}</p>}
            <div className="lib-projects-actions">
              <button type="button" className="lib-projects-button" data-testid="lib-projects-cancel-delete" autoFocus onClick={() => send({ area: "projects", op: "cancelDeleteProject" })}>
                {w("cancel")}
              </button>
              <button type="button" className="lib-projects-button lib-projects-danger" data-testid="lib-projects-confirm-delete" onClick={() => send({ area: "projects", op: "deleteProject", project: id })}>
                {w("library.delete")}
              </button>
            </div>
          </div>
        )}
      </div>

      <HandoffSection {...props} />
    </section>
  );
}
