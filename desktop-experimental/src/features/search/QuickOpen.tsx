import { useEffect, useRef, useState } from "react";
import { ipc } from "../../ipc";
import { baseName } from "../../lib/paths";

/** Ctrl/Cmd+P: type a few letters of a file name, Enter opens it. */
export function QuickOpen({ projectId, onOpen, onClose }: { projectId: string; onOpen: (path: string) => void; onClose: () => void }) {
  const [query, setQuery] = useState("");
  const [results, setResults] = useState<string[]>([]);
  const [index, setIndex] = useState(0);
  const input = useRef<HTMLInputElement>(null);
  useEffect(() => input.current?.focus(), []);

  useEffect(() => {
    let current = true;
    // Short pause so typing does not start a search per keystroke.
    const timer = setTimeout(() => {
      ipc
        .quickOpen(projectId, query, 30)
        .then((r) => current && (setResults(r), setIndex(0)))
        .catch(() => current && setResults([]));
    }, 60);
    return () => {
      current = false;
      clearTimeout(timer);
    };
  }, [projectId, query]);

  const choose = (path: string | undefined) => {
    if (!path) return;
    onOpen(path);
    onClose();
  };

  return (
    <div role="dialog" aria-label="Open a file" className="fixed inset-0 z-50 flex items-start justify-center bg-black/30 pt-24" onClick={onClose}>
      <div className="w-[560px] overflow-hidden rounded-lg border shadow-lg" style={{ background: "var(--bg)", borderColor: "var(--line)" }} onClick={(e) => e.stopPropagation()}>
        <input
          ref={input}
          aria-label="File name"
          className="input w-full rounded-none border-0 border-b"
          placeholder="Type a file name…"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Escape") onClose();
            else if (e.key === "ArrowDown") (e.preventDefault(), setIndex((i) => Math.min(i + 1, results.length - 1)));
            else if (e.key === "ArrowUp") (e.preventDefault(), setIndex((i) => Math.max(i - 1, 0)));
            else if (e.key === "Enter") choose(results[index]);
          }}
        />
        <ul role="listbox" className="max-h-80 overflow-auto">
          {results.length === 0 && <li className="muted px-3 py-2">{query ? "No file matches." : "No files."}</li>}
          {results.map((path, i) => (
            <li
              key={path}
              role="option"
              aria-selected={i === index}
              className="flex cursor-pointer items-baseline gap-2 px-3 py-1"
              style={{ background: i === index ? "color-mix(in srgb, var(--accent) 18%, transparent)" : undefined }}
              onMouseEnter={() => setIndex(i)}
              onClick={() => choose(path)}
            >
              <span>{baseName(path)}</span>
              <span className="muted truncate text-xs">{path.includes("/") ? path.slice(0, path.lastIndexOf("/")) : ""}</span>
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}
