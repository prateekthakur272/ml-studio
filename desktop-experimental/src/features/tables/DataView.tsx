import { useVirtualizer } from "@tanstack/react-virtual";
import { open } from "@tauri-apps/plugin-dialog";
import { useEffect, useMemo, useRef, useState } from "react";
import { baseName } from "../../lib/paths";
import { formatBytes, formatCell, formatCount, isNumericType, OPERATORS, describeFilter } from "./format";
import { ProfilePanel } from "./ProfilePanel";
import { BLOCK, rowAt, type TableView } from "./tableView";

const ROW = 26;
const COLUMN = 170;
const INDEX = 70;

/** A table file read in place: the rows are fetched as they scroll into view, 200 at a time. */
export function DataView({ view, onOpenFile }: { view: TableView; onOpenFile?: (path: string) => void }) {
  const path = view((s) => s.path);
  const description = view((s) => s.description);
  const total = view((s) => s.total);
  const blocks = view((s) => s.blocks);
  const sort = view((s) => s.sort);
  const filters = view((s) => s.filters);
  const error = view((s) => s.error);
  const loading = view((s) => s.loading);
  const search = view((s) => s.search);
  const [typed, setTyped] = useState("");
  const [profiling, setProfiling] = useState(false);
  const scroller = useRef<HTMLDivElement>(null);
  const columns = description?.columns ?? [];

  // Typing in the search box searches a moment after the last key.
  useEffect(() => {
    if (typed === search) return;
    const timer = setTimeout(() => view.getState().setSearch(typed), 300);
    return () => clearTimeout(timer);
  }, [typed, search, view]);
  useEffect(() => setTyped(view.getState().search), [path, view]);

  const virtual = useVirtualizer({
    count: total,
    getScrollElement: () => scroller.current,
    estimateSize: () => ROW,
    overscan: 12,
    initialRect: { width: 900, height: 400 },
  });
  const items = virtual.getVirtualItems();
  const first = items[0]?.index ?? 0;
  const last = items.at(-1)?.index ?? 0;
  useEffect(() => {
    if (items.length) view.getState().ensureRows(first, last);
  }, [first, last, items.length, view, total]);
  // A new question starts at the top.
  useEffect(() => {
    scroller.current?.scrollTo?.({ top: 0 });
  }, [sort, filters, search]);

  const width = INDEX + columns.length * COLUMN;

  if (!path) {
    return (
      <div className="grid h-full place-items-center p-4 text-center muted">
        <div>
          <div className="font-medium" style={{ color: "var(--text)" }}>No table open</div>
          <div className="mb-2">Open a CSV, TSV, Parquet, JSON, JSON Lines or Arrow file. It is read in place, a page at a time.</div>
          <button
            className="btn btn-primary"
            onClick={async () => {
              const chosen = await open({ multiple: false, directory: false, title: "Choose a table file", filters: [{ name: "Tables", extensions: ["csv", "tsv", "parquet", "json", "jsonl", "ndjson", "arrow", "feather"] }] });
              if (typeof chosen === "string") (onOpenFile ?? ((p) => void view.getState().open(p)))(chosen);
            }}
          >
            Open a file…
          </button>
        </div>
      </div>
    );
  }

  return (
    <div className="flex h-full flex-col">
      <div className="flex flex-wrap items-center gap-2 border-b px-3 py-1" style={{ borderColor: "var(--line)" }}>
        <span className="font-medium" title={path}>{baseName(path)}</span>
        {description && (
          <span className="muted">
            {formatCount(total)}{total !== description.rowCount ? ` of ${formatCount(description.rowCount)}` : ""} rows · {columns.length} columns · {formatBytes(description.sizeBytes)} · {description.format}
          </span>
        )}
        <input
          className="input ml-auto"
          aria-label="Search the table"
          placeholder="Search every column"
          value={typed}
          onChange={(e) => setTyped(e.target.value)}
        />
        <button className="btn" aria-pressed={profiling} onClick={() => { setProfiling(!profiling); if (!profiling) void view.getState().loadProfile(); }}>Profile</button>
        <button className="btn" onClick={() => view.getState().close()}>Close</button>
      </div>

      <FilterBar view={view} columns={columns.map((c) => c.name)} />

      {error && <div role="alert" className="px-3 py-1" style={{ color: "var(--danger)" }}>{error}</div>}

      <div className="flex min-h-0 flex-1">
        <div ref={scroller} className="min-w-0 flex-1 overflow-auto" role="grid" aria-label="Table rows" aria-rowcount={total + 1}>
          <div style={{ width, minWidth: "100%" }}>
            <div className="sticky top-0 z-10 flex border-b" style={{ background: "var(--panel)", borderColor: "var(--line)" }} role="row">
              <div className="muted shrink-0 px-2 text-right" style={{ width: INDEX }}>#</div>
              {columns.map((c) => {
                const active = sort?.column === c.name;
                return (
                  <button
                    key={c.name}
                    role="columnheader"
                    aria-sort={active ? (sort!.descending ? "descending" : "ascending") : "none"}
                    className="shrink-0 truncate px-2 text-left font-medium"
                    style={{ width: COLUMN }}
                    title={`${c.name} (${c.type}): click to sort`}
                    onClick={() => view.getState().cycleSort(c.name)}
                  >
                    {c.name} <span className="muted text-xs">{c.type.toLowerCase()}</span> {active ? (sort!.descending ? "▼" : "▲") : ""}
                  </button>
                );
              })}
            </div>
            <div style={{ height: virtual.getTotalSize(), position: "relative" }}>
              {items.map((item) => {
                const row = rowAt(blocks, item.index);
                return (
                  <div key={item.key} role="row" aria-rowindex={item.index + 2} className="absolute flex border-b" style={{ top: 0, transform: `translateY(${item.start}px)`, height: ROW, width: "100%", borderColor: "var(--line)" }}>
                    <div className="muted shrink-0 px-2 text-right" style={{ width: INDEX }}>{item.index + 1}</div>
                    {columns.map((c, i) => {
                      if (!row) return <div key={c.name} className="shrink-0 px-2 muted" style={{ width: COLUMN }}>{i === 0 ? "…" : ""}</div>;
                      const cell = formatCell(row[i]);
                      return (
                        <div
                          key={c.name}
                          role="gridcell"
                          title={cell.text}
                          className="shrink-0 truncate px-2"
                          style={{ width: COLUMN, textAlign: cell.kind === "number" || isNumericType(c.type) ? "right" : "left", fontStyle: cell.kind === "null" ? "italic" : undefined, color: cell.kind === "null" ? "var(--muted)" : undefined }}
                        >
                          {cell.text}
                        </div>
                      );
                    })}
                  </div>
                );
              })}
            </div>
            {total === 0 && !loading && <div className="muted p-4">{filters.length || search ? "No rows match." : "This table has no rows."}</div>}
          </div>
        </div>
        {profiling && <ProfilePanel view={view} />}
      </div>
    </div>
  );
}

