/** The service's answers are JSON; these read them defensively, so an unexpected shape shows less, never crashes. */

export type TopEntry = { index: number; label: string | null; score: number };
export type Box = { label: string; score: number; box: [number, number, number, number] };
export type Prediction =
  | { kind: "classification"; output: string; top: TopEntry[]; softmax: boolean }
  | { kind: "detection"; output: string; boxes: Box[] };
export type OutputSummary = { name: string; dtype: string; shape: string; min: number | null; max: number | null; mean: number | null };
export type Timings = { preprocess: number | null; inference: number | null; postprocess: number | null; total: number | null };

const obj = (v: unknown): Record<string, unknown> => (typeof v === "object" && v !== null && !Array.isArray(v) ? (v as Record<string, unknown>) : {});
const arr = (v: unknown): unknown[] => (Array.isArray(v) ? v : []);
const num = (v: unknown): number | null => (typeof v === "number" && Number.isFinite(v) ? v : null);

export function predictionsOf(result: Record<string, unknown>): Prediction[] {
  const found: Prediction[] = [];
  for (const raw of arr(result.predictions)) {
    const p = obj(raw);
    const output = typeof p.output === "string" ? p.output : "";
    if (p.kind === "classification") {
      const top = arr(p.top_k).flatMap((t) => {
        const e = obj(t);
        const index = num(e.index), score = num(e.score);
        return index === null || score === null ? [] : [{ index, label: typeof e.label === "string" ? e.label : null, score }];
      });
      found.push({ kind: "classification", output, top, softmax: p.softmax_applied === true });
    } else if (p.kind === "detection") {
      const boxes = arr(p.boxes).flatMap((b) => {
        const e = obj(b);
        const corners = arr(e.box).map(num);
        const score = num(e.score);
        if (corners.length !== 4 || corners.some((c) => c === null) || score === null) return [];
        const [x1, y1, x2, y2] = corners as [number, number, number, number];
        const label = typeof e.label === "string" && e.label ? e.label : `class ${num(e.index) ?? "?"}`;
        return [{ label, score, box: [x1, y1, x2, y2] as Box["box"] }];
      });
      found.push({ kind: "detection", output, boxes });
    }
  }
  return found;
}

export function timingsOf(result: Record<string, unknown>): Timings {
  const t = obj(result.timings_ms);
  return { preprocess: num(t.preprocess), inference: num(t.inference), postprocess: num(t.postprocess), total: num(t.total) };
}

export function outputsOf(result: Record<string, unknown>): OutputSummary[] {
  return arr(result.outputs).map((raw) => {
    const o = obj(raw), s = obj(o.stats);
    return {
      name: typeof o.name === "string" ? o.name : "?",
      dtype: typeof o.dtype === "string" ? o.dtype : "?",
      shape: `[${arr(o.shape).join(", ")}]`,
      min: num(s.min), max: num(s.max), mean: num(s.mean),
    };
  });
}

export type InputSpec = { name: string; dtype: string; shape: Array<number | string | null> };
export type Signature = {
  mode: string;
  /** Every way this model can be run here: `image`, `text`, `tensors`. */
  modes: string[];
  height: number | null;
  width: number | null;
  inputs: string[];
  outputs: string[];
  inputSpecs: InputSpec[];
  /** Present when the model takes text: whether a tokenizer was found beside it. */
  text: { tokenizer: boolean; maxLength: number | null; labels: string[] | null } | null;
  warnings: string[];
};

const RUNNABLE = ["image", "text", "tensors"];

export function signatureOf(raw: Record<string, unknown>): Signature {
  const image = obj(raw.image);
  const names = (list: unknown) =>
    arr(list).map((i) => {
      const e = obj(i);
      return `${typeof e.name === "string" ? e.name : "?"} ${typeof e.dtype === "string" ? e.dtype : ""} [${arr(e.shape).map((d) => (d === null ? "?" : String(d))).join(", ")}]`.trim();
    });
  const caps = obj(raw.capabilities);
  const text = obj(raw.text);
  const specs = arr(raw.inputs).map((i) => {
    const e = obj(i);
    return { name: typeof e.name === "string" ? e.name : "?", dtype: typeof e.dtype === "string" ? e.dtype : "", shape: arr(e.shape).map((d) => (typeof d === "number" || typeof d === "string" ? d : null)) };
  });
  const suggested = typeof raw.suggested_mode === "string" ? raw.suggested_mode : "tensors";
  // What the service says it can do; a model always has tensors, and a mode the service did not list is not offered.
  const modes = RUNNABLE.filter((m) => m === "tensors" || caps[m] === true || (m === suggested && caps[m] !== false));
  return {
    mode: suggested,
    modes,
    height: num(image.height), width: num(image.width),
    inputs: names(raw.inputs), outputs: names(raw.outputs),
    inputSpecs: specs,
    text: raw.text && typeof raw.text === "object" ? {
      tokenizer: typeof text.tokenizer_path === "string" && text.tokenizer_path !== "",
      maxLength: num(text.max_length),
      labels: Array.isArray(text.labels) ? text.labels.filter((l): l is string => typeof l === "string") : null,
    } : null,
    warnings: arr(raw.warnings).filter((w): w is string => typeof w === "string"),
  };
}

/** The tokens a text run made, when it reports them. */
export function tokensOf(result: Record<string, unknown>): { tokens: string[]; truncated: boolean } | null {
  const t = obj(result.tokens);
  const tokens = arr(t.tokens).filter((x): x is string => typeof x === "string");
  return tokens.length > 0 ? { tokens, truncated: t.truncated === true } : null;
}

/** The options of a tensors run: what each input is filled with. `shape` is only sent when given. */
export type FillChoice = { fill: string; shape: string; value: string };
export const FILLS = ["zeros", "ones", "random_normal", "random_uniform", "constant", "values"];

export function tensorOptions(specs: InputSpec[], choices: Record<string, FillChoice>): Record<string, unknown> | string {
  const inputs: Record<string, unknown> = {};
  for (const spec of specs) {
    const c = choices[spec.name] ?? { fill: "zeros", shape: "", value: "" };
    const entry: Record<string, unknown> = { fill: c.fill };
    if (c.shape.trim()) {
      const dims = c.shape.split(",").map((d) => Number(d.trim()));
      if (dims.some((d) => !Number.isInteger(d) || d < 1)) return `The shape of ${spec.name} is whole numbers from 1, separated by commas.`;
      entry.shape = dims;
    }
    if (c.fill === "constant") {
      const v = Number(c.value);
      if (c.value.trim() === "" || !Number.isFinite(v)) return `Give a number to fill ${spec.name} with.`;
      entry.value = v;
    }
    if (c.fill === "values") {
      try {
        const parsed: unknown = JSON.parse(c.value);
        if (!Array.isArray(parsed)) throw new Error("not a list");
        entry.values = parsed;
      } catch {
        return `The values of ${spec.name} are a list, such as [[1, 2, 3]].`;
      }
    }
    inputs[spec.name] = entry;
  }
  return { inputs, top_k: 5 };
}
