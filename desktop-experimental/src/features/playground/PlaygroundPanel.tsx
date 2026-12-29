import type { InferenceResult, PlaygroundRun } from "@mlstudio/shared-types";
import { open } from "@tauri-apps/plugin-dialog";
import { useState } from "react";
import { toAppError } from "../../ipc";
import { tick } from "../runs/LineChart";
import { FILLS, outputsOf, predictionsOf, signatureOf, tensorOptions, timingsOf, tokensOf, type FillChoice, type Signature } from "./result";

export type PlaygroundApi = {
  describe: (path: string) => Promise<Record<string, unknown>>;
  run: (path: string, imagePath: string, options: Record<string, unknown>) => Promise<PlaygroundRun>;
  /** Text and tensors runs, which take no picture. */
  runData: (path: string, mode: string, options: Record<string, unknown>) => Promise<InferenceResult>;
};

const MODE_NAMES: Record<string, string> = { image: "Image", text: "Text", tensors: "Tensors" };

const NORMALIZE = ["imagenet", "unit", "none", "minus1_1"];
const RESIZE = ["stretch", "crop", "letterbox"];

function Pick({ label, value, options, onChange }: { label: string; value: string; options: string[]; onChange: (v: string) => void }) {
  return (
    <label className="flex flex-col gap-1">
      <span className="muted text-xs">{label}</span>
      <select className="input" aria-label={label} value={value} onChange={(e) => onChange(e.target.value)}>
        {options.map((o) => <option key={o}>{o}</option>)}
      </select>
    </label>
  );
}

