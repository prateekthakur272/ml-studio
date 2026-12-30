import { useState } from "react";

export type ConsentKind = "convert" | "load";

/** The question before a model file is loaded: loading runs code from the file. It says what contains it, and needs a tick. */
export function ConsentDialog({ kind, path, onConfirm, onCancel, busy }: {
  kind: ConsentKind; path: string; busy: boolean; onConfirm: (shape: number[] | null) => void; onCancel: () => void;
}) {
  const [trust, setTrust] = useState(false);
  const [shape, setShape] = useState("");
  const parsed = shape.trim() === "" ? null : shape.split(",").map((d) => Number(d.trim()));
  const badShape = parsed !== null && (parsed.length > 8 || parsed.some((d) => !Number.isInteger(d) || d < 1));
  const what = kind === "convert" ? "convert it to ONNX" : "load it and keep its tensors as a SafeTensors file";
  return (
    <div role="dialog" aria-label="Load this file?" className="fixed inset-0 z-50 grid place-items-center bg-black/40">
      <div className="w-[540px] rounded-lg border p-5" style={{ background: "var(--bg)", borderColor: "var(--line)" }}>
        <h2 className="mb-2 text-base font-semibold">{kind === "convert" ? "Convert to ONNX?" : "Load this file?"}</h2>
        <p className="mb-2 break-all text-xs"><code>{path}</code></p>
        <p className="mb-2 text-xs">
          To {what}, the file has to be <strong>loaded, which runs the Python code inside it</strong>. Loading happens in this project's
          sandbox: no network, no access to your other files, and it can only write in this project's <code>artifacts/models</code> folder and the run's own folder.
          A file from someone you do not trust can still waste your time or fill that folder.
        </p>
        <p className="muted mb-3 text-xs">The result is a new file in <code>artifacts/models</code>; the original is never changed. The run appears in Experiments.</p>
        {kind === "convert" && (
          <label className="mb-3 flex flex-col gap-1 text-xs">
            <span className="muted">Input shape for the example input (optional), such as 1, 3, 640, 640</span>
            <input className="input" aria-label="Input shape" value={shape} onChange={(e) => setShape(e.target.value)} />
            {badShape && <span role="alert" style={{ color: "var(--danger)" }}>The shape is up to 8 whole numbers from 1, separated by commas.</span>}
          </label>
        )}
        <label className="mb-4 flex items-center gap-2 text-xs"><input type="checkbox" checked={trust} onChange={(e) => setTrust(e.target.checked)} /> I trust this file</label>
        <div className="flex justify-end gap-2">
          <button className="btn" onClick={onCancel}>Cancel</button>
          <button className="btn btn-primary" disabled={!trust || badShape || busy} onClick={() => onConfirm(parsed)}>{kind === "convert" ? "Convert" : "Load"}</button>
        </div>
      </div>
    </div>
  );
}
