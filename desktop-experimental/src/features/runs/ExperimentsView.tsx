import type { EvaluationReport, Run } from "@mlstudio/shared-types";
import { useEffect, useMemo, useState } from "react";
import { useStore } from "zustand";
import { EvaluationPanel } from "./EvaluationPanel";
import { LineChart, tick, type Line } from "./LineChart";
import { RunForm } from "./RunForms";
import { bestOf, durationText, latestOf, seriesOf } from "./series";
import type { RunsStore } from "./store";

const COLORS = ["#2a7de1", "#e1692a", "#2e9e57", "#a23fd1", "#d1a31f", "#16a3b8", "#d12f6a", "#6b7280"];

const STATUS_COLOR: Record<string, string> = { running: "var(--accent)", completed: "#2e9e57", failed: "var(--danger)", cancelled: "var(--muted)" };

/** "train_loss" and "val_loss" are drawn in one "loss" chart. */
const split = (name: string): [string, string] => {
  const m = /^(train|val|valid|validation|test)_(.+)$/.exec(name);
  return m?.[1] && m[2] ? [m[2], m[1]] : [name, ""];
};

/** One chart per measured thing, one line per run (and per train/val part). */
export function chartsFor(runs: Run[]): { title: string; lines: Line[] }[] {
  const charts = new Map<string, Line[]>();
  let color = 0;
  const many = runs.length > 1;
  for (const run of runs) {
    for (const series of seriesOf(run)) {
      const [key, part] = split(series.name);
      const label = [many ? run.name : "", part || (many ? "" : series.name)].filter(Boolean).join(" · ") || series.name;
      const lines = charts.get(key) ?? [];
      lines.push({ label, color: COLORS[color++ % COLORS.length] ?? "#2a7de1", points: series.points });
      charts.set(key, lines);
    }
  }
  return [...charts].map(([title, lines]) => ({ title, lines }));
}