/** What a run gave: the predictions, the tokens a text run made, timings and the numbers of each output. */
function ResultView({ result, picture }: { result: Record<string, unknown>; picture?: { mime: string; base64: string } }) {
  const predictions = predictionsOf(result);
  const timings = timingsOf(result);
  const tokens = tokensOf(result);
  return (
    <div className="flex flex-wrap gap-4" aria-label="Result">
      {picture && (
        <div className="relative" style={{ maxWidth: 360 }}>
          <img alt="The image that was run" src={`data:${picture.mime};base64,${picture.base64}`} style={{ maxWidth: "100%", display: "block" }} />
          <svg viewBox="0 0 1 1" preserveAspectRatio="none" className="absolute inset-0 h-full w-full" aria-label="Boxes">
            {predictions.flatMap((p) => (p.kind === "detection" ? p.boxes : [])).map((b, i) => (
              <rect key={i} x={b.box[0]} y={b.box[1]} width={Math.max(0, b.box[2] - b.box[0])} height={Math.max(0, b.box[3] - b.box[1])}
                    fill="none" stroke="#e1692a" strokeWidth="0.005" vectorEffect="non-scaling-stroke" />
            ))}
          </svg>
        </div>
      )}
      <div className="flex min-w-60 flex-1 flex-col gap-2 text-xs">
        {tokens && <div aria-label="Tokens"><span className="muted">Tokens:</span> {tokens.tokens.join(" · ")}{tokens.truncated ? " … (cut to the model's length)" : ""}</div>}
        {predictions.length === 0 && <div className="muted">The model's outputs were not recognised as classes or boxes; their numbers are below.</div>}
        {predictions.map((p) =>
          p.kind === "classification" ? (
            <table key={p.output} aria-label="Classes">
              <tbody>
                {p.top.map((t) => (
                  <tr key={t.index}>
                    <td>{t.label ?? `class ${t.index}`}</td>
                    <td style={{ width: 120 }}><progress value={t.score} max={1} aria-label={`${t.label ?? t.index} score`} style={{ width: "100%" }} /></td>
                    <td align="right">{(t.score * 100).toFixed(1)}%</td>
                  </tr>
                ))}
              </tbody>
            </table>
          ) : (
            <ul key={p.output} aria-label="Detections">
              {p.boxes.length === 0 && <li className="muted">Nothing found.</li>}
              {p.boxes.map((b, i) => <li key={i}>{b.label} {(b.score * 100).toFixed(0)}%</li>)}
            </ul>
          ),
        )}
        <div className="muted">Preprocess {timings.preprocess ?? "?"} ms · model {timings.inference ?? "?"} ms · total {timings.total ?? "?"} ms</div>
        <table aria-label="Outputs">
          <thead><tr className="muted"><th align="left">Output</th><th align="left">Shape</th><th align="right">Min</th><th align="right">Max</th><th align="right">Mean</th></tr></thead>
          <tbody>
            {outputsOf(result).map((o) => (
              <tr key={o.name}><td>{o.name} <span className="muted">{o.dtype}</span></td><td>{o.shape}</td>
                <td align="right">{o.min === null ? "" : tick(o.min)}</td><td align="right">{o.max === null ? "" : tick(o.max)}</td><td align="right">{o.mean === null ? "" : tick(o.mean)}</td></tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}

const unknown = (message: string) => ({ code: "INVALID_REQUEST", message, details: null });

/** Runs a model on an image, on text or on tensors, with the project's sandboxed service, and shows what comes out. */
export function PlaygroundPanel({ api }: { api: PlaygroundApi }) {
  const [model, setModel] = useState("");
  const [image, setImage] = useState("");
  const [signature, setSignature] = useState<Signature | null>(null);
  const [mode, setMode] = useState("image");
  const [normalize, setNormalize] = useState("imagenet");
  const [resize, setResize] = useState("stretch");
  const [size, setSize] = useState("224");
  const [text, setText] = useState("");
  const [choices, setChoices] = useState<Record<string, FillChoice>>({});
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [shown, setShown] = useState<{ result: Record<string, unknown>; picture?: { mime: string; base64: string } } | null>(null);

  const guard = async (work: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    try {
      await work();
    } catch (e) {
      setError(toAppError(e).message);
    } finally {
      setBusy(false);
    }
  };
  const load = (path: string) => guard(async () => {
    setShown(null);
    setSignature(null);
    const found = signatureOf(await api.describe(path));
    setSignature(found);
    setMode(found.modes.includes(found.mode) ? found.mode : (found.modes[0] ?? "tensors"));
    setChoices({});
  });
  const dynamic = signature !== null && (signature.height === null || signature.width === null);
  const choice = (name: string): FillChoice => choices[name] ?? { fill: "zeros", shape: "", value: "" };
  const setChoice = (name: string, next: Partial<FillChoice>) => setChoices((c) => ({ ...c, [name]: { ...choice(name), ...next } }));

  const go = () => guard(async () => {
    if (mode === "image") {
      const options: Record<string, unknown> = { normalize: { preset: normalize }, resize, top_k: 5 };
      if (dynamic) {
        const n = Number(size);
        if (!Number.isInteger(n) || n < 1) throw unknown("This model takes any image size: give a size in pixels.");
        options.height = n;
        options.width = n;
      }
      const run = await api.run(model.trim(), image.trim(), options);
      setShown({ result: run.result, picture: { mime: run.imageMime, base64: run.imageBase64 } });
    } else if (mode === "text") {
      if (!text.trim()) throw unknown("Type some text to run the model on.");
      setShown({ result: (await api.runData(model.trim(), "text", { text, top_k: 5 })).result });
    } else {
      const options = tensorOptions(signature?.inputSpecs ?? [], choices);
      if (typeof options === "string") throw unknown(options);
      setShown({ result: (await api.runData(model.trim(), "tensors", options)).result });
    }
  });

  const canRun = mode === "image" ? image.trim() !== "" : mode === "text" ? text.trim() !== "" : true;
  return (
    <div className="flex h-full flex-col gap-2 overflow-auto p-3" aria-label="Playground">
      <div className="flex gap-2">
        <input className="input flex-1" aria-label="Model" placeholder="/full/path/to/model.onnx" value={model} onChange={(e) => setModel(e.target.value)} />
        <button className="btn" onClick={async () => {
          const chosen = await open({ multiple: false, directory: false, title: "Choose a model" });
          if (typeof chosen === "string") { setModel(chosen); void load(chosen); }
        }}>Browse…</button>
        <button className="btn" disabled={!model.trim() || busy} onClick={() => void load(model.trim())}>Load</button>
      </div>
      {busy && !signature && <div className="muted">Starting the model's service… (the first time takes a few seconds.)</div>}
      {error && <div role="alert" style={{ color: "var(--danger)" }}>{error}</div>}
      {signature && (
        <div className="flex flex-col gap-2">
          <div className="text-xs" aria-label="Signature">
            <div><span className="muted">Inputs:</span> {signature.inputs.join("; ")}</div>
            <div><span className="muted">Outputs:</span> {signature.outputs.join("; ")}</div>
            {signature.warnings.map((w) => <div key={w} className="muted">{w}</div>)}
          </div>
          {signature.modes.length > 1 && (
            <div className="flex gap-1" aria-label="Run on">
              {signature.modes.map((m) => <button key={m} className="btn" aria-pressed={mode === m} onClick={() => { setMode(m); setShown(null); }}>{MODE_NAMES[m] ?? m}</button>)}
            </div>
          )}
          {!signature.modes.includes(signature.mode) && (
            <div className="muted" role="note">This model is best run as “{signature.mode}”, which the playground cannot do yet. It can be run on {signature.modes.map((m) => MODE_NAMES[m]?.toLowerCase() ?? m).join(" or ")}.</div>
          )}
          {mode === "image" && (
            <>
              <div className="flex flex-wrap items-end gap-2">
                <Pick label="Normalize" value={normalize} options={NORMALIZE} onChange={setNormalize} />
                <Pick label="Resize" value={resize} options={RESIZE} onChange={setResize} />
                {dynamic && (
                  <label className="flex flex-col gap-1"><span className="muted text-xs">Size (px)</span>
                    <input className="input w-24" aria-label="Size" value={size} onChange={(e) => setSize(e.target.value)} /></label>
                )}
              </div>
              <div className="flex gap-2">
                <input className="input flex-1" aria-label="Image" placeholder="/full/path/to/image.png" value={image} onChange={(e) => setImage(e.target.value)} />
                <button className="btn" onClick={async () => {
                  const chosen = await open({ multiple: false, directory: false, title: "Choose an image", filters: [{ name: "Images", extensions: ["png", "jpg", "jpeg", "bmp", "gif", "webp", "tif", "tiff"] }] });
                  if (typeof chosen === "string") setImage(chosen);
                }}>Browse…</button>
              </div>
            </>
          )}
          {mode === "text" && (
            <div className="flex flex-col gap-1">
              {signature.text && !signature.text.tokenizer && <div className="muted text-xs" role="note">No tokenizer.json was found beside this model, so text cannot be turned into tokens: put it in the same folder.</div>}
              <textarea className="input" aria-label="Text" rows={3} placeholder="Text to run the model on" value={text} onChange={(e) => setText(e.target.value)} />
              {signature.text?.labels && <div className="muted text-xs">Classes: {signature.text.labels.join(", ")}</div>}
            </div>
          )}
          {mode === "tensors" && (
            <div className="flex flex-col gap-2" aria-label="Tensor inputs">
              {signature.inputSpecs.map((spec) => {
                const c = choice(spec.name);
                return (
                  <div key={spec.name} className="flex flex-wrap items-end gap-2 text-xs" aria-label={`Input ${spec.name}`}>
                    <span style={{ minWidth: 110 }}>{spec.name} <span className="muted">{spec.dtype} [{spec.shape.map((d) => (d === null ? "?" : String(d))).join(", ")}]</span></span>
                    <Pick label={`Fill of ${spec.name}`} value={c.fill} options={FILLS} onChange={(fill) => setChoice(spec.name, { fill })} />
                    <label className="flex flex-col gap-1"><span className="muted">Shape (if dynamic)</span>
                      <input className="input w-28" aria-label={`Shape of ${spec.name}`} placeholder="1, 16" value={c.shape} onChange={(e) => setChoice(spec.name, { shape: e.target.value })} /></label>
                    {(c.fill === "constant" || c.fill === "values") && (
                      <label className="flex flex-col gap-1"><span className="muted">{c.fill === "constant" ? "Value" : "Values (a list)"}</span>
                        <input className="input w-40" aria-label={`Value of ${spec.name}`} value={c.value} onChange={(e) => setChoice(spec.name, { value: e.target.value })} /></label>
                    )}
                  </div>
                );
              })}
            </div>
          )}
          <div><button className="btn btn-primary" disabled={!canRun || busy} onClick={() => void go()}>Run</button></div>
        </div>
      )}
      {shown && <ResultView result={shown.result} picture={shown.picture} />}
    </div>
  );
}
