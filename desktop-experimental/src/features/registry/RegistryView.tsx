import type { ModelVersion, Run } from "@mlstudio/shared-types";
import { open } from "@tauri-apps/plugin-dialog";
import { useState } from "react";
import { useStore } from "zustand";
import { formatSize } from "../models/format";
import { tick } from "../runs/LineChart";
import { groupByName, suggestName, type RegistryStore } from "./store";

const STAGES = ["none", "staging", "production", "archived"];
const STAGE_COLOR: Record<string, string> = { production: "#2e9e57", staging: "var(--accent)", archived: "var(--muted)", none: "var(--muted)" };

/** Up to three numbers the source run had when the model was registered. */
export function metricsText(metrics: unknown): string {
  if (typeof metrics !== "object" || metrics === null) return "";
  return Object.entries(metrics as Record<string, unknown>)
    .filter(([k, v]) => k !== "epoch" && typeof v === "number" && Number.isFinite(v))
    .slice(0, 3)
    .map(([k, v]) => `${k} ${tick(v as number)}`)
    .join(" · ");
}

function RegisterForm({ store, trainings }: { store: RegistryStore; trainings: Run[] }) {
  const [name, setName] = useState("");
  const [source, setSource] = useState<"file" | "run">(trainings.length > 0 ? "run" : "file");
  const [path, setPath] = useState("");
  const [runId, setRunId] = useState("");
  const [notes, setNotes] = useState("");
  const [problem, setProblem] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const submit = async () => {
    const chosen = trainings.find((r) => r.id === runId);
    const finalName = name.trim() || (chosen ? suggestName(chosen.name) : "");
    if (!finalName) return setProblem("Give the model a name.");
    if (source === "file" && !path.trim()) return setProblem("Choose a model file.");
    if (source === "run" && !chosen) return setProblem("Choose a finished training.");
    setProblem(null);
    setBusy(true);
    const made = await store.getState().register({ name: finalName, notes, tags: [], ...(source === "file" ? { path: path.trim() } : { runId }) });
    setBusy(false);
    if (made) {
      setName("");
      setPath("");
      setNotes("");
    }
  };
  return (
    <form className="flex max-w-xl flex-col gap-2 border-b p-3" style={{ borderColor: "var(--line)" }} aria-label="Register a model"
          onSubmit={(e) => { e.preventDefault(); void submit(); }}>
      <div className="flex gap-1">
        <button type="button" className="btn" aria-pressed={source === "run"} disabled={trainings.length === 0} onClick={() => setSource("run")}>From a finished training</button>
        <button type="button" className="btn" aria-pressed={source === "file"} onClick={() => setSource("file")}>From a file</button>
      </div>
      <label className="flex flex-col gap-1"><span className="muted text-xs">Model name (a new version if the name exists)</span>
        <input className="input" aria-label="Model name" value={name} onChange={(e) => setName(e.target.value)} /></label>
      {source === "run" ? (
        <label className="flex flex-col gap-1"><span className="muted text-xs">Training</span>
          <select className="input" aria-label="Training" value={runId} onChange={(e) => setRunId(e.target.value)}>
            <option value="">Choose…</option>
            {trainings.map((r) => <option key={r.id} value={r.id}>{r.name}</option>)}
          </select></label>
      ) : (
        <div className="flex gap-2">
          <input className="input flex-1" aria-label="Model file" placeholder="/full/path/to/model.onnx" value={path} onChange={(e) => setPath(e.target.value)} />
          <button type="button" className="btn" onClick={async () => {
            const chosen = await open({ multiple: false, directory: false, title: "Choose a model file" });
            if (typeof chosen === "string") setPath(chosen);
          }}>Browse…</button>
        </div>
      )}
      <label className="flex flex-col gap-1"><span className="muted text-xs">Notes (optional)</span>
        <input className="input" aria-label="Notes" value={notes} onChange={(e) => setNotes(e.target.value)} /></label>
      {problem && <div role="alert" style={{ color: "var(--danger)" }}>{problem}</div>}
      <div><button type="submit" className="btn btn-primary" disabled={busy}>Register</button></div>
    </form>
  );
}

