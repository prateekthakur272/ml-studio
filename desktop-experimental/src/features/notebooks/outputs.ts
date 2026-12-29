import type { Output } from "./model";

/** The events the kernel service sends while a cell runs (see contracts/…/notebook.proto). */
export type CellEvent =
  | { type: "input"; execution_count: number }
  | { type: "stream"; name: "stdout" | "stderr"; text: string }
  | { type: "display"; data: Record<string, unknown>; display_id?: string; update?: boolean }
  | { type: "result"; data: Record<string, unknown>; execution_count: number }
  | { type: "error"; ename: string; evalue: string; traceback: string[] }
  | { type: "clear"; wait: boolean }
  | { type: "truncated" }
  | { type: "done"; status: "ok" | "error" | "aborted" | "dead"; execution_count?: number };

export function parseEvent(json: string): CellEvent | null {
  try {
    const e = JSON.parse(json);
    return e && typeof e.type === "string" ? (e as CellEvent) : null;
  } catch {
    return null;
  }
}

/** A progress bar rewrites its line with "\r": the text after the last one replaces the line. */
export function joinStream(previous: string, next: string): string {
  const joined = (previous + next).replace(/\r\n/g, "\n");
  if (!joined.includes("\r")) return joined;
  return joined
    .split("\n")
    .map((line) => (line.includes("\r") ? (line.split("\r").filter((part) => part !== "").pop() ?? "") : line))
    .join("\n");
}

export type RunningOutputs = { outputs: Output[]; clearOnNext: boolean };

/** Adds one event's output to a cell's outputs. Returns the same object when the event shows nothing. */
export function applyEvent(state: RunningOutputs, event: CellEvent): RunningOutputs {
  const start = state.clearOnNext && ["stream", "display", "result", "error"].includes(event.type) ? { outputs: [] as Output[], clearOnNext: false } : state;
  switch (event.type) {
    case "stream": {
      const last = start.outputs.at(-1);
      if (last && last.output_type === "stream" && last.name === event.name) {
        const merged = { ...last, text: joinStream(String(last.text), event.text) };
        return { ...start, outputs: [...start.outputs.slice(0, -1), merged] };
      }
      return { ...start, outputs: [...start.outputs, { output_type: "stream", name: event.name, text: event.text }] };
    }
    case "display": {
      const out: Output = { output_type: "display_data", data: event.data, metadata: {}, ...(event.display_id ? { __display_id: event.display_id } : {}) };
      if (event.update && event.display_id) {
        const at = start.outputs.findIndex((o) => o.__display_id === event.display_id);
        if (at >= 0) return { ...start, outputs: start.outputs.map((o, i) => (i === at ? out : o)) };
      }
      return { ...start, outputs: [...start.outputs, out] };
    }
    case "result":
      return { ...start, outputs: [...start.outputs, { output_type: "execute_result", data: event.data, metadata: {}, execution_count: event.execution_count }] };
    case "error":
      return { ...start, outputs: [...start.outputs, { output_type: "error", ename: event.ename, evalue: event.evalue, traceback: event.traceback }] };
    case "clear":
      return event.wait ? { ...state, clearOnNext: true } : { outputs: [], clearOnNext: false };
    case "truncated":
      return { ...start, outputs: [...start.outputs, { output_type: "stream", name: "stderr", text: "\n[Further output was dropped: there was too much of it.]\n" }] };
    default:
      return state;
  }
}

/** The richest form of a result that this viewer can show. */
const PREFERENCE = ["image/png", "image/jpeg", "image/gif", "image/svg+xml", "text/html", "text/markdown", "application/json", "text/plain"] as const;
export type Rich = { mime: (typeof PREFERENCE)[number]; value: string };

export function richest(data: Record<string, unknown>): Rich | null {
  for (const mime of PREFERENCE) {
    const v = data[mime];
    if (v === undefined || v === null) continue;
    // Jupyter may store text as a list of lines; JSON as an object.
    const value = Array.isArray(v) ? v.join("") : typeof v === "string" ? v : JSON.stringify(v, null, 2);
    return { mime, value: mime.startsWith("image/") && mime !== "image/svg+xml" ? value.replace(/\s+/g, "") : value };
  }
  return null;
}
