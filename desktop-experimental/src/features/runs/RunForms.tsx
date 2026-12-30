import type { StartRun } from "@mlstudio/shared-types";
import { open } from "@tauri-apps/plugin-dialog";
import { useState } from "react";

export const ARCHITECTURES = ["simple_cnn", "resnet18", "resnet34", "resnet50", "mobilenet_v3_small", "mobilenet_v3_large", "efficientnet_b0"];
export const OPTIMIZERS = ["adamw", "adam", "sgd"];
export const DEVICES = ["auto", "cpu", "mps", "cuda"];

type Request = Omit<StartRun, "projectId">;

export type FormValues = {
  name: string; dataset: string; model: string; epochs: string; batchSize: string; imageSize: string; lr: string;
  optimizer: string; device: string; weights: string; flip: boolean; color: boolean;
  modelFile: string; split: string; confidence: string; overlap: string;
};

/** A dataset: the name it is mounted as (offered from `names`), or a path. Datasets are outside the project, so a
 *  name is what a workflow file should say: it means the same on every computer, which mounts it where it keeps it. */
export function DatasetField({ value, onChange, names }: { value: string; onChange: (v: string) => void; names: string[] }) {
  const listId = "mounted-datasets";
  return (
    <label className="flex flex-col gap-1">
      <span className="muted text-xs">Dataset (a mounted name, or a path)</span>
      <span className="flex gap-2">
        <input className="input flex-1" aria-label="Dataset folder" list={listId} value={value} placeholder={names[0] ?? "/full/path"} onChange={(e) => onChange(e.target.value)} />
        <datalist id={listId}>{names.map((n) => <option key={n} value={n} />)}</datalist>
        <button type="button" className="btn" onClick={async () => {
          const chosen = await open({ multiple: false, directory: true, title: "Dataset folder" });
          if (typeof chosen === "string") onChange(chosen);
        }}>Browse…</button>
      </span>
      {names.length === 0 && <span className="muted text-xs">Mount datasets in the Datasets tab to pick them by name.</span>}
    </label>
  );
}

export function PathField({ label, value, onChange, directory, optional }: { label: string; value: string; onChange: (v: string) => void; directory: boolean; optional?: boolean }) {
  return (
    <label className="flex flex-col gap-1">
      <span className="muted text-xs">{label}{optional ? " (optional)" : ""}</span>
      <span className="flex gap-2">
        <input className="input flex-1" aria-label={label} value={value} placeholder="/full/path" onChange={(e) => onChange(e.target.value)} />
        <button type="button" className="btn" onClick={async () => {
          const chosen = await open({ multiple: false, directory, title: label });
          if (typeof chosen === "string") onChange(chosen);
        }}>Browse…</button>
      </span>
    </label>
  );
}

export function Num({ label, value, onChange, step }: { label: string; value: string; onChange: (v: string) => void; step?: string }) {
  return (
    <label className="flex flex-col gap-1">
      <span className="muted text-xs">{label}</span>
      <input className="input" type="number" aria-label={label} value={value} step={step} onChange={(e) => onChange(e.target.value)} />
    </label>
  );
}

export function Pick({ label, value, options, onChange }: { label: string; value: string; options: string[]; onChange: (v: string) => void }) {
  return (
    <label className="flex flex-col gap-1">
      <span className="muted text-xs">{label}</span>
      <select className="input" aria-label={label} value={value} onChange={(e) => onChange(e.target.value)}>
        {options.map((o) => <option key={o} value={o}>{o || "all"}</option>)}
      </select>
    </label>
  );
}

/** The settings the trainer takes, as the form shows them. Numbers that are not numbers are refused here. */
export function trainRequest(f: FormValues): Request | string {
  if (!f.name.trim()) return "Give the run a name.";
  if (!f.dataset.trim()) return "Choose the dataset folder.";
  const num = (text: string, whole: boolean): number | null => {
    const v = Number(text);
    return text.trim() !== "" && Number.isFinite(v) && (!whole || Number.isInteger(v)) ? v : null;
  };
  const epochs = num(f.epochs, true), batch = num(f.batchSize, true), size = num(f.imageSize, true), lr = num(f.lr, false);
  if (epochs === null || batch === null || size === null || lr === null) return "Epochs, batch size, image size and learning rate must be numbers.";
  const config: Record<string, unknown> = {
    dataset: f.dataset.trim(), model: f.model, epochs, batch_size: batch, image_size: size, lr, optimizer: f.optimizer, device: f.device,
    augment: { flip: f.flip, color: f.color },
  };
  if (f.weights.trim()) config.weights = f.weights.trim();
  return { kind: "train", name: f.name.trim(), config };
}

export function evaluateRequest(f: FormValues): Request | string {
  if (!f.name.trim()) return "Give the run a name.";
  if (!f.modelFile.trim() || !f.dataset.trim()) return "Choose a model and a dataset folder.";
  const confidence = Number(f.confidence), overlap = Number(f.overlap);
  if (!Number.isFinite(confidence) || !Number.isFinite(overlap)) return "Confidence and overlap must be numbers.";
  const config: Record<string, unknown> = { model: f.modelFile.trim(), dataset: f.dataset.trim(), confidence, overlap };
  if (f.split) config.split = f.split;
  return { kind: "evaluate", name: f.name.trim(), config };
}

type SetF = React.Dispatch<React.SetStateAction<FormValues>>;

