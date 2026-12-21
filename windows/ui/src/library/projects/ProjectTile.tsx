import { useState } from "react";
import { fileSrc } from "../../appBridge.ts";
import type { LibProject, LibState } from "../libTypes.ts";
import "./projects.css";

/** The picture the project shows: the one the person chose, else its newest picture. `items` is newest first. Null gives the letter tile. */
export function coverPathFor(state: LibState, project: LibProject): string | null {
  if (project.coverPath) return project.coverPath;
  return state.items.find((i) => i.project === project.id && i.imagePath !== null)?.imagePath ?? null;
}

/** A square with the project's picture, or its first letter. Decorative: the name is always written beside it. */
export function ProjectTile({ state, project, size }: { state: LibState; project: LibProject; size: number }) {
  const path = coverPathFor(state, project);
  const [failed, setFailed] = useState<string | null>(null);
  const style = { width: size, height: size };
  return path && failed !== path ? (
    <img className="lib-projects-tile" style={style} src={fileSrc(path)} alt="" aria-hidden="true" draggable={false} onError={() => setFailed(path)} />
  ) : (
    <span className="lib-projects-tile lib-projects-tile-letter" style={{ ...style, fontSize: Math.round(size * 0.45) }} aria-hidden="true">
      {Array.from(project.name.trim())[0]?.toUpperCase() ?? ""}
    </span>
  );
}
