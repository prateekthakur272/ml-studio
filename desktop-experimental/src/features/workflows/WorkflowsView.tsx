import type { Step, StepState, Workflow, WorkflowRun } from "@mlstudio/shared-types";
import { useEffect, useMemo, useState } from "react";
import { useStore } from "zustand";
import { DatasetField, evaluateRequest, EvaluateFields, formFromConfig, trainRequest, TrainFields, type FormValues } from "../runs/RunForms";
import { freshId, layout, possibleNeeds } from "./graph";
import type { WorkflowsStore } from "./store";

const STATUS_COLOR: Record<string, string> = {
  running: "var(--accent)", completed: "#2e9e57", failed: "var(--danger)", cancelled: "var(--muted)", skipped: "var(--muted)", pending: "var(--line)",
};

/** The step states of a workflow run (the host stores them as JSON). */
export function stepStatesOf(run: WorkflowRun): StepState[] {
  const steps = (run.state as { steps?: unknown }).steps;
  return Array.isArray(steps) ? (steps as StepState[]).filter((s) => typeof s?.id === "string") : [];
}

/** JSON with the keys sorted, so two settings that say the same compare equal whatever order they were written in. */
export function canonical(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(canonical).join(",")}]`;
  if (typeof value === "object" && value !== null) {
    return `{${Object.entries(value).sort(([a], [b]) => a.localeCompare(b)).map(([k, v]) => `${JSON.stringify(k)}:${canonical(v)}`).join(",")}}`;
  }
  return JSON.stringify(value) ?? "null";
}

const NODE_W = 112, NODE_H = 34, GAP_X = 52, GAP_Y = 16;

export function StepGraph({ steps, states }: { steps: Step[]; states?: StepState[] }) {
  const { nodes, edges } = useMemo(() => layout(steps), [steps]);
  if (steps.length === 0) return null;
  const pos = new Map(nodes.map((n) => [n.id, { x: 8 + n.column * (NODE_W + GAP_X), y: 8 + n.row * (NODE_H + GAP_Y) }]));
  const width = 16 + (Math.max(...nodes.map((n) => n.column)) + 1) * (NODE_W + GAP_X) - GAP_X;
  const height = 16 + (Math.max(...nodes.map((n) => n.row)) + 1) * (NODE_H + GAP_Y) - GAP_Y;
  const statusOf = (id: string) => states?.find((s) => s.id === id)?.status;
  return (
    <svg viewBox={`0 0 ${width} ${height}`} role="img" aria-label="Step graph" style={{ width, maxWidth: "100%" }}>
      <defs><marker id="arrow" viewBox="0 0 6 6" refX="6" refY="3" markerWidth="6" markerHeight="6" orient="auto"><path d="M0,0 L6,3 L0,6 z" fill="var(--muted)" /></marker></defs>
      {edges.map((e) => {
        const a = pos.get(e.from), b = pos.get(e.to);
        if (!a || !b) return null;
        return <line key={`${e.from}>${e.to}`} x1={a.x + NODE_W} y1={a.y + NODE_H / 2} x2={b.x} y2={b.y + NODE_H / 2} stroke="var(--muted)" markerEnd="url(#arrow)" />;
      })}
      {steps.map((s) => {
        const p = pos.get(s.id);
        if (!p) return null;
        const status = statusOf(s.id);
        return (
          <g key={s.id} aria-label={`Graph step ${s.id}${status ? ` ${status}` : ""}`}>
            <rect x={p.x} y={p.y} width={NODE_W} height={NODE_H} rx="6" fill="var(--panel)" stroke={status ? STATUS_COLOR[status] : "var(--line)"} strokeWidth={status === "running" ? 2 : 1} />
            <text x={p.x + 8} y={p.y + 15} fontSize="11" fill="var(--text)">{s.id.length > 16 ? `${s.id.slice(0, 15)}…` : s.id}</text>
            <text x={p.x + 8} y={p.y + 28} fontSize="9" fill="var(--muted)">{s.kind}{status ? ` · ${status}` : ""}</text>
          </g>
        );
      })}
    </svg>
  );
}

function StepEditor({ step, steps, onChange, onProblem, onRemove, datasetNames }: {
  datasetNames: string[];
  step: Step; steps: Step[]; onChange: (s: Step) => void; onProblem: (id: string, problem: string | null) => void; onRemove: () => void;
}) {
  const [f, setF] = useState<FormValues>(() => ({ ...formFromConfig(step.config), name: "step" }));
  const [modelFrom, setModelFrom] = useState<string>(() => {
    const m = step.config.model as unknown;
    return typeof m === "object" && m !== null && "from" in m ? String((m as { from: unknown }).from) : "";
  });
  const set = (key: string) => (value: string) => setF((s) => ({ ...s, [key]: value }));
  const earlier = possibleNeeds(steps, step.id);
  const trained = earlier.filter((id) => steps.find((s) => s.id === id)?.kind === "train");

  // Every edit makes the settings again; one that is not valid yet (a half-typed number) is reported, not saved.
  const push = (form: FormValues, from: string, needs: string[]) => {
    const request = step.kind === "train" ? trainRequest(form) : evaluateRequest(from ? { ...form, modelFile: "/from-step" } : form);
    if (typeof request === "string") return onProblem(step.id, request);
    const config = { ...request.config };
    if (step.kind === "evaluate" && from) config.model = { from };
    onProblem(step.id, null);
    const nextNeeds = from && !needs.includes(from) ? [...needs, from] : needs;
    // A form that makes the settings the step already has changes nothing (opening a workflow is not an edit).
    if (canonical(config) === canonical(step.config) && canonical(nextNeeds) === canonical(step.needs)) return;
    onChange({ ...step, needs: nextNeeds, config });
  };
  useEffect(() => push(f, modelFrom, step.needs), [f, modelFrom]); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <fieldset className="flex flex-col gap-2 rounded border p-2" style={{ borderColor: "var(--line)" }} aria-label={`Step ${step.id}`}>
      <legend className="px-1 text-xs">{step.kind}</legend>
      <div className="flex items-end gap-2">
        <label className="flex flex-col gap-1"><span className="muted text-xs">Step id</span>
          <input className="input" aria-label="Step id" value={step.id} onChange={(e) => onChange({ ...step, id: e.target.value })} /></label>
        <span className="flex-1" />
        <button type="button" className="btn" onClick={onRemove}>Remove step</button>
      </div>
      {earlier.length > 0 && (
        <div className="flex flex-wrap gap-3 text-xs" aria-label="Runs after">
          <span className="muted">Runs after:</span>
          {earlier.map((id) => (
            <label key={id} className="flex items-center gap-1">
              <input type="checkbox" checked={step.needs.includes(id)} disabled={id === modelFrom}
                     onChange={(e) => onChange({ ...step, needs: e.target.checked ? [...step.needs, id] : step.needs.filter((n) => n !== id) })} /> {id}
            </label>
          ))}
        </div>
      )}
      <DatasetField value={f.dataset} onChange={set("dataset")} names={datasetNames} />
      {step.kind === "train" ? (
        <TrainFields f={f} set={set} setF={setF} />
      ) : (
        <>
          <label className="flex flex-col gap-1"><span className="muted text-xs">Model</span>
            <select className="input" aria-label="Model from" value={modelFrom} onChange={(e) => setModelFrom(e.target.value)}>
              <option value="">a model file…</option>
              {trained.map((id) => <option key={id} value={id}>the model made by step “{id}”</option>)}
            </select></label>
          <EvaluateFields f={f} set={set} modelField={modelFrom === ""} />
        </>
      )}
    </fieldset>
  );
}

function RunState({ run, store }: { run: WorkflowRun; store: WorkflowsStore }) {
  const states = stepStatesOf(run);
  return (
    <div className="flex flex-col gap-1 text-xs" aria-label="Workflow run">
      <div className="flex items-center gap-2">
        <span style={{ color: STATUS_COLOR[run.status] }}>● {run.status}</span>
        <span className="muted">{new Date(run.createdAt).toLocaleString()}</span>
        <span className="flex-1" />
        {run.status === "running" && <button className="btn" onClick={() => void store.getState().cancel(run.id)}>Cancel workflow</button>}
      </div>
      <ol>
        {states.map((s) => (
          <li key={s.id}>
            <span style={{ color: STATUS_COLOR[s.status] }}>{s.status}</span> · {s.id}
            {s.output && <span className="muted"> → {s.output}</span>}
            {s.error && <span style={{ color: "var(--danger)" }}> {s.error}</span>}
            {s.runId && <span className="muted"> (run in Experiments)</span>}
          </li>
        ))}
      </ol>
    </div>
  );
}

const blank = (): Workflow => ({ name: "", steps: [] });

export function WorkflowsView({ store, datasetNames = [] }: { store: WorkflowsStore; datasetNames?: string[] }) {
  const { workflows, problems: fileProblems, runs, selected, error, loaded } = useStore(store);
  const saved = workflows.find((w) => w.name === selected) ?? null;
  const [draft, setDraft] = useState<Workflow>(blank);
  const [creating, setCreating] = useState(false);
  const [problems, setProblems] = useState<Record<string, string | null>>({});
  const [revision, setRevision] = useState(0);
  // Another workflow chosen (or this one saved): start the draft again from what is saved.
  useEffect(() => {
    if (saved) {
      setDraft(structuredClone(saved));
      setCreating(false);
      setProblems({});
      setRevision((r) => r + 1);
    }
  }, [saved?.name]); // eslint-disable-line react-hooks/exhaustive-deps
  const editing = creating || saved !== null;
  const myRuns = runs.filter((r) => r.workflowName === (saved?.name ?? ""));
  const latest = myRuns[0];
  const problem = Object.values(problems).find(Boolean) ?? null;
  const dirty = saved ? canonical(saved) !== canonical(draft) : creating;
  const addStep = (kind: "train" | "evaluate") =>
    setDraft((d) => ({ ...d, steps: [...d.steps, { id: freshId(d.steps, kind), kind, needs: [], config: {} }] }));
  const renameStep = (index: number, next: Step) =>
    setDraft((d) => {
      const old = d.steps[index];
      if (!old) return d;
      // Renaming a step also renames what points at it.
      const renamed = old.id !== next.id;
      const fix = (s: Step): Step =>
        renamed ? { ...s, needs: s.needs.map((n) => (n === old.id ? next.id : n)), config: JSON.parse(JSON.stringify(s.config).replaceAll(`{"from":"${old.id}"}`, `{"from":"${next.id}"}`)) } : s;
      return { ...d, steps: d.steps.map((s, i) => (i === index ? next : fix(s))) };
    });

  return (
    <div className="flex h-full" aria-label="Workflows">
      <div className="flex w-56 shrink-0 flex-col border-r" style={{ borderColor: "var(--line)" }}>
        <div className="p-2"><button className="btn btn-primary w-full" onClick={() => { store.getState().select(null); setCreating(true); setDraft(blank()); setProblems({}); setRevision((r) => r + 1); }}>New workflow</button></div>
        <div className="px-2 pb-1"><button className="btn w-full" title="Read the workflows folder again (after editing a file by hand)" onClick={() => void store.getState().refresh()}>Reload files</button></div>
        {fileProblems.length > 0 && (
          <ul className="max-h-40 overflow-auto px-2 pb-2 text-xs" style={{ color: "var(--danger)" }} aria-label="Files with problems">
            {fileProblems.map((p) => (
              <li key={p.file}><strong>{p.file}</strong>{p.line !== null ? ` line ${p.line}${p.column !== null ? `, column ${p.column}` : ""}` : ""}: {p.message}</li>
            ))}
          </ul>
        )}
        <ul className="min-h-0 flex-1 overflow-auto" aria-label="Saved workflows">
          {loaded && workflows.length === 0 && <li className="muted p-3">No workflows yet. A workflow chains trainings and evaluations, and is a YAML file in the project's workflows folder.</li>}
          {workflows.map((w) => (
            <li key={w.name}><button className="w-full truncate px-3 py-1 text-left" style={{ background: w.name === selected ? "var(--panel)" : undefined }}
                                     onClick={() => { setCreating(false); store.getState().select(w.name); }}>{w.name}</button></li>
          ))}
        </ul>
      </div>
      <div className="min-w-0 flex-1 overflow-auto p-3">
        {error && (
          <div role="alert" className="mb-2 flex gap-2" style={{ color: "var(--danger)" }}>
            <span className="flex-1">{error}</span><button className="btn" onClick={() => store.getState().clearError()}>Dismiss</button>
          </div>
        )}
        {!editing ? (
          <div className="muted">Choose a workflow on the left, or make a new one.</div>
        ) : (
          <div className="flex max-w-2xl flex-col gap-3" key={revision}>
            <label className="flex flex-col gap-1"><span className="muted text-xs">Workflow name</span>
              <input className="input" aria-label="Workflow name" value={draft.name} onChange={(e) => setDraft({ ...draft, name: e.target.value })} /></label>
            <StepGraph steps={draft.steps} states={latest && latest.status === "running" ? stepStatesOf(latest) : undefined} />
            {draft.steps.map((step, i) => (
              <StepEditor key={i} datasetNames={datasetNames} step={step} steps={draft.steps}
                          onChange={(next) => renameStep(i, next)}
                          onProblem={(id, p) => setProblems((m) => (m[id] === p ? m : { ...m, [id]: p }))}
                          onRemove={() => setDraft((d) => ({ ...d, steps: d.steps.filter((_, j) => j !== i).map((s) => ({ ...s, needs: s.needs.filter((n) => n !== step.id) })) }))} />
            ))}
            <div className="flex gap-2">
              <button className="btn" onClick={() => addStep("train")}>Add a training step</button>
              <button className="btn" onClick={() => addStep("evaluate")}>Add an evaluation step</button>
            </div>
            {problem && <div role="alert" style={{ color: "var(--danger)" }}>{problem}</div>}
            <div className="flex gap-2">
              <button className="btn btn-primary" disabled={!!problem || !dirty} onClick={() => void store.getState().save(draft, saved?.name ?? null)}>Save</button>
              <button className="btn" disabled={!saved || dirty || latest?.status === "running"} title={dirty ? "Save first" : undefined} onClick={() => saved && void store.getState().start(saved.name)}>Run workflow</button>
              {saved && <button className="btn" onClick={() => void store.getState().remove(saved.name)}>Delete</button>}
            </div>
            {latest && (
              <section className="flex flex-col gap-2 border-t pt-2" style={{ borderColor: "var(--line)" }} aria-label="Runs of this workflow">
                <RunState run={latest} store={store} />
                {myRuns.length > 1 && (
                  <details><summary className="muted text-xs">Earlier runs ({myRuns.length - 1})</summary>
                    {myRuns.slice(1).map((r) => <RunState key={r.id} run={r} store={store} />)}</details>
                )}
              </section>
            )}
          </div>
        )}
      </div>
    </div>
  );
}
