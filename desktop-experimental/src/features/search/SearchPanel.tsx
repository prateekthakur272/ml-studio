import type { SearchResult, TextMatch } from "@mlstudio/shared-types";
import { useEffect, useMemo, useRef, useState } from "react";
import { ipc, toAppError } from "../../ipc";

export function groupByFile(matches: TextMatch[]): [string, TextMatch[]][] {
  const groups = new Map<string, TextMatch[]>();
  for (const m of matches) groups.set(m.path, [...(groups.get(m.path) ?? []), m]);
  return [...groups.entries()];
}

/** Ctrl/Cmd+Shift+F: text search over the project, with literal / whole word / case / regular expression. */
export function SearchPanel({ projectId, onOpen, focusKey }: { projectId: string; onOpen: (path: string, line: number, column: number) => void; focusKey: number }) {
  const [pattern, setPattern] = useState("");
  const [regex, setRegex] = useState(false);
  const [caseSensitive, setCase] = useState(false);
  const [wholeWord, setWord] = useState(false);
  const [result, setResult] = useState<SearchResult | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const input = useRef<HTMLInputElement>(null);
  useEffect(() => input.current?.focus(), [focusKey]);

  useEffect(() => {
    if (!pattern) {
      setResult(null);
      setError(null);
      return;
    }
    let current = true;
    const timer = setTimeout(() => {
      setBusy(true);
      ipc
        .searchText(projectId, { pattern, regex, caseSensitive, wholeWord }, 500)
        .then((r) => current && (setResult(r), setError(null)))
        .catch((e) => {
          if (!current) return;
          const err = toAppError(e);
          // A newer search replaced this one: nothing to show for it.
          if (err.code !== "CANCELLED") (setError(err.message), setResult(null));
        })
        .finally(() => current && setBusy(false));
    }, 250);
    return () => {
      current = false;
      clearTimeout(timer);
      void ipc.cancelSearch(projectId).catch(() => {});
    };
  }, [projectId, pattern, regex, caseSensitive, wholeWord]);

  const groups = useMemo(() => (result ? groupByFile(result.matches) : []), [result]);
  const toggle = (label: string, on: boolean, set: (v: boolean) => void, title: string) => (
    <button className="btn" aria-pressed={on} title={title} aria-label={title} onClick={() => set(!on)} style={on ? { borderColor: "var(--accent)" } : undefined}>
      {label}
    </button>
  );

  return (
    <div className="flex h-full flex-col">
      <div className="flex flex-col gap-1 border-b p-2" style={{ borderColor: "var(--line)" }}>
        <input ref={input} className="input" aria-label="Search text" placeholder="Search in the project" value={pattern} onChange={(e) => setPattern(e.target.value)} />
        <div className="flex gap-1">
          {toggle("Aa", caseSensitive, setCase, "Match case")}
          {toggle("W", wholeWord, setWord, "Whole word")}
          {toggle(".*", regex, setRegex, "Regular expression")}
        </div>
      </div>
      <div className="min-h-0 flex-1 overflow-auto p-2">
        {error && <div role="alert" style={{ color: "var(--danger)" }}>{error}</div>}
        {busy && <div className="muted">Searching…</div>}
        {result && !busy && (
          <div className="muted mb-1" aria-live="polite">
            {result.matches.length === 0 ? "No results." : `${result.matches.length}${result.truncated ? "+" : ""} results in ${groups.length} files`}
            {result.truncated && " (showing the first ones: narrow the search)"}
          </div>
        )}
        {groups.map(([path, matches]) => (
          <div key={path} className="mb-2">
            <div className="font-medium">{path}</div>
            {matches.map((m, i) => (
              <button key={i} className="flex w-full gap-2 px-2 py-0.5 text-left hover:bg-black/5" onClick={() => onOpen(m.path, m.line, m.column)}>
                <span className="muted w-8 shrink-0 text-right">{m.line}</span>
                <span className="truncate">{m.text.trim()}</span>
              </button>
            ))}
          </div>
        ))}
      </div>
    </div>
  );
}
