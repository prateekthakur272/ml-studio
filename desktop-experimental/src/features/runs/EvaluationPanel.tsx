import type { Confusion, EvaluationReport } from "@mlstudio/shared-types";
import { useEffect, useState } from "react";
import { toAppError } from "../../ipc";
import { LineChart, tick } from "./LineChart";

const COLORS = ["#2a7de1", "#e1692a", "#2e9e57", "#a23fd1", "#d1a31f", "#16a3b8", "#d12f6a", "#6b7280"];
const pct = (v: number) => `${(v * 100).toFixed(1)}%`;
const NAMES: Record<string, string> = { accuracy: "Accuracy", precision: "Precision", recall: "Recall", f1: "F1", weighted_f1: "Weighted F1", calibration_error: "Calibration error", map: "mAP", map50: "mAP@50" };
/** Fractions in 0..1 are shown as percentages, other numbers as they are. */
const metricText = (name: string, v: number) => (name === "calibration_error" || name.startsWith("map") || ["accuracy", "precision", "recall", "f1", "weighted_f1"].includes(name) ? pct(v) : tick(v));

/** Each row of the matrix is a true class; a cell is shaded by its share of that row, and the diagonal is the right answers. */
export function ConfusionTable({ confusion }: { confusion: Confusion }) {
  return (
    <table className="text-xs" aria-label="Confusion matrix">
      <thead><tr><th className="muted" align="left">true ↓ / predicted →</th>{confusion.labels.map((l) => <th key={l} align="right" title={l}>{l.length > 10 ? `${l.slice(0, 9)}…` : l}</th>)}</tr></thead>
      <tbody>
        {confusion.matrix.map((row, r) => {
          const total = row.reduce((a, b) => a + b, 0) || 1;
          return (
            <tr key={confusion.labels[r]}>
              <th align="left" title={confusion.labels[r]}>{confusion.labels[r]}</th>
              {row.map((n, c) => (
                <td key={c} align="right" title={`${n} of ${total}`} style={{ background: n === 0 ? undefined : `color-mix(in srgb, ${r === c ? "#2e9e57" : "#e1692a"} ${Math.round((n / total) * 70) + 10}%, transparent)`, minWidth: 34 }}>{n}</td>
              ))}
            </tr>
          );
        })}
      </tbody>
    </table>
  );
}

function Histogram({ correct, wrong }: { correct: number[]; wrong: number[] }) {
  const max = Math.max(1, ...correct, ...wrong);
  return (
    <div className="flex items-end gap-1" style={{ height: 70 }} role="img" aria-label="Confidence of correct and wrong predictions">
      {correct.map((c, i) => (
        <div key={i} className="flex flex-1 flex-col justify-end" title={`${i * 10}–${i * 10 + 10}%: ${c} right, ${wrong[i] ?? 0} wrong`}>
          <div style={{ height: `${((wrong[i] ?? 0) / max) * 60}px`, background: "#e1692a" }} />
          <div style={{ height: `${(c / max) * 60}px`, background: "#2e9e57" }} />
          <span className="muted text-center" style={{ fontSize: 9 }}>{i * 10}</span>
        </div>
      ))}
    </div>
  );
}

export function ReportView({ report }: { report: EvaluationReport }) {
  const scoreNames = [...new Set(report.classes.flatMap((c) => Object.keys(c.scores)))];
  return (
    <div className="flex flex-col gap-3" aria-label="Evaluation result">
      <div className="flex flex-wrap gap-3" aria-label="Scores">
        {Object.entries(report.metrics).map(([name, v]) => (
          <div key={name} className="rounded border px-3 py-1" style={{ borderColor: "var(--line)" }}>
            <div className="muted text-xs">{NAMES[name] ?? name}</div>
            <div className="text-base font-semibold">{metricText(name, v)}</div>
          </div>
        ))}
      </div>
      <div className="muted text-xs">
        {report.evaluated.toLocaleString("en-US")} samples evaluated{report.skipped > 0 ? `, ${report.skipped} skipped` : ""}
        {report.split ? ` · split ${report.split}` : ""} · {report.seconds.toFixed(1)} s
      </div>
      {report.notes.map((n) => <div key={n} className="muted text-xs">{n}</div>)}
      {report.classes.length > 0 && (
        <table className="text-xs" aria-label="Scores by class">
          <thead><tr className="muted"><th align="left">Class</th><th align="right">Samples</th>{scoreNames.map((s) => <th key={s} align="right">{NAMES[s] ?? s}</th>)}</tr></thead>
          <tbody>
            {report.classes.map((c) => (
              <tr key={c.name}><td>{c.name}</td><td align="right">{c.support}</td>{scoreNames.map((s) => <td key={s} align="right">{c.scores[s] === undefined ? "" : metricText(s, c.scores[s])}</td>)}</tr>
            ))}
          </tbody>
        </table>
      )}
      {report.confusion && <ConfusionTable confusion={report.confusion} />}
      <div className="flex flex-wrap gap-4">
        {report.curves.length > 0 && (
          <LineChart title="Precision against recall" lines={report.curves.map((c, i) => ({ label: c.name, color: COLORS[i % COLORS.length] ?? "#2a7de1", points: c.points.map(([x, y]) => ({ x, y })) }))} />
        )}
        {report.confidenceCorrect.length > 0 && (
          <div style={{ width: 260 }}>
            <div className="text-xs">Confidence <span className="muted">(<span style={{ color: "#2e9e57" }}>right</span> / <span style={{ color: "#e1692a" }}>wrong</span>)</span></div>
            <Histogram correct={report.confidenceCorrect} wrong={report.confidenceWrong} />
          </div>
        )}
      </div>
      <div>
        <div className="text-xs"><strong>Mistakes</strong> <span className="muted">{report.mistakeCount === 0 ? "none" : `${report.mistakeCount.toLocaleString("en-US")}, the most confident first`}</span></div>
        {report.mistakes.length > 0 && (
          <table className="text-xs" aria-label="Mistakes">
            <thead><tr className="muted"><th align="left">Sample</th><th align="left">Truth</th><th align="left">Predicted</th><th align="right">Confidence</th></tr></thead>
            <tbody>{report.mistakes.slice(0, 50).map((m) => <tr key={m.id}><td>{m.id}</td><td>{m.truth}</td><td>{m.predicted}</td><td align="right">{pct(m.confidence)}</td></tr>)}</tbody>
          </table>
        )}
      </div>
    </div>
  );
}

/** The result of a finished evaluation, read from its run. */
export function EvaluationPanel({ load, runId }: { load: (runId: string) => Promise<EvaluationReport>; runId: string }) {
  const [report, setReport] = useState<EvaluationReport | null>(null);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    let live = true;
    setReport(null);
    setError(null);
    load(runId).then((r) => live && setReport(r), (e) => live && setError(toAppError(e).message));
    return () => {
      live = false;
    };
  }, [load, runId]);
  if (error) return <div role="alert" style={{ color: "var(--danger)" }}>{error}</div>;
  if (!report) return <div className="muted text-xs">Reading the result…</div>;
  return <ReportView report={report} />;
}
