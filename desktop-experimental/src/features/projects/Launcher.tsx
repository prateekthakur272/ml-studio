import { open } from "@tauri-apps/plugin-dialog";
import { useEffect, useState } from "react";
import { ipc, on, toAppError } from "../../ipc";
import { useProjects } from "../../stores/projects";
import { SettingsDialog } from "../settings/SettingsDialog";

function ago(ms: number | null): string {
  if (!ms) return "never opened";
  const minutes = Math.round((Date.now() - ms) / 60000);
  if (minutes < 1) return "just now";
  if (minutes < 60) return `${minutes} min ago`;
  const hours = Math.round(minutes / 60);
  return hours < 48 ? `${hours} h ago` : `${Math.round(hours / 24)} days ago`;
}

async function pickFolder(title: string): Promise<string | null> {
  const chosen = await open({ directory: true, multiple: false, title });
  return typeof chosen === "string" ? chosen : null;
}

export function Launcher() {
  const { projects, loaded, error, refresh, attempt, clearError } = useProjects();
  const [creating, setCreating] = useState(false);
  const [name, setName] = useState("");
  const [location, setLocation] = useState<string | null>(null);
  /** Where the project would be made, or why not (asked of the host, which owns the naming rules). */
  const [target, setTarget] = useState<{ path: string } | { problem: string } | null>(null);
  const [showSettings, setShowSettings] = useState(false);
  const [renaming, setRenaming] = useState<{ id: string; name: string } | null>(null);

  useEffect(() => {
    if (!creating || !location || !name.trim()) {
      setTarget(null);
      return;
    }
    let live = true;
    ipc.projectFolderPreview(name, location).then(
      (path) => live && setTarget({ path }),
      (e) => live && setTarget({ problem: toAppError(e).message }),
    );
    return () => {
      live = false;
    };
  }, [creating, name, location]);

  useEffect(() => {
    void refresh();
    const unlisten = on("projects://changed", () => void refresh());
    return () => void unlisten.then((stop) => stop());
  }, [refresh]);

  const openWindow = (id: string) => attempt(() => ipc.openProjectWindow(id));

  return (
    <main className="flex h-full flex-col p-6">
      <header className="mb-4 flex items-center justify-between">
        <h1 className="text-xl font-semibold">ML Studio</h1>
        <div className="flex gap-2">
          <button className="btn" onClick={() => setShowSettings(true)}>Settings</button>
          <button
            className="btn"
            onClick={async () => {
              const chosen = await pickFolder("Open a project folder");
              if (!chosen) return;
              const project = await attempt(() => ipc.openProject(chosen));
              if (project) await openWindow(project.id);
            }}
          >
            Open folder…
          </button>
          <button className="btn btn-primary" onClick={() => setCreating(true)}>New project…</button>
        </div>
      </header>

      {error && (
        <div role="alert" className="mb-3 flex justify-between rounded border px-3 py-2"
             style={{ borderColor: "var(--danger)", color: "var(--danger)" }}>
          <span>{error.message}</span>
          <button className="underline" onClick={clearError}>Dismiss</button>
        </div>
      )}

      <h2 className="mb-2 font-medium muted">Recent projects</h2>
      <ul className="min-h-0 flex-1 overflow-auto rounded border" style={{ borderColor: "var(--line)" }}>
        {loaded && projects.length === 0 && (
          <li className="p-4 muted">No projects yet. Create one, or open a folder.</li>
        )}
        {projects.map((p) => (
          <li key={p.id} className="flex items-center gap-3 border-b px-3 py-2" style={{ borderColor: "var(--line)" }}>
            {renaming?.id === p.id ? (
              <input
                autoFocus
                className="input flex-1"
                aria-label="New name"
                value={renaming.name}
                onChange={(e) => setRenaming({ id: p.id, name: e.target.value })}
                onKeyDown={async (e) => {
                  if (e.key === "Escape") setRenaming(null);
                  if (e.key === "Enter") {
                    await attempt(() => ipc.renameProject(p.id, renaming.name));
                    setRenaming(null);
                  }
                }}
              />
            ) : (
              <button className="flex-1 text-left" onDoubleClick={() => openWindow(p.id)} onClick={() => openWindow(p.id)}>
                <div className="font-medium">{p.name}</div>
                <div className="muted text-xs">{p.rootPath} · {ago(p.lastOpenedAt)}</div>
              </button>
            )}
            <button className="btn" onClick={() => setRenaming({ id: p.id, name: p.name })}>Rename</button>
            <button className="btn" title="Removes it from the list; the folder stays"
                    onClick={() => attempt(() => ipc.removeProject(p.id))}>
              Remove
            </button>
          </li>
        ))}
      </ul>

      {creating && (
        <div role="dialog" aria-label="New project" className="fixed inset-0 grid place-items-center bg-black/40">
          <div className="w-[460px] rounded-lg border p-5" style={{ background: "var(--bg)", borderColor: "var(--line)" }}>
            <h2 className="mb-3 text-base font-semibold">New project</h2>
            <label className="mb-1 block" htmlFor="project-name">Name</label>
            <input id="project-name" className="input mb-3 w-full" value={name} onChange={(e) => setName(e.target.value)} />
            <div className="mb-4 flex items-center gap-2">
              <button className="btn" onClick={async () => setLocation((await pickFolder("Choose where to make the project folder")) ?? location)}>
                Choose location…
              </button>
              <span className="muted truncate">{location ?? "No location chosen"}</span>
            </div>
            {target && "path" in target && (
              <p className="mb-4 text-xs" aria-label="Project folder">A folder will be made and the project started in it:<br /><code>{target.path}</code></p>
            )}
            {target && "problem" in target && (
              <p className="mb-4 text-xs" role="alert" style={{ color: "var(--danger)" }}>{target.problem}</p>
            )}
            <div className="flex justify-end gap-2">
              <button className="btn" onClick={() => { setCreating(false); setName(""); setLocation(null); }}>Cancel</button>
              <button
                className="btn btn-primary"
                disabled={!name.trim() || !location || !target || "problem" in target}
                onClick={async () => {
                  const project = await attempt(() => ipc.createProject(name, location!));
                  if (!project) return;
                  setCreating(false); setName(""); setLocation(null);
                  await openWindow(project.id);
                }}
              >
                Create
              </button>
            </div>
          </div>
        </div>
      )}
      {showSettings && <SettingsDialog onClose={() => setShowSettings(false)} />}
    </main>
  );
}
