import { useEffect, useMemo, useRef } from "react";
import { renderMarkdown } from "./markdown";
import type { Cell } from "./model";
import { OutputView } from "./OutputView";

type Props = {
  cell: Cell;
  selected: boolean;
  editing: boolean;
  running: boolean;
  queued: boolean;
  onSelect: () => void;
  onEdit: (editing: boolean) => void;
  onSource: (source: string) => void;
  onRun: () => void;
  onRunAdvance: () => void;
  onRunInsert: () => void;
  onType: (type: Cell["cell_type"]) => void;
  onMove: (delta: -1 | 1) => void;
  onDelete: () => void;
  onAddBelow: () => void;
  onClearOutputs: () => void;
};

const mark = (c: Cell, running: boolean, queued: boolean) => (running ? "[*]" : queued ? "[ ]" : c.execution_count !== null ? `[${c.execution_count}]` : "[ ]");

export function CellView(p: Props) {
  const { cell } = p;
  const area = useRef<HTMLTextAreaElement>(null);
  const rendered = useMemo(() => (cell.cell_type === "markdown" ? renderMarkdown(cell.source) : ""), [cell.cell_type, cell.source]);
  const showEditor = cell.cell_type !== "markdown" || p.editing || cell.source.trim() === "";

  // The editor is as tall as its text.
  useEffect(() => {
    const el = area.current;
    if (!el) return;
    el.style.height = "auto";
    el.style.height = `${Math.max(el.scrollHeight, 28)}px`;
  }, [cell.source, showEditor]);
  useEffect(() => {
    if (p.selected && showEditor && p.editing !== undefined) area.current?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [p.selected]);

  return (
    <section
      aria-label={`${cell.cell_type} cell`}
      data-selected={p.selected}
      onClick={p.onSelect}
      className="group mb-2 flex rounded border"
      style={{ borderColor: p.selected ? "var(--accent)" : "var(--line)" }}
    >
      <div className="muted w-12 shrink-0 select-none pt-1 text-right text-xs" aria-label={cell.cell_type === "code" ? "execution count" : undefined}>
        {cell.cell_type === "code" ? mark(cell, p.running, p.queued) : ""}
      </div>
      <div className="min-w-0 flex-1 py-1 pr-2">
        {showEditor ? (
          <textarea
            ref={area}
            aria-label={`${cell.cell_type} cell source`}
            className="w-full resize-none bg-transparent px-2 font-mono text-sm outline-none"
            style={{ background: cell.cell_type === "code" ? "color-mix(in srgb, var(--panel) 70%, transparent)" : undefined }}
            spellCheck={false}
            value={cell.source}
            onFocus={p.onSelect}
            onChange={(e) => p.onSource(e.target.value)}
            onKeyDown={(e) => {
              const mod = e.ctrlKey || e.metaKey;
              if (e.key === "Enter" && e.shiftKey) (e.preventDefault(), p.onRunAdvance(), p.onEdit(false));
              else if (e.key === "Enter" && mod) (e.preventDefault(), p.onRun(), p.onEdit(false));
              else if (e.key === "Enter" && e.altKey) (e.preventDefault(), p.onRunInsert());
              else if (e.key === "Tab" && !e.shiftKey && !mod) {
                // A tab indents, as in an editor, rather than moving focus away.
                e.preventDefault();
                const el = e.currentTarget;
                const at = el.selectionStart;
                p.onSource(cell.source.slice(0, at) + "    " + cell.source.slice(el.selectionEnd));
                requestAnimationFrame(() => (el.selectionStart = el.selectionEnd = at + 4));
              }
            }}
          />
        ) : (
          <div
            className="markdown px-2"
            onDoubleClick={() => p.onEdit(true)}
            title="Double-click to edit"
            // Sanitised by renderMarkdown.
            dangerouslySetInnerHTML={{ __html: rendered }}
            onClick={(e) => {
              // A link inside a notebook never navigates the app window.
              if ((e.target as HTMLElement).closest("a")) e.preventDefault();
            }}
          />
        )}
        {cell.cell_type === "code" && cell.outputs.length > 0 && (
          <div className="mt-1 px-2" aria-label="outputs">
            {cell.outputs.map((o, i) => <OutputView key={i} output={o} />)}
          </div>
        )}
      </div>
      {p.selected && (
        <div className="flex shrink-0 flex-col gap-1 p-1" aria-label="cell actions">
          {cell.cell_type === "code" ? <button className="btn" onClick={p.onRun} aria-label="Run cell" title="Run (Ctrl/Cmd+Enter)">▶</button> : <button className="btn" onClick={() => p.onEdit(!p.editing)} aria-label="Edit or render">✎</button>}
          <select className="input" aria-label="Cell type" value={cell.cell_type} onChange={(e) => p.onType(e.target.value as Cell["cell_type"])}>
            <option value="code">Code</option>
            <option value="markdown">Markdown</option>
            <option value="raw">Raw</option>
          </select>
          <button className="btn" aria-label="Move cell up" onClick={() => p.onMove(-1)}>↑</button>
          <button className="btn" aria-label="Move cell down" onClick={() => p.onMove(1)}>↓</button>
          <button className="btn" aria-label="Add cell below" onClick={p.onAddBelow}>+</button>
          {cell.cell_type === "code" && cell.outputs.length > 0 && <button className="btn" aria-label="Clear outputs" onClick={p.onClearOutputs}>⌫</button>}
          <button className="btn" aria-label="Delete cell" onClick={p.onDelete} style={{ color: "var(--danger)" }}>🗑</button>
        </div>
      )}
    </section>
  );
}
