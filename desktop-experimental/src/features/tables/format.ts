import type { ColumnProfile, TableFilter } from "@mlstudio/shared-types";

export const NUMERIC_TYPES = /^(U?TINYINT|U?SMALLINT|U?INTEGER|U?BIGINT|U?HUGEINT|FLOAT|DOUBLE|DECIMAL)/;

export const isNumericType = (type: string) => NUMERIC_TYPES.test(type);

/** A cell as text: missing values are shown as such, never as an empty string that looks like data. */
export function formatCell(value: unknown): { text: string; kind: "null" | "number" | "text" | "nested" } {
  if (value === null || value === undefined) return { text: "null", kind: "null" };
  if (typeof value === "number") return { text: Number.isInteger(value) ? String(value) : String(Number(value.toPrecision(10))), kind: "number" };
  if (typeof value === "boolean") return { text: String(value), kind: "text" };
  if (typeof value === "object") return { text: JSON.stringify(value), kind: "nested" };
  return { text: String(value), kind: "text" };
}

export function formatCount(n: number): string {
  return n.toLocaleString("en-US");
}

export function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  const units = ["KiB", "MiB", "GiB", "TiB"];
  let value = bytes / 1024;
  let i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  return `${value.toFixed(value < 10 ? 1 : 0)} ${units[i]}`;
}

export const OPERATORS: { op: string; label: string; needsValue: boolean }[] = [
  { op: "eq", label: "is", needsValue: true },
  { op: "ne", label: "is not", needsValue: true },
  { op: "gt", label: ">", needsValue: true },
  { op: "ge", label: "≥", needsValue: true },
  { op: "lt", label: "<", needsValue: true },
  { op: "le", label: "≤", needsValue: true },
  { op: "contains", label: "contains", needsValue: true },
  { op: "startswith", label: "starts with", needsValue: true },
  { op: "isnull", label: "is missing", needsValue: false },
  { op: "notnull", label: "is present", needsValue: false },
];

export function describeFilter(f: TableFilter): string {
  const o = OPERATORS.find((x) => x.op === f.op);
  return o?.needsValue ? `${f.column} ${o.label} ${JSON.stringify(f.value)}` : `${f.column} ${o?.label ?? f.op}`;
}

/** The bars of a column's histogram as fractions of the tallest bar (0 to 1). */
export function histogramBars(counts: number[]): number[] {
  const top = Math.max(0, ...counts);
  return counts.map((c) => (top === 0 ? 0 : c / top));
}

export function nullShare(p: ColumnProfile): number {
  const all = p.count + p.nulls;
  return all === 0 ? 0 : p.nulls / all;
}

/** A number for display in a profile: enough digits to tell values apart, not a long tail. */
export function formatStat(v: number | null | undefined): string {
  if (v === null || v === undefined) return "–";
  if (Number.isInteger(v)) return v.toLocaleString("en-US");
  return Math.abs(v) >= 1000 ? v.toLocaleString("en-US", { maximumFractionDigits: 1 }) : String(Number(v.toPrecision(4)));
}

const TABLE_EXTENSIONS = new Set(["csv", "tsv", "parquet", "pq", "json", "jsonl", "ndjson", "arrow", "feather", "ipc"]);
const BINARY_TABLES = new Set(["parquet", "pq", "arrow", "feather", "ipc"]);

export const isTableFile = (path: string) => TABLE_EXTENSIONS.has(path.slice(path.lastIndexOf(".") + 1).toLowerCase());

/** Files the text editor cannot show: they open as tables. */
export const isBinaryTable = (path: string) => BINARY_TABLES.has(path.slice(path.lastIndexOf(".") + 1).toLowerCase());