function VersionRow({ v, store, runName }: { v: ModelVersion; store: RegistryStore; runName?: string }) {
  const check = useStore(store, (s) => s.checks[v.id]);
  const [editing, setEditing] = useState(false);
  const [tags, setTags] = useState(v.tags.join(", "));
  const [notes, setNotes] = useState(v.notes);
  const [sure, setSure] = useState(false);
  const [path, setPath] = useState<string | null>(null);
  const verdict =
    check === undefined ? null : check === "checking" ? "Checking…" : check.state === "intact" ? "✓ file is as registered" : check.state === "missing" ? "✗ file is missing" : "✗ file has changed";
  return (
    <li className="flex flex-col gap-1 border-t py-2 text-xs" style={{ borderColor: "var(--line)" }} aria-label={`${v.name} version ${v.version}`}>
      <div className="flex flex-wrap items-center gap-2">
        <strong>v{v.version}</strong>
        <select className="input" aria-label={`Stage of version ${v.version}`} value={v.stage} style={{ color: STAGE_COLOR[v.stage] }}
                onChange={(e) => void store.getState().setStage(v.id, e.target.value)}>
          {STAGES.map((s) => <option key={s}>{s}</option>)}
        </select>
        <span className="muted">{formatSize(v.sizeBytes)} · sha256 {v.sha256.slice(0, 8)} · {new Date(v.createdAt).toLocaleDateString()}</span>
        {runName && <span className="muted">from run “{runName}”</span>}
        <span className="flex-1" />
        <button className="btn" onClick={() => void store.getState().verify(v.id)}>Verify</button>
        <button className="btn" onClick={async () => setPath(await store.getState().filePath(v.id))}>Show path</button>
        <button className="btn" onClick={() => setEditing((e) => !e)}>{editing ? "Close" : "Edit"}</button>
        {sure ? (
          <>
            <button className="btn" onClick={() => void store.getState().remove(v.id)}>Really delete</button>
            <button className="btn" onClick={() => setSure(false)}>Keep</button>
          </>
        ) : (
          <button className="btn" onClick={() => setSure(true)}>Delete</button>
        )}
      </div>
      {metricsText(v.metrics) && <div className="muted">{metricsText(v.metrics)}</div>}
      {v.tags.length > 0 && <div>{v.tags.map((t) => <span key={t} className="mr-1 rounded border px-1" style={{ borderColor: "var(--line)" }}>{t}</span>)}</div>}
      {v.notes && !editing && <div>{v.notes}</div>}
      {verdict && <div role="status">{verdict}</div>}
      {path && <div>Path: <code>{path}</code></div>}
      {editing && (
        <form className="flex flex-col gap-1" onSubmit={async (e) => {
          e.preventDefault();
          const list = tags.split(",").map((t) => t.trim()).filter(Boolean);
          if (await store.getState().update(v.id, list, notes)) setEditing(false);
        }}>
          <input className="input" aria-label="Tags" placeholder="tags, separated by commas" value={tags} onChange={(e) => setTags(e.target.value)} />
          <textarea className="input" aria-label="Version notes" value={notes} onChange={(e) => setNotes(e.target.value)} />
          <div><button type="submit" className="btn btn-primary">Save</button></div>
        </form>
      )}
    </li>
  );
}

export function RegistryView({ store, runs }: { store: RegistryStore; runs: Run[] }) {
  const { models, error, loaded } = useStore(store);
  const groups = groupByName(models);
  const trainings = runs.filter((r) => r.kind === "train" && r.status === "completed" && r.output);
  const runName = (id: string | null) => (id ? runs.find((r) => r.id === id)?.name : undefined);
  return (
    <div className="flex h-full flex-col overflow-auto" aria-label="Model registry">
      {error && (
        <div role="alert" className="flex gap-2 p-2" style={{ color: "var(--danger)" }}>
          <span className="flex-1">{error}</span><button className="btn" onClick={() => store.getState().clearError()}>Dismiss</button>
        </div>
      )}
      <RegisterForm store={store} trainings={trainings} />
      <div className="p-3">
        {loaded && groups.length === 0 && <div className="muted">Nothing is registered yet. A registered model is a copy that later training cannot change.</div>}
        {groups.map((g) => (
          <section key={g.name} className="mb-4" aria-label={`Model ${g.name}`}>
            <h3 className="text-sm font-semibold">{g.name} <span className="muted text-xs">{g.versions.length} version{g.versions.length === 1 ? "" : "s"}{g.production ? ` · v${g.production.version} in production` : ""}</span></h3>
            <ul>{g.versions.map((v) => <VersionRow key={v.id} v={v} store={store} runName={runName(v.sourceRunId)} />)}</ul>
          </section>
        ))}
      </div>
    </div>
  );
}
