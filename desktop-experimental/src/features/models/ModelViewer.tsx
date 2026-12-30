import type { ModelOverview, Run, TensorInfo, TensorPreview } from "@mlstudio/shared-types";
import { open } from "@tauri-apps/plugin-dialog";
import { Fragment, useMemo, useState } from "react";
import { toAppError } from "../../ipc";
import { tick } from "../runs/LineChart";
import { formatCount, formatSize, isDangerWarning, shapeText } from "./format";
import { ConsentDialog, type ConsentKind } from "./ConsentDialog";
import { WeightsDialog, type WeightsOptions } from "./WeightsDialog";
import { layoutGraph, MAX_DRAWN, NODE_H, NODE_W } from "./graph";

export type ModelViewerApi = {
  overview: (path: string) => Promise<ModelOverview>;
  tensor: (path: string, name: string) => Promise<TensorPreview>;
  /** Starts a run that loads the file (which runs code from it) after the person agreed: `convert` makes ONNX, `load` SafeTensors. */
  start?: (kind: ConsentKind, source: string, shape: number[] | null) => Promise<Run>;
  /** Starts a run that makes a runnable ONNX model from a file of weights. Nothing in the file runs, so it needs no consent. */
  makeRunnable?: (source: string, options: WeightsOptions) => Promise<Run>;
};

/** A pickle that is not read in place is offered a sandboxed load. */
const LOADABLE = /\.(pkl|pickle|joblib)$/i;

type Tab = "tensors" | "graph" | "operators" | "io" | "details";

const FORMAT_NAMES: Record<string, string> = {
  onnx: "ONNX", pytorch: "PyTorch", tflite: "TensorFlow Lite", safetensors: "SafeTensors", gguf: "GGUF", keras: "Keras / HDF5", numpy: "NumPy",
};

function TensorValues({ preview }: { preview: TensorPreview }) {
  const stats = preview.stats && typeof preview.stats === "object" ? (preview.stats as Record<string, unknown>) : null;
  const shown = (v: unknown) => (typeof v === "number" ? tick(v) : String(v));
  return (
    <div className="flex flex-col gap-1 text-xs" aria-label="Tensor values">
      {stats && (
        <div className="flex flex-wrap gap-x-4">
          {["min", "max", "mean", "std", "nan_count", "inf_count", "zero_count"].filter((k) => k in stats).map((k) => (
            <span key={k}><span className="muted">{k.replace("_", " ")}</span> {shown(stats[k])}</span>
          ))}
          {stats.exact === false && <span className="muted">(from a sample)</span>}
        </div>
      )}
      {!stats && <div className="muted">Statistics could not be computed for this tensor.</div>}
      <code className="block max-h-40 overflow-auto break-all">{preview.values.map((v) => (typeof v === "number" ? tick(v) : String(v))).join("  ")}{preview.truncated ? "  …" : ""}</code>
      {preview.truncated && <div className="muted">The first {preview.values.length} values, in row-major order.</div>}
      {!preview.exact && <div className="muted">Some values are approximate. {preview.note}</div>}
    </div>
  );
}

function TensorRow({ t, selected, onSelect }: { t: TensorInfo; selected: boolean; onSelect: () => void }) {
  return (
    <tr aria-selected={selected} onClick={onSelect} style={{ cursor: "pointer", background: selected ? "var(--panel)" : undefined }}>
      <td className="truncate" style={{ maxWidth: 360 }} title={t.name}>{t.name}</td>
      <td>{shapeText(t.shape)}</td>
      <td>{t.dtype}</td>
      <td align="right">{t.elements === null ? "" : formatCount(t.elements)}</td>
      <td align="right">{formatSize(t.byteSize)}</td>
    </tr>
  );
}

