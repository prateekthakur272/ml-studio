// The notebook file (nbformat 4) as data. Reading is lenient about what Jupyter allows; writing is strict
// about what Jupyter expects. Anything this code does not understand is kept and written back as it was.

export type Output = { output_type: string; [key: string]: unknown };

export type Cell = {
  id: string;
  cell_type: "code" | "markdown" | "raw";
  source: string;
  outputs: Output[];
  execution_count: number | null;
  metadata: Record<string, unknown>;
  /** Keys this code does not know, kept for writing back. */
  extra: Record<string, unknown>;
};

export type Notebook = {
  cells: Cell[];
  metadata: Record<string, unknown>;
  nbformat: number;
  nbformat_minor: number;
  extra: Record<string, unknown>;
};

export class NotebookError extends Error {}

const CELL_TYPES = new Set(["code", "markdown", "raw"]);

export function newId(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(8));
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

/** Jupyter stores text as a string or a list of lines. */
const text = (v: unknown): string => (Array.isArray(v) ? v.map(String).join("") : typeof v === "string" ? v : "");

export function newCell(type: Cell["cell_type"] = "code", source = ""): Cell {
  return { id: newId(), cell_type: type, source, outputs: [], execution_count: null, metadata: {}, extra: {} };
}

export function emptyNotebook(): Notebook {
  return {
    cells: [newCell("code")],
    metadata: { kernelspec: { display_name: "Python 3", language: "python", name: "python3" }, language_info: { name: "python" } },
    nbformat: 4,
    nbformat_minor: 5,
    extra: {},
  };
}

export function parseNotebook(source: string): Notebook {
  let raw: any;
  try {
    raw = JSON.parse(source);
  } catch {
    throw new NotebookError("This file is not valid JSON, so it cannot be a notebook.");
  }
  if (!raw || typeof raw !== "object" || !Array.isArray(raw.cells)) throw new NotebookError("This file is not a notebook: it has no list of cells.");
  const nbformat = Number(raw.nbformat);
  if (nbformat !== 4) throw new NotebookError(nbformat < 4 ? "This notebook uses an old format (before nbformat 4). Convert it with Jupyter first." : "This notebook uses a newer format than ML Studio understands.");
  const { cells, metadata, nbformat: _f, nbformat_minor, ...extra } = raw;
  const seen = new Set<string>();
  return {
    cells: cells.map((c: any, i: number) => {
      const type = CELL_TYPES.has(c?.cell_type) ? c.cell_type : "raw";
      let id = typeof c?.id === "string" && c.id && !seen.has(c.id) ? c.id : newId();
      seen.add(id);
      const { cell_type: _t, id: _i, source: _s, outputs, execution_count, metadata: cm, ...rest } = c ?? {};
      void i;
      return {
        id,
        cell_type: type,
        source: text(c?.source),
        outputs: type === "code" && Array.isArray(outputs) ? outputs.filter((o: any) => o && typeof o.output_type === "string") : [],
        execution_count: type === "code" && Number.isInteger(execution_count) ? execution_count : null,
        metadata: cm && typeof cm === "object" ? cm : {},
        extra: rest,
      };
    }),
    metadata: metadata && typeof metadata === "object" ? metadata : {},
    nbformat: 4,
    nbformat_minor: Number.isInteger(nbformat_minor) ? nbformat_minor : 0,
    extra,
  };
}

/** Lines the way Jupyter writes them: each but the last keeps its newline. */
export function toLines(s: string): string[] {
  if (s === "") return [];
  const parts = s.split("\n");
  return parts.map((p, i) => (i < parts.length - 1 ? p + "\n" : p)).filter((p, i, a) => !(i === a.length - 1 && p === ""));
}

export function serializeNotebook(nb: Notebook): string {
  // Cell ids exist from nbformat 4.5; a notebook that had none gets them, as Jupyter does when it saves.
  const minor = Math.max(nb.nbformat_minor, 5);
  const cells = nb.cells.map((c) => {
    const base: Record<string, unknown> = { cell_type: c.cell_type, id: c.id, metadata: c.metadata, source: toLines(c.source) };
    if (c.cell_type === "code") {
      base.execution_count = c.execution_count;
      // Keys that only live while the cell runs (a display id for updates) are not part of the file.
      base.outputs = c.outputs.map(({ __display_id: _d, ...o }) => o);
    }
    return { ...c.extra, ...base };
  });
  return JSON.stringify({ ...nb.extra, cells, metadata: nb.metadata, nbformat: 4, nbformat_minor: minor }, null, 1) + "\n";
}
