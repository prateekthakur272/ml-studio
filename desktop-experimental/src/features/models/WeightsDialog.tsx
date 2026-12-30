import { useState } from "react";

/** The structures this app can build from weights (what it trains), in the order they are tried when it is left to choose. */
export const ARCHITECTURES = ["simple_cnn", "resnet18", "resnet34", "resnet50", "mobilenet_v3_small", "mobilenet_v3_large", "efficientnet_b0"] as const;

export type WeightsOptions = { architecture: string | null; classNames: string[] | null; imageSize: number };

/** Weights are numbers without a structure, so the structure has to be one the app knows. Nothing in the file runs. */
export function WeightsDialog({ path, busy, onConfirm, onCancel }: {
  path: string; busy: boolean; onConfirm: (options: WeightsOptions) => void; onCancel: () => void;
}) {
  const [architecture, setArchitecture] = useState("auto");
  const [size, setSize] = useState("224");
  const [names, setNames] = useState("");
  const imageSize = Number(size);
  const badSize = !Number.isInteger(imageSize) || imageSize < 16 || imageSize > 4096;
  const list = names.split(",").map((n) => n.trim()).filter(Boolean);
  return (
    <div role="dialog" aria-label="Make this model runnable?" className="fixed inset-0 z-50 grid place-items-center bg-black/40">
      <div className="w-[540px] rounded-lg border p-5" style={{ background: "var(--bg)", borderColor: "var(--line)" }}>
        <h2 className="mb-2 text-base font-semibold">Make a runnable model (ONNX)</h2>
        <p className="mb-2 break-all text-xs"><code>{path}</code></p>
        <p className="mb-2 text-xs">
          A file of weights holds numbers, not the model's structure. Choose the structure they belong to (or leave it to the app to find one they fit exactly):
          the weights are loaded into it and written as an ONNX model you can run in the playground and evaluate. <strong>Nothing in the file runs</strong>:
          only its numbers are read.
        </p>
        <p className="muted mb-3 text-xs">The result is a new file in <code>artifacts/models</code>; the original is never changed. The run appears in Experiments. It needs PyTorch, torchvision and onnx in this project's environment.</p>
        <label className="mb-3 flex flex-col gap-1 text-xs">
          <span className="muted">Structure</span>
          <select className="input" aria-label="Structure" value={architecture} onChange={(e) => setArchitecture(e.target.value)}>
            <option value="auto">Find one the weights fit</option>
            {ARCHITECTURES.map((a) => <option key={a} value={a}>{a}</option>)}
          </select>
        </label>
        <label className="mb-3 flex flex-col gap-1 text-xs">
          <span className="muted">Picture size the model takes (width and height, in pixels)</span>
          <input className="input" aria-label="Picture size" value={size} onChange={(e) => setSize(e.target.value)} />
          {badSize && <span role="alert" style={{ color: "var(--danger)" }}>A whole number from 16 to 4096.</span>}
        </label>
        <label className="mb-4 flex flex-col gap-1 text-xs">
          <span className="muted">Class names, in order, separated by commas (optional)</span>
          <input className="input" aria-label="Class names" value={names} onChange={(e) => setNames(e.target.value)} placeholder="cat, dog, bird" />
        </label>
        <div className="flex justify-end gap-2">
          <button className="btn" onClick={onCancel}>Cancel</button>
          <button
            className="btn btn-primary" disabled={badSize || busy}
            onClick={() => onConfirm({ architecture: architecture === "auto" ? null : architecture, classNames: list.length ? list : null, imageSize })}
          >Make the model</button>
        </div>
      </div>
    </div>
  );
}