/** The operators as boxes joined by the tensors between them. Click one to see what goes in and out. */
function GraphPicture({ nodes, total }: { nodes: ModelOverview["nodes"]; total: number }) {
  const layout = useMemo(() => (nodes.length <= MAX_DRAWN ? layoutGraph(nodes) : null), [nodes]);
  const [chosen, setChosen] = useState<number | null>(null);
  if (!layout) {
    return <div className="muted text-xs" role="note">This model has {formatCount(total)} operators: too many to draw legibly. They are listed in the Operators tab.</div>;
  }
  if (total > nodes.length) {
    return <div className="muted text-xs" role="note">Only the first {formatCount(nodes.length)} of {formatCount(total)} operators are known here, so the graph would be incomplete.</div>;
  }
  const picked = chosen === null ? null : nodes[chosen];
  const at = new Map(layout.nodes.map((p) => [p.index, p]));
  return (
    <div className="flex min-h-0 flex-col gap-2">
      <div className="overflow-auto rounded border" style={{ borderColor: "var(--line)", maxHeight: 420 }}>
        <svg width={layout.width} height={layout.height} role="img" aria-label="Operator graph">
          {layout.links.map((l) => {
            const a = at.get(l.from)!, b = at.get(l.to)!;
            const [x1, y1, x2, y2] = [a.x + NODE_W, a.y + NODE_H / 2, b.x, b.y + NODE_H / 2];
            const mid = (x1 + x2) / 2;
            return <path key={`${l.from}-${l.to}`} d={`M${x1},${y1} C${mid},${y1} ${mid},${y2} ${x2},${y2}`} fill="none" stroke="var(--muted)" strokeWidth="1" opacity="0.7"><title>{l.tensor}</title></path>;
          })}
          {layout.nodes.map((p) => {
            const n = nodes[p.index]!;
            return (
              <g key={p.index} role="button" aria-label={`Operator ${n.name || n.operator}`} aria-pressed={chosen === p.index} style={{ cursor: "pointer" }} onClick={() => setChosen(p.index)}>
                <rect x={p.x} y={p.y} width={NODE_W} height={NODE_H} rx="6" fill="var(--panel)" stroke={chosen === p.index ? "var(--accent)" : "var(--line)"} strokeWidth={chosen === p.index ? 2 : 1} />
                <text x={p.x + 8} y={p.y + 14} fontSize="11" fill="var(--text)">{n.operator.length > 20 ? `${n.operator.slice(0, 19)}…` : n.operator}</text>
                <text x={p.x + 8} y={p.y + 27} fontSize="9" fill="var(--muted)">{(n.name || "").length > 24 ? `${n.name.slice(0, 23)}…` : n.name}</text>
              </g>
            );
          })}
        </svg>
      </div>
      {picked && (
        <div className="text-xs" aria-label="Selected operator">
          <strong>{picked.operator}</strong> <span className="muted">{picked.name}</span>
          <div><span className="muted">In:</span> {picked.inputs.join(", ") || "none"}</div>
          <div><span className="muted">Out:</span> {picked.outputs.join(", ") || "none"}</div>
        </div>
      )}
    </div>
  );
}

/** What is inside a model file, whatever its format: facts, inputs and outputs, tensors, operators and values.
 *  The file is only read; nothing in it is run. */
