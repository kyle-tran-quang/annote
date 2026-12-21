import { useEffect, useRef, useState } from "react";
import type { LibProps } from "../props.ts";
import { readFileAsBase64 } from "../libBridge.ts";
import { w } from "../../words.ts";
import "./projects.css";

/** The files a drag carries, if it carries files at all. */
function hasFiles(e: DragEvent): boolean {
  return Array.from(e.dataTransfer?.types ?? []).includes("Files");
}

/**
 * Owner: the projects agent. The Add button, bottom right, with its menu: Note, Image, Screenshot, Paste screenshot.
 * Only in one project's Timeline or Arrange on the Library page: it draws nothing anywhere else.
 * Image opens the system's file choice. Files dropped on the window do the same, so this stays mounted for the drop too.
 */
export default function AddMenu({ state, send }: LibProps) {
  const { frame, projectsArea: v } = state;
  const allowed = frame.project !== null && frame.page === "library" && (frame.mode === "timeline" || frame.mode === "arrange");
  const [open, setOpen] = useState(false);
  const [dragging, setDragging] = useState(false);
  const root = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const files = useRef<HTMLInputElement>(null);
  const sendRef = useRef(send);
  sendRef.current = send;

  const addFiles = async (list: File[]) => {
    if (list.length === 0) return;
    const picked = await Promise.all(list.map(async (f) => ({ name: f.name, data: await readFileAsBase64(f) })));
    sendRef.current({ area: "projects", op: "addImages", files: picked });
  };
  const addFilesRef = useRef(addFiles);
  addFilesRef.current = addFiles;

  useEffect(() => {
    if (!allowed) {
      setOpen(false);
      setDragging(false);
    }
  }, [allowed]);

  // Dropping image files on the window body adds them (PRD 5.14).
  useEffect(() => {
    if (!allowed) return;
    let depth = 0;
    const over = (e: DragEvent) => {
      if (!hasFiles(e)) return;
      e.preventDefault();
    };
    const enter = (e: DragEvent) => {
      if (!hasFiles(e)) return;
      depth += 1;
      setDragging(true);
    };
    const leave = (e: DragEvent) => {
      if (!hasFiles(e)) return;
      depth = Math.max(0, depth - 1);
      if (depth === 0) setDragging(false);
    };
    const drop = (e: DragEvent) => {
      if (!hasFiles(e)) return;
      e.preventDefault();
      depth = 0;
      setDragging(false);
      void addFilesRef.current(Array.from(e.dataTransfer?.files ?? []));
    };
    document.addEventListener("dragover", over);
    document.addEventListener("dragenter", enter);
    document.addEventListener("dragleave", leave);
    document.addEventListener("drop", drop);
    return () => {
      document.removeEventListener("dragover", over);
      document.removeEventListener("dragenter", enter);
      document.removeEventListener("dragleave", leave);
      document.removeEventListener("drop", drop);
    };
  }, [allowed]);

  // The menu closes on a click elsewhere.
  useEffect(() => {
    if (!open) return;
    const away = (e: MouseEvent) => {
      if (root.current && !root.current.contains(e.target as Node)) setOpen(false);
    };
    document.addEventListener("mousedown", away);
    return () => document.removeEventListener("mousedown", away);
  }, [open]);

  useEffect(() => {
    if (open) root.current?.querySelector<HTMLButtonElement>('[role="menuitem"]:not(:disabled)')?.focus();
  }, [open]);

  if (!allowed) return null;

  const choose = (cmd: () => void) => {
    setOpen(false);
    button.current?.focus();
    cmd();
  };
  const onMenuKey = (e: React.KeyboardEvent) => {
    if (e.key === "Escape") {
      e.preventDefault();
      setOpen(false);
      button.current?.focus();
      return;
    }
    if (e.key === "Tab") {
      // Tab leaves the menu: it closes and the Tab goes on from the Add button.
      setOpen(false);
      button.current?.focus();
      return;
    }
    if (e.key !== "ArrowDown" && e.key !== "ArrowUp") return;
    e.preventDefault();
    const items = Array.from(root.current?.querySelectorAll<HTMLButtonElement>('[role="menuitem"]:not(:disabled)') ?? []);
    const at = items.indexOf(document.activeElement as HTMLButtonElement);
    const next = e.key === "ArrowDown" ? (at + 1) % items.length : (at - 1 + items.length) % items.length;
    items[next]?.focus();
  };

  return (
    <div ref={root} className="lib-projects-add" data-area="projects" data-part="AddMenu" data-testid="lib-projects-add" data-dragging={dragging ? "true" : undefined}>
      {open && (
        <div className="lib-projects-menu" role="menu" aria-label={w("library.add_to_project")} data-testid="lib-projects-menu" onKeyDown={onMenuKey}>
          <button type="button" role="menuitem" className="lib-projects-menuitem" data-testid="lib-projects-add-note" onClick={() => choose(() => send({ area: "projects", op: "addNote" }))}>
            {w("library.menu_note")}
          </button>
          <button type="button" role="menuitem" className="lib-projects-menuitem" data-testid="lib-projects-add-image" onClick={() => choose(() => files.current?.click())}>
            {w("library.menu_image")}
          </button>
          <button
            type="button"
            role="menuitem"
            className="lib-projects-menuitem"
            data-testid="lib-projects-add-screenshot"
            disabled={!v.canScreenshot}
            onClick={() => choose(() => send({ area: "projects", op: "screenshot" }))}
          >
            {w("library.menu_screenshot")}
          </button>
          <button
            type="button"
            role="menuitem"
            className="lib-projects-menuitem"
            data-testid="lib-projects-add-paste"
            disabled={!v.canPaste}
            onClick={() => choose(() => send({ area: "projects", op: "pasteScreenshot" }))}
          >
            {w("library.menu_paste_screenshot")}
          </button>
        </div>
      )}
      <button
        ref={button}
        type="button"
        className="lib-projects-add-button"
        data-testid="lib-projects-add-button"
        aria-label={w("library.add_to_project")}
        title={w("library.add_to_project")}
        aria-haspopup="menu"
        aria-expanded={open}
        onClick={() => setOpen((o) => !o)}
      >
        <span className="lib-projects-plus lib-projects-plus-on-accent" aria-hidden="true" />
      </button>
      <input
        ref={files}
        type="file"
        multiple
        accept="image/*"
        hidden
        data-testid="lib-projects-file-input"
        aria-label={w("library.add_images")}
        onChange={(e) => {
          const list = Array.from(e.target.files ?? []);
          e.target.value = "";
          void addFiles(list);
        }}
      />
    </div>
  );
}
