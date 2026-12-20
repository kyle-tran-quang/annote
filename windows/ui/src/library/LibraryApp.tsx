import { useEffect } from "react";
import "./tokens.css";
import "./frame/library.css";
import { useLibState } from "./useLibState.ts";
import Toolbar from "./frame/Toolbar.tsx";
import Settings from "./frame/Settings.tsx";
import Sidebar from "./projects/Sidebar.tsx";
import ProjectGrid from "./projects/ProjectGrid.tsx";
import ProjectSettingsPage from "./projects/ProjectSettingsPage.tsx";
import Timeline from "./timeline/Timeline.tsx";
import ItemPage from "./item/ItemPage.tsx";
import Themes from "./themes/Themes.tsx";
import Arrange from "./arrange/Arrange.tsx";
import AddMenu from "./projects/AddMenu.tsx";
import UndoBar from "./item/UndoBar.tsx";

/**
 * The Library window page (`index.html#library`). Owner: the frame agent. Holds no rules.
 * Which part draws what (the first match wins):
 *   frame.page settings                  Settings (sub-task 9 fills it)
 *   frame.page project                   ProjectSettingsPage (it mounts HandoffSection)
 *   frame.showsProjectGrid               ProjectGrid
 *   frame.selected                       ItemPage (it mounts PictureEditor while editor.open)
 *   frame.mode timeline | themes | arrange   Timeline | Themes | Arrange
 * Toolbar and Sidebar always show (the sidebar only when frame.sidebar is true). AddMenu (projects area) and UndoBar (item area) are
 * mounted over the body on every page and draw nothing when they have nothing to show: AddMenu decides for itself where it is allowed.
 * Only `.lib-body` scrolls: the toolbar stays put, and the sidebar sits in a fixed-height wrapper (see frame/library.css).
 */
export default function LibraryApp() {
  const props = useLibState();
  const { frame } = props.state;

  useEffect(() => {
    document.documentElement.classList.add("library");
  }, []);

  const body =
    frame.page === "settings" ? (
      <Settings {...props} />
    ) : frame.page === "project" ? (
      <ProjectSettingsPage {...props} />
    ) : frame.showsProjectGrid ? (
      <ProjectGrid {...props} />
    ) : frame.selected !== null ? (
      <ItemPage {...props} />
    ) : frame.mode === "themes" ? (
      <Themes {...props} />
    ) : frame.mode === "arrange" ? (
      <Arrange {...props} />
    ) : (
      <Timeline {...props} />
    );

  return (
    <div className="lib-root" data-testid="library">
      {frame.sidebar && (
        <div className="lib-frame-sidebar">
          <Sidebar {...props} />
        </div>
      )}
      <div className="lib-main">
        <Toolbar {...props} />
        <main className="lib-body">{body}</main>
        <AddMenu {...props} />
        <UndoBar {...props} />
      </div>
    </div>
  );
}
