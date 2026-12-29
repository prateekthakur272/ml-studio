import { useEffect, useMemo, useState } from "react";
import { ipc } from "../../ipc";
import { baseName } from "../../lib/paths";
import { CellView } from "./CellView";
import { createNotebookStore, type NotebookApi, type NotebookStore } from "./store";

/** The host's notebook commands, for one project. */
export function notebookApi(projectId: string): NotebookApi {
  return {
    read: (path) => ipc.readFile(projectId, path),
    save: (path, text, expected) => ipc.notebookSave(projectId, path, text, expected),
    trusted: (path) => ipc.notebookTrusted(projectId, path),
    trust: (path) => ipc.notebookTrust(projectId, path),
    execute: (path, code, onEvent) => ipc.notebookExecute(projectId, path, code, onEvent),
    interrupt: (path) => ipc.notebookInterrupt(projectId, path),
    restart: (path) => ipc.notebookRestart(projectId, path),
    stop: (path) => ipc.notebookStop(projectId, path),
    kernelState: (path) => ipc.notebookKernelState(projectId, path),
  };
}

export function useNotebookStore(projectId: string, path: string | null): NotebookStore | null {
  const store = useMemo(() => (path ? createNotebookStore(path, notebookApi(projectId)) : null), [projectId, path]);
  useEffect(() => {
    if (!store) return;
    void store.getState().load();
    // What is on screen is saved when the notebook is closed (or the window is).
    return () => {
      if (store.getState().dirty && !store.getState().conflict) void store.getState().save();
    };
  }, [store]);
  return store;
}

const KERNEL_LABEL: Record<string, string> = { none: "Kernel not started", starting: "Kernel starting…", idle: "Kernel ready", busy: "Kernel busy", dead: "Kernel stopped" };

export function NotebookView({ store }: { store: NotebookStore | null }) {
  if (!store) return <div className="grid h-full place-items-center p-4 text-center muted"><div><div className="font-medium" style={{ color: "var(--text)" }}>No notebook open</div><div>Choose a .ipynb file in the explorer, or create one with “New file”.</div></div></div>;
  return <Loaded store={store} />;
}

function Loaded({ store }: { store: NotebookStore }) {
  const status = store((s) => s.status);
  const error = store((s) => s.error);
  const nb = store((s) => s.notebook);
  const path = store((s) => s.path);
  const dirty = store((s) => s.dirty);
  const conflict = store((s) => s.conflict);
  const trusted = store((s) => s.trusted);
  const kernel = store((s) => s.kernel);
  const selected = store((s) => s.selected);
  const running = store((s) => s.running);
  const queue = store((s) => s.queue);
  const notice = store((s) => s.notice);
  const [editing, setEditing] = useState<Record<string, boolean>>({});
  const get = store.getState;

  // Saved a moment after the last edit, as Jupyter does; not while the file is in conflict.
  useEffect(() => {
    if (!dirty || conflict) return;
    const timer = setTimeout(() => void get().save(), 1500);
    return () => clearTimeout(timer);
  }, [dirty, conflict, nb, get]);

  if (status === "loading") return <div className="muted p-4">Opening the notebook…</div>;
  if (status === "error") return <div role="alert" className="p-4" style={{ color: "var(--danger)" }}>{error}</div>;
  if (!nb) return null;

  return (
    <div className="flex h-full flex-col">
      <div className="flex flex-wrap items-center gap-1 border-b px-3 py-1" style={{ borderColor: "var(--line)" }}>
        <span className="font-medium" title={path}>{baseName(path)}</span>
        <span className="muted">{dirty ? "Unsaved" : "Saved"}</span>
        <span className="ml-2 flex gap-1">
          <button className="btn" onClick={() => get().addCell(selected, "code")}>+ Code</button>
          <button className="btn" onClick={() => get().addCell(selected, "markdown")}>+ Markdown</button>
          <button className="btn" disabled={!trusted} onClick={() => get().runAll()}>Run all</button>
          <button className="btn" disabled={running === null} onClick={() => void get().interrupt()}>Interrupt</button>
          <button className="btn" onClick={() => void get().restart()} disabled={!trusted}>Restart</button>
          <button className="btn" onClick={() => get().clearOutputs()}>Clear outputs</button>
          <button className="btn" onClick={() => void get().save()} disabled={!dirty}>Save</button>
        </span>
        <span className="muted ml-auto" title={kernel ? `${kernel.python}\n${kernel.sandbox}` : undefined}>
          {KERNEL_LABEL[kernel?.state ?? "none"]}{kernel?.sandbox ? ` · ${kernel.sandbox}` : ""}
        </span>
      </div>

      {!trusted && (
        <div role="alert" className="flex items-center justify-between gap-2 px-3 py-1" style={{ background: "color-mix(in srgb, var(--danger) 10%, transparent)" }}>
          <span>This notebook is not trusted: it can be read, but its code will not run. Only trust notebooks whose code you are willing to run in this project (it runs confined to the project folder, without network access, unless the project allows more).</span>
          <button className="btn btn-primary shrink-0" onClick={() => void get().trust()}>Trust this notebook</button>
        </div>
      )}
      {conflict && (
        <div role="alert" className="flex items-center justify-between gap-2 px-3 py-1" style={{ background: "color-mix(in srgb, var(--danger) 10%, transparent)" }}>
          <span>This notebook changed on disk since you opened it, so your edits were not saved.</span>
          <span className="flex gap-1">
            <button className="btn" onClick={() => void get().load()}>Load from disk</button>
            <button className="btn" onClick={() => void get().save(true)}>Overwrite the file</button>
          </span>
        </div>
      )}
      {notice && (
        <div role="status" className="flex justify-between px-3 py-1" style={{ color: "var(--danger)" }}>
          <span>{notice}</span>
          <button className="underline" onClick={() => get().dismissNotice()}>Dismiss</button>
        </div>
      )}

      <div className="min-h-0 flex-1 overflow-auto p-3">
        {nb.cells.map((cell) => (
          <CellView
            key={cell.id}
            cell={cell}
            selected={selected === cell.id}
            editing={!!editing[cell.id]}
            running={running === cell.id}
            queued={queue.includes(cell.id)}
            onSelect={() => get().select(cell.id)}
            onEdit={(on) => setEditing((e) => ({ ...e, [cell.id]: on }))}
            onSource={(src) => get().setSource(cell.id, src)}
            onRun={() => get().run(cell.id)}
            onRunAdvance={() => get().runAndAdvance(cell.id)}
            onRunInsert={() => { get().run(cell.id); get().addCell(cell.id); }}
            onType={(t) => get().setType(cell.id, t)}
            onMove={(d) => get().moveCell(cell.id, d)}
            onDelete={() => get().deleteCell(cell.id)}
            onAddBelow={() => get().addCell(cell.id)}
            onClearOutputs={() => get().clearOutputs(cell.id)}
          />
        ))}
        <button className="btn" onClick={() => get().addCell(nb.cells.at(-1)?.id ?? null)}>+ Add a cell</button>
      </div>
    </div>
  );
}
