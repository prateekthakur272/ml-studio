import { useRef, useState } from "react";
import { useSettings } from "../../stores/settings";
import { TerminalView } from "./TerminalView";

type Tab = { key: number; title: string; exited: boolean };

export function TerminalPanel({ projectId }: { projectId: string }) {
  const fontSize = useSettings((s) => s.settings.terminalFontSize);
  const next = useRef(1);
  const [tabs, setTabs] = useState<Tab[]>([{ key: 0, title: "Shell 1", exited: false }]);
  const [active, setActive] = useState(0);

  const add = () => {
    const key = next.current++;
    setTabs((t) => [...t, { key, title: `Shell ${key + 1}`, exited: false }]);
    setActive(key);
  };
  const close = (key: number) => {
    setTabs((t) => {
      const rest = t.filter((x) => x.key !== key);
      if (key === active && rest.length) setActive(rest[rest.length - 1]!.key);
      return rest;
    });
  };

  return (
    <div className="flex h-full flex-col">
      <div className="flex items-center gap-1 border-b px-2 py-1" style={{ borderColor: "var(--line)" }}>
        {tabs.map((t) => (
          <span
            key={t.key}
            className="flex items-center gap-1 rounded px-2 py-0.5"
            style={{ background: t.key === active ? "var(--panel)" : "transparent", border: "1px solid var(--line)" }}
          >
            <button onClick={() => setActive(t.key)}>
              {t.title}
              {t.exited ? " (ended)" : ""}
            </button>
            <button aria-label={`Close ${t.title}`} className="muted" onClick={() => close(t.key)}>×</button>
          </span>
        ))}
        <button className="btn" aria-label="New terminal" onClick={add}>+</button>
      </div>
      <div className="min-h-0 flex-1">
        {tabs.length === 0 && <div className="p-3 muted">No terminals open.</div>}
        {tabs.map((t) => (
          <TerminalView
            key={t.key}
            projectId={projectId}
            fontSize={fontSize}
            visible={t.key === active}
            onStarted={() => {}}
            onExit={() => setTabs((all) => all.map((x) => (x.key === t.key ? { ...x, exited: true } : x)))}
          />
        ))}
      </div>
    </div>
  );
}
