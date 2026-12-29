import { useEffect } from "react";
import { on, setAccessAsker } from "../ipc";
import { useSettings, resolveTheme } from "../stores/settings";
import { Launcher } from "../features/projects/Launcher";
import { Workbench } from "../workbench/Workbench";
import { AccessDialog } from "../features/access/AccessDialog";
import { useAccessPrompt } from "../features/access/prompt";

/** A window is a launcher, or the workbench of the project named in its URL. */
export function projectIdFromSearch(search: string): string | null {
  return new URLSearchParams(search).get("project");
}

export function App() {
  const { settings, load, apply } = useSettings();
  const projectId = projectIdFromSearch(window.location.search);

  // Actions that need a file the project may not read yet ask here, and carry on once it is allowed.
  useEffect(() => {
    setAccessAsker((id, paths, mount) => useAccessPrompt.getState().ask(id, paths, mount));
    return () => setAccessAsker(null);
  }, []);

  useEffect(() => {
    void load();
    const unlisten = on<typeof settings>("settings://changed", apply);
    return () => void unlisten.then((stop) => stop());
  }, [load, apply]);

  useEffect(() => {
    const media = window.matchMedia("(prefers-color-scheme: dark)");
    const set = () =>
      document.documentElement.setAttribute("data-theme", resolveTheme(settings.theme, media.matches));
    set();
    media.addEventListener("change", set);
    return () => media.removeEventListener("change", set);
  }, [settings.theme]);

  return (
    <>
      {projectId ? <Workbench projectId={projectId} /> : <Launcher />}
      <AccessDialog />
    </>
  );
}