function Detail({ run, store, now, onRegister, loadReport }: { run: Run; store: RunsStore; now: number; onRegister?: (run: Run) => void; loadReport?: (runId: string) => Promise<EvaluationReport> }) {
  const compared = useStore(store, (s) => s.compared);
  const all = useStore(store, (s) => s.runs);
  const shown = useMemo(() => [run, ...all.filter((r) => compared.includes(r.id) && r.id !== run.id)], [run, all, compared]);
  const charts = chartsFor(shown);
  const summary = seriesOf(run);
  const resumable = run.kind === "train" && (run.status === "failed" || run.status === "cancelled" || run.status === "interrupted");
  const result = run.details && typeof run.details === "object" && !Array.isArray(run.details) ? Object.entries(run.details as Record<string, unknown>) : [];
  return (
    <div className="flex flex-col gap-3 p-3" aria-label="Run details">
      <div className="flex items-center gap-2">
        <h2 className="text-base font-semibold">{run.name}</h2>
        <span style={{ color: STATUS_COLOR[run.status] }}>{run.status}</span>
        <span className="muted">{run.kind} · {durationText(run, now)}</span>
        <span className="flex-1" />
        {run.status === "running" && <button className="btn" onClick={() => void store.getState().cancel(run.id)}>Cancel</button>}
        {resumable && <button className="btn" onClick={() => void store.getState().resume(run.id)}>Resume</button>}
        {onRegister && ["train", "convert", "load"].includes(run.kind) && run.status === "completed" && run.output && (
          <button className="btn" onClick={() => onRegister(run)}>Register this model</button>
        )}
        {run.status !== "running" && <button className="btn" onClick={() => void store.getState().remove(run.id)}>Delete record</button>}
      </div>
      {run.status === "running" && <progress value={run.progress} max={1} aria-label="Progress" style={{ width: "100%" }} />}
      {run.error && <div role="alert" style={{ color: "var(--danger)" }}>{run.error}</div>}
      {run.output && <div className="text-xs">Output: <code>{run.output}</code></div>}
      {summary.length > 0 && (
        <table className="text-xs" aria-label="Metrics summary">
          <thead><tr className="muted"><th align="left">Metric</th><th align="right">Latest</th><th align="right">Best</th><th align="right">At epoch</th></tr></thead>
          <tbody>
            {summary.map((s) => {
              const best = bestOf(s), last = latestOf(s);
              return (
                <tr key={s.name}>
                  <td>{s.name}</td><td align="right">{last ? tick(last.y) : ""}</td><td align="right">{best ? tick(best.y) : ""}</td><td align="right">{best?.x}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      )}
      {result.length > 0 && run.kind === "evaluate" && (
        <dl className="grid grid-cols-[160px_1fr] gap-y-1 text-xs" aria-label="Result">
          {result.map(([k, v]) => (<><dt key={`k${k}`} className="muted">{k}</dt><dd key={`v${k}`}>{typeof v === "object" ? JSON.stringify(v) : String(v)}</dd></>))}
        </dl>
      )}
      {loadReport && run.kind === "evaluate" && run.status === "completed" && <EvaluationPanel load={loadReport} runId={run.id} />}
      <div className="flex flex-wrap gap-4">
        {charts.map((c) => <LineChart key={c.title} title={c.title} lines={c.lines} />)}
      </div>
      {run.logTail && <pre className="max-h-48 overflow-auto rounded border p-2 text-xs" style={{ borderColor: "var(--line)" }} aria-label="Log">{run.logTail}</pre>}
      <details><summary className="muted text-xs">Settings</summary><pre className="text-xs">{JSON.stringify(run.config, null, 2)}</pre></details>
    </div>
  );
}

export function ExperimentsView({ store, onRegister, loadReport, datasetNames = [] }: { store: RunsStore; onRegister?: (run: Run) => void; loadReport?: (runId: string) => Promise<EvaluationReport>; datasetNames?: string[] }) {
  const { runs, selected, compared, error, loaded } = useStore(store);
  const [creating, setCreating] = useState(false);
  const [busy, setBusy] = useState(false);
  const [now, setNow] = useState(() => Date.now());
  const anyRunning = runs.some((r) => r.status === "running");
  useEffect(() => {
    if (!anyRunning) return;
    const t = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(t);
  }, [anyRunning]);
  const run = runs.find((r) => r.id === selected) ?? null;
  return (
    <div className="flex h-full" aria-label="Experiments">
      <div className="flex w-64 shrink-0 flex-col border-r" style={{ borderColor: "var(--line)" }}>
        <div className="p-2"><button className="btn btn-primary w-full" onClick={() => { setCreating(true); store.getState().select(null); }}>New run</button></div>
        <ul className="min-h-0 flex-1 overflow-auto" aria-label="Runs">
          {loaded && runs.length === 0 && <li className="muted p-3">No runs yet. Start a training or an evaluation.</li>}
          {runs.map((r) => (
            <li key={r.id} className="flex items-center gap-1 px-2 py-1" style={{ background: r.id === selected ? "var(--panel)" : undefined }}>
              <input type="checkbox" aria-label={`Compare ${r.name}`} checked={compared.includes(r.id)} onChange={() => store.getState().toggleCompare(r.id)} title="Draw with the selected run" />
              <button className="flex-1 truncate text-left" onClick={() => { setCreating(false); store.getState().select(r.id); }}>
                <span style={{ color: STATUS_COLOR[r.status] }}>●</span> {r.name} <span className="muted text-xs">{r.kind}</span>
              </button>
            </li>
          ))}
        </ul>
      </div>
      <div className="min-w-0 flex-1 overflow-auto">
        {error && (
          <div role="alert" className="flex gap-2 p-2" style={{ color: "var(--danger)" }}>
            <span className="flex-1">{error}</span>
            <button className="btn" onClick={() => store.getState().clearError()}>Dismiss</button>
          </div>
        )}
        {creating || (!run && runs.length === 0) ? (
          <RunForm busy={busy} datasetNames={datasetNames} onStart={async (request) => {
            setBusy(true);
            const started = await store.getState().start(request);
            setBusy(false);
            if (started) setCreating(false);
          }} />
        ) : run ? (
          <Detail run={run} store={store} now={now} onRegister={onRegister} loadReport={loadReport} />
        ) : (
          <div className="muted p-4">Choose a run on the left, or start a new one.</div>
        )}
      </div>
    </div>
  );
}