export function ModelViewer({ api, onStarted }: { api: ModelViewerApi; onStarted?: (run: Run) => void }) {
  const [path, setPath] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [model, setModel] = useState<ModelOverview | null>(null);
  const [shownPath, setShownPath] = useState("");
  const [tab, setTab] = useState<Tab>("tensors");
  const [filter, setFilter] = useState("");
  const [bySize, setBySize] = useState(false);
  const [selected, setSelected] = useState<string | null>(null);
  const [preview, setPreview] = useState<TensorPreview | null>(null);
  const [previewError, setPreviewError] = useState<string | null>(null);
  const [asking, setAsking] = useState<ConsentKind | null>(null);
  const [weights, setWeights] = useState(false);
  const [starting, setStarting] = useState(false);

  const inspect = async (target: string) => {
    setBusy(true);
    setError(null);
    setModel(null);
    setSelected(null);
    setPreview(null);
    try {
      setModel(await api.overview(target));
      setShownPath(target);
      setTab("tensors");
      setFilter("");
    } catch (e) {
      setError(toAppError(e).message);
    } finally {
      setBusy(false);
    }
  };

  const tensors = useMemo(() => {
    if (!model) return [];
    const needle = filter.trim().toLowerCase();
    const list = needle ? model.tensors.filter((t) => t.name.toLowerCase().includes(needle)) : [...model.tensors];
    return bySize ? list.sort((a, b) => b.byteSize - a.byteSize) : list;
  }, [model, filter, bySize]);
  const startRun = async (shape: number[] | null) => {
    if (!asking || !api.start) return;
    setStarting(true);
    try {
      const run = await api.start(asking, shownPath || path.trim(), shape);
      setAsking(null);
      onStarted?.(run);
    } catch (e) {
      setAsking(null);
      setError(toAppError(e).message);
    } finally {
      setStarting(false);
    }
  };
  const makeRunnable = async (options: WeightsOptions) => {
    if (!api.makeRunnable) return;
    setStarting(true);
    try {
      const run = await api.makeRunnable(shownPath || path.trim(), options);
      setWeights(false);
      onStarted?.(run);
    } catch (e) {
      setWeights(false);
      setError(toAppError(e).message);
    } finally {
      setStarting(false);
    }
  };
  const details0 = model && model.details && typeof model.details === "object" ? (model.details as Record<string, unknown>) : {};
  const canConvert = !!api.start && model !== null && details0.layout === "pickled_model" && !details0.risky_references;
  // Weights alone: a PyTorch or SafeTensors file with tensors and no operators (a whole model is converted instead).
  const canMakeRunnable =
    !!api.makeRunnable && model !== null && (model.format === "pytorch" || model.format === "safetensors") &&
    model.nodeCount === 0 && model.tensorCount > 0 && details0.layout !== "pickled_model";
  const canLoadFile = !!api.start && error !== null && LOADABLE.test(path.trim());
  const chosen = model?.tensors.find((t) => t.name === selected) ?? null;
  const cut = model !== null && model.tensors.length < model.tensorCount;
  const details = model && model.details && typeof model.details === "object" ? Object.entries(model.details as Record<string, unknown>) : [];

  return (
    <div className="flex h-full flex-col gap-2 overflow-auto p-3" aria-label="Model viewer">
      <div className="flex gap-2">
        <input
          className="input flex-1" aria-label="Model file" placeholder="/full/path/to/model.onnx, .pt, .tflite, .safetensors…"
          value={path} onChange={(e) => setPath(e.target.value)}
          onKeyDown={(e) => e.key === "Enter" && path.trim() && !busy && void inspect(path.trim())}
        />
        <button className="btn" onClick={async () => {
          const chosenFile = await open({ multiple: false, directory: false, title: "Choose a model file" });
          if (typeof chosenFile === "string") { setPath(chosenFile); void inspect(chosenFile); }
        }}>Browse…</button>
        <button className="btn btn-primary" disabled={!path.trim() || busy} onClick={() => void inspect(path.trim())}>Inspect</button>
      </div>
      {busy && <div className="muted">Reading the file… (the first time, the app's Python service starts.)</div>}
      {error && (
        <div role="alert" style={{ color: "var(--danger)" }}>
          {error}
          {canLoadFile && <> <button className="btn" onClick={() => setAsking("load")}>Load it in the sandbox…</button></>}
        </div>
      )}
      {weights && <WeightsDialog path={shownPath || path.trim()} busy={starting} onConfirm={(o) => void makeRunnable(o)} onCancel={() => setWeights(false)} />}
      {asking && <ConsentDialog kind={asking} path={shownPath || path.trim()} busy={starting} onConfirm={(shape) => void startRun(shape)} onCancel={() => setAsking(null)} />}
      {model && (
        <>
          <div className="flex flex-wrap items-center gap-x-4 gap-y-1" aria-label="Model summary">
            <strong>{model.name || "model"}</strong>
            <span className="rounded border px-1 text-xs" style={{ borderColor: "var(--line)" }}>{FORMAT_NAMES[model.format] ?? model.format}</span>
            <span className="rounded border px-1 text-xs" style={{ borderColor: "var(--line)" }} title="How completely the file can be read and run">{model.supportLevel}</span>
            {model.framework && <span className="muted">{model.framework}</span>}
            <span className="muted">{formatSize(model.sizeBytes)}</span>
            {model.tensorCount > 0 && <span>{formatCount(model.parameterCount)} parameters in {formatCount(model.tensorCount)} tensors</span>}
            {model.nodeCount > 0 && <span>{formatCount(model.nodeCount)} operators</span>}
            {canConvert && <button className="btn" onClick={() => setAsking("convert")}>Convert to ONNX…</button>}
            {canMakeRunnable && <button className="btn" onClick={() => setWeights(true)}>Make runnable (ONNX)…</button>}
          </div>
          {model.warnings.length > 0 && (
            <ul className="text-xs" aria-label="Warnings">
              {model.warnings.map((w) => (
                isDangerWarning(w)
                  ? <li key={w} role="alert" style={{ color: "var(--danger)" }}><strong>Danger:</strong> {w}</li>
                  : <li key={w} className="muted">{w}</li>
              ))}
            </ul>
          )}
          <div className="flex gap-1">
            {(["tensors", "graph", "operators", "io", "details"] as const).filter((t) => t !== "graph" || model.nodeCount > 0).map((t) => (
              <button key={t} className="btn" aria-pressed={tab === t} onClick={() => setTab(t)}>
                {t === "tensors" ? `Tensors (${formatCount(model.tensorCount)})` : t === "graph" ? "Graph" : t === "operators" ? `Operators (${model.operators.length})` : t === "io" ? "Inputs and outputs" : "Details"}
              </button>
            ))}
          </div>

          {tab === "tensors" && (
            <div className="flex min-h-0 flex-1 flex-col gap-1">
              <div className="flex items-center gap-2 text-xs">
                <input className="input" aria-label="Filter tensors" placeholder="Filter by name" value={filter} onChange={(e) => setFilter(e.target.value)} />
                <label className="flex items-center gap-1"><input type="checkbox" checked={bySize} onChange={(e) => setBySize(e.target.checked)} /> Largest first</label>
                <span className="muted">{tensors.length === model.tensors.length ? "" : `${tensors.length} match`}</span>
              </div>
              {cut && <div className="muted text-xs" role="note">Showing the first {formatCount(model.tensors.length)} of {formatCount(model.tensorCount)} tensors. The counts above are for all of them.</div>}
              {model.tensorCount === 0 && <div className="muted">This file has no stored tensors.</div>}
              <div className="min-h-0 overflow-auto">
                <table className="w-full text-xs" aria-label="Tensors">
                  <thead><tr className="muted"><th align="left">Name</th><th align="left">Shape</th><th align="left">Type</th><th align="right">Values</th><th align="right">Size</th></tr></thead>
                  <tbody>
                    {tensors.map((t) => (
                      <TensorRow key={t.name} t={t} selected={t.name === selected} onSelect={() => { setSelected(t.name); setPreview(null); setPreviewError(null); }} />
                    ))}
                  </tbody>
                </table>
              </div>
              {chosen && (
                <div className="flex flex-col gap-1 border-t pt-2 text-xs" style={{ borderColor: "var(--line)" }} aria-label="Selected tensor">
                  <div><strong>{chosen.name}</strong> <span className="muted">{shapeText(chosen.shape)} {chosen.dtype} · {formatSize(chosen.byteSize)}{chosen.group ? ` · in ${chosen.group}` : ""}</span></div>
                  <div>
                    <button className="btn" onClick={async () => {
                      setPreviewError(null);
                      try { setPreview(await api.tensor(shownPath, chosen.name)); } catch (e) { setPreviewError(toAppError(e).message); }
                    }}>Show values</button>
                  </div>
                  {previewError && <div role="alert" style={{ color: "var(--danger)" }}>{previewError}</div>}
                  {preview && <TensorValues preview={preview} />}
                </div>
              )}
            </div>
          )}

          {tab === "graph" && <GraphPicture nodes={model.nodes} total={model.nodeCount} />}

          {tab === "operators" && (
            model.nodeCount === 0 ? <div className="muted">This format stores weights only: there is no operator graph.</div> : (
              <div className="flex flex-col gap-2">
                <table className="text-xs" aria-label="Operators">
                  <thead><tr className="muted"><th align="left">Operator</th><th align="left">Domain</th><th align="right">Count</th></tr></thead>
                  <tbody>{model.operators.map((o) => <tr key={`${o.domain}:${o.operator}`}><td>{o.operator}</td><td className="muted">{o.domain}</td><td align="right">{formatCount(o.count)}</td></tr>)}</tbody>
                </table>
                {model.nodes.length < model.nodeCount && <div className="muted text-xs">The first {formatCount(model.nodes.length)} of {formatCount(model.nodeCount)} operators are listed in order below.</div>}
                <details><summary className="muted text-xs">Operators in order ({formatCount(model.nodes.length)})</summary>
                  <ol className="text-xs">{model.nodes.map((n, i) => <li key={i}>{n.operator} <span className="muted">{n.name}: {n.inputs.join(", ")} → {n.outputs.join(", ")}</span></li>)}</ol></details>
              </div>
            )
          )}

          {tab === "io" && (
            <div className="flex flex-col gap-2 text-xs" aria-label="Inputs and outputs">
              {(["inputs", "outputs"] as const).map((k) => (
                <div key={k}>
                  <div className="muted">{k === "inputs" ? "Inputs" : "Outputs"}</div>
                  {model[k].length === 0 ? <div className="muted">None recorded for this format.</div> : (
                    <ul>{model[k].map((t) => <li key={t.name}>{t.name} {shapeText(t.shape)} <span className="muted">{t.dtype}</span></li>)}</ul>
                  )}
                </div>
              ))}
            </div>
          )}

          {tab === "details" && (
            <dl className="grid grid-cols-[180px_1fr] gap-y-1 text-xs" aria-label="Format details">
              {details.length === 0 && <div className="muted">Nothing more to report.</div>}
              {details.map(([k, v]) => (<Fragment key={k}><dt className="muted">{k}</dt><dd className="break-all">{typeof v === "object" ? JSON.stringify(v) : String(v)}</dd></Fragment>))}
            </dl>
          )}
        </>
      )}
    </div>
  );
}
