import React from "react";
import ReactDOM from "react-dom/client";
import App from "./App";
import ProtoLab from "./ProtoLab";
import IslandApp from "./island/IslandApp";
import LibraryApp from "./library/LibraryApp";
import FirstRunApp from "./firstrun/FirstRunApp";
import NoticeApp from "./notice/NoticeApp";

// The Proto Lab (sub-task 5) is shown when the address ends in #lab. The island window loads #island, the Library window #library. Everything else shows the app.
function Root() {
  const [hash, setHash] = React.useState(window.location.hash);

  React.useEffect(() => {
    const onHash = () => setHash(window.location.hash);
    window.addEventListener("hashchange", onHash);
    return () => window.removeEventListener("hashchange", onHash);
  }, []);

  if (hash === "#lab") return <ProtoLab />;
  if (hash === "#island") return <IslandApp />;
  if (hash === "#library") return <LibraryApp />;
  if (hash === "#firstrun") return <FirstRunApp />;
  if (hash === "#notice") return <NoticeApp />;
  return <App />;
}

ReactDOM.createRoot(document.getElementById("root")!).render(
  <React.StrictMode>
    <Root />
  </React.StrictMode>
);
