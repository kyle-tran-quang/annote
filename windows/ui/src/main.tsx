import React from "react";
import ReactDOM from "react-dom/client";
import IslandApp from "./island/IslandApp";
import LibraryApp from "./library/LibraryApp";
import FirstRunApp from "./firstrun/FirstRunApp";
import NoticeApp from "./notice/NoticeApp";
import { w } from "./words.ts";

// Install native Windows desktop environment hooks to eliminate webview quirks:
// - Disables default Chromium context menu (except on text fields)
// - Disables accidental browser navigation/reload (F5, Ctrl+R, Alt+Left/Right)
// - Disables accidental zoom (Ctrl++, Ctrl+-, Ctrl+0, Ctrl+wheel)
// - Disables drag ghosts on links and images
function installNativeShellGuards() {
  if (typeof window === "undefined") return;

  window.addEventListener("contextmenu", (e) => {
    const target = e.target as HTMLElement | null;
    const isTextInput =
      target instanceof HTMLInputElement ||
      target instanceof HTMLTextAreaElement ||
      Boolean(target?.isContentEditable);
    if (!isTextInput) {
      e.preventDefault();
    }
  });

  window.addEventListener("keydown", (e) => {
    // Prevent browser refresh (F5, Ctrl+R, Ctrl+Shift+R)
    if (e.key === "F5" || (e.ctrlKey && (e.key === "r" || e.key === "R"))) {
      e.preventDefault();
      return;
    }
    // Prevent browser zoom shortcuts (Ctrl++, Ctrl+-, Ctrl+0)
    if (
      e.ctrlKey &&
      (e.key === "+" ||
        e.key === "=" ||
        e.key === "-" ||
        e.key === "_" ||
        e.key === "0" ||
        e.code === "Numpad0" ||
        e.code === "NumpadAdd" ||
        e.code === "NumpadSubtract")
    ) {
      e.preventDefault();
      return;
    }
    // Prevent browser history navigation (Alt+ArrowLeft, Alt+ArrowRight) unless in an input
    if (e.altKey && (e.key === "ArrowLeft" || e.key === "ArrowRight")) {
      const target = e.target as HTMLElement | null;
      const isTextInput =
        target instanceof HTMLInputElement ||
        target instanceof HTMLTextAreaElement ||
        Boolean(target?.isContentEditable);
      if (!isTextInput) {
        e.preventDefault();
      }
    }
  });

  window.addEventListener(
    "wheel",
    (e) => {
      // Prevent browser pinch/ctrl-wheel zoom globally across the webview
      if (e.ctrlKey) {
        e.preventDefault();
      }
    },
    { passive: false }
  );

  window.addEventListener("dragstart", (e) => {
    const target = e.target as HTMLElement | null;
    if (target?.tagName === "IMG" || target?.tagName === "A") {
      e.preventDefault();
    }
  });
}

installNativeShellGuards();

// A render error must not unmount the tree and leave an empty, possibly transparent window. This shows a solid panel with a way back.
class ErrorBoundary extends React.Component<{ children: React.ReactNode }, { failed: boolean }> {
  state = { failed: false };
  static getDerivedStateFromError() {
    return { failed: true };
  }
  componentDidCatch(error: unknown) {
    console.error(error);
  }
  render() {
    if (!this.state.failed) return this.props.children;
    return (
      <div
        role="alert"
        style={{ background: "var(--lib-bg, #fff)", color: "var(--lib-text, #161616)", padding: 12, font: "14px var(--lib-font, sans-serif)" }}
      >
        <button type="button" onClick={() => this.setState({ failed: false })}>
          {w("library.try_again")}
        </button>
      </div>
    );
  }
}

// The Proto Lab (sub-task 5) is shown when the address ends in #lab, in a dev or test build only. A release build drops it.
// The island window loads #island, the Library window #library. Everything else shows the app.
const ProtoLab = import.meta.env.MODE !== "production" ? React.lazy(() => import("./ProtoLab")) : null;

function Root() {
  const [hash, setHash] = React.useState(window.location.hash);

  React.useEffect(() => {
    const onHash = () => setHash(window.location.hash);
    window.addEventListener("hashchange", onHash);
    return () => window.removeEventListener("hashchange", onHash);
  }, []);

  if (ProtoLab && hash === "#lab") {
    return (
      <React.Suspense fallback={null}>
        <ProtoLab />
      </React.Suspense>
    );
  }
  if (hash === "#island") return <IslandApp />;
  if (hash === "#library") return <LibraryApp />;
  if (hash === "#firstrun") return <FirstRunApp />;
  if (hash === "#notice") return <NoticeApp />;
  return <LibraryApp />;
}

ReactDOM.createRoot(document.getElementById("root")!).render(
  <React.StrictMode>
    <ErrorBoundary>
      <Root />
    </ErrorBoundary>
  </React.StrictMode>
);