export function TrainFields({ f, set, setF }: { f: FormValues; set: (key: string) => (value: string) => void; setF: SetF }) {
  return (
    <>
      <div className="grid grid-cols-2 gap-2">
        <Pick label="Architecture" value={f.model} options={ARCHITECTURES} onChange={set("model")} />
        <Pick label="Optimizer" value={f.optimizer} options={OPTIMIZERS} onChange={set("optimizer")} />
        <Num label="Epochs" value={f.epochs} onChange={set("epochs")} />
        <Num label="Batch size" value={f.batchSize} onChange={set("batchSize")} />
        <Num label="Image size" value={f.imageSize} onChange={set("imageSize")} />
        <Num label="Learning rate" value={f.lr} onChange={set("lr")} step="any" />
        <Pick label="Device" value={f.device} options={DEVICES} onChange={set("device")} />
      </div>
      <div className="flex gap-4">
        <label className="flex items-center gap-1"><input type="checkbox" checked={f.flip} onChange={(e) => setF((s) => ({ ...s, flip: e.target.checked }))} /> Flip images</label>
        <label className="flex items-center gap-1"><input type="checkbox" checked={f.color} onChange={(e) => setF((s) => ({ ...s, color: e.target.checked }))} /> Colour jitter</label>
      </div>
      <PathField label="Starting weights" value={f.weights} onChange={set("weights")} directory={false} optional />
      <p className="muted text-xs">Training needs torch, torchvision, Pillow and onnx in this project's Python (add them in Packages). The finished model is written to the project's <code>artifacts/models</code> folder as ONNX.</p>
    </>
  );
}

/** `modelField` is false when the model comes from an earlier step of a workflow. */
export function EvaluateFields({ f, set, modelField = true }: { f: FormValues; set: (key: string) => (value: string) => void; modelField?: boolean }) {
  return (
    <>
      {modelField && <PathField label="Model file" value={f.modelFile} onChange={set("modelFile")} directory={false} />}
      <div className="grid grid-cols-3 gap-2">
        <Pick label="Split" value={f.split} options={["", "val", "test", "train"]} onChange={set("split")} />
        <Num label="Confidence" value={f.confidence} onChange={set("confidence")} step="any" />
        <Num label="Overlap" value={f.overlap} onChange={set("overlap")} step="any" />
      </div>
    </>
  );
}

export const DEFAULT_FORM: FormValues = {
  name: "classifier", dataset: "", model: "resnet18", epochs: "10", batchSize: "32", imageSize: "224", lr: "0.001",
  optimizer: "adamw", device: "auto", weights: "", flip: true, color: false, modelFile: "", split: "", confidence: "0.25", overlap: "0.45",
};

/** The form as it was when the settings were made: the other way round of `trainRequest` and `evaluateRequest`. */
export function formFromConfig(config: Record<string, unknown>): FormValues {
  const text = (v: unknown, d: string) => (typeof v === "string" ? v : typeof v === "number" ? String(v) : d);
  const augment = typeof config.augment === "object" && config.augment !== null ? (config.augment as Record<string, unknown>) : {};
  return {
    ...DEFAULT_FORM,
    dataset: text(config.dataset, ""), model: text(config.model, DEFAULT_FORM.model), epochs: text(config.epochs, DEFAULT_FORM.epochs),
    batchSize: text(config.batch_size, DEFAULT_FORM.batchSize), imageSize: text(config.image_size, DEFAULT_FORM.imageSize),
    lr: text(config.lr, DEFAULT_FORM.lr), optimizer: text(config.optimizer, DEFAULT_FORM.optimizer), device: text(config.device, DEFAULT_FORM.device),
    weights: text(config.weights, ""), flip: augment.flip !== false, color: augment.color === true,
    modelFile: typeof config.model === "string" && "confidence" in config ? config.model : "", split: text(config.split, ""),
    confidence: text(config.confidence, DEFAULT_FORM.confidence), overlap: text(config.overlap, DEFAULT_FORM.overlap),
  };
}

export function RunForm({ onStart, busy, datasetNames = [] }: { onStart: (request: Request) => void; busy: boolean; datasetNames?: string[] }) {
  const [kind, setKind] = useState<"train" | "evaluate">("train");
  const [f, setF] = useState<FormValues>(DEFAULT_FORM);
  const [problem, setProblem] = useState<string | null>(null);
  const set = (key: string) => (value: string) => setF((s) => ({ ...s, [key]: value }));
  const submit = () => {
    const request = kind === "train" ? trainRequest(f) : evaluateRequest(f);
    if (typeof request === "string") return setProblem(request);
    setProblem(null);
    onStart(request);
  };
  return (
    <form className="flex max-w-xl flex-col gap-3 p-3" aria-label="New run" onSubmit={(e) => { e.preventDefault(); submit(); }}>
      <div className="flex gap-1">
        <button type="button" className="btn" aria-pressed={kind === "train"} onClick={() => setKind("train")}>Train a classifier</button>
        <button type="button" className="btn" aria-pressed={kind === "evaluate"} onClick={() => setKind("evaluate")}>Evaluate a model</button>
      </div>
      <label className="flex flex-col gap-1">
        <span className="muted text-xs">Name</span>
        <input className="input" aria-label="Name" value={f.name} onChange={(e) => set("name")(e.target.value)} />
      </label>
      <DatasetField value={f.dataset} onChange={set("dataset")} names={datasetNames} />
      {kind === "train" ? <TrainFields f={f} set={set} setF={setF} /> : <EvaluateFields f={f} set={set} />}
      {problem && <div role="alert" style={{ color: "var(--danger)" }}>{problem}</div>}
      <div><button type="submit" className="btn btn-primary" disabled={busy}>{kind === "train" ? "Start training" : "Start evaluation"}</button></div>
    </form>
  );
}