function FilterBar({ view, columns }: { view: TableView; columns: string[] }) {
  const filters = view((s) => s.filters);
  const [column, setColumn] = useState("");
  const [op, setOp] = useState("eq");
  const [value, setValue] = useState("");
  const chosen = column || columns[0] || "";
  const needsValue = OPERATORS.find((o) => o.op === op)?.needsValue ?? true;
  const numberish = useMemo(() => value.trim() !== "" && !Number.isNaN(Number(value)), [value]);
  const add = () => {
    if (!chosen || (needsValue && value === "")) return;
    // A number the person typed is compared as a number; the worker converts it to the column's type.
    view.getState().addFilter({ column: chosen, op, value: needsValue ? (numberish ? Number(value) : value) : undefined });
    setValue("");
  };
  return (
    <div className="flex flex-wrap items-center gap-1 border-b px-3 py-1" style={{ borderColor: "var(--line)" }}>
      <select className="input" aria-label="Filter column" value={chosen} onChange={(e) => setColumn(e.target.value)}>
        {columns.map((c) => <option key={c}>{c}</option>)}
      </select>
      <select className="input" aria-label="Filter operator" value={op} onChange={(e) => setOp(e.target.value)}>
        {OPERATORS.map((o) => <option key={o.op} value={o.op}>{o.label}</option>)}
      </select>
      {needsValue && (
        <input className="input" aria-label="Filter value" placeholder="value" value={value} onChange={(e) => setValue(e.target.value)} onKeyDown={(e) => e.key === "Enter" && add()} />
      )}
      <button className="btn" onClick={add} disabled={!chosen || (needsValue && value === "")}>Add filter</button>
      {filters.map((f, i) => (
        <span key={i} className="flex items-center gap-1 rounded border px-2" style={{ borderColor: "var(--line)" }}>
          {describeFilter(f)}
          <button aria-label={`Remove filter ${describeFilter(f)}`} className="muted" onClick={() => view.getState().removeFilter(i)}>×</button>
        </span>
      ))}
      {filters.length > 0 && <button className="underline" onClick={() => view.getState().clearFilters()}>Clear all</button>}
    </div>
  );
}

export { BLOCK };
