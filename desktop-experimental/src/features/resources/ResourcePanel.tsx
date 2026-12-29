import type { ResourceReport } from "@mlstudio/shared-types";
import { useEffect, useState } from "react";
import { toAppError } from "../../ipc";
import { formatSize } from "../models/format";

const percent = (part: number, whole: number) => (whole > 0 ? Math.min(100, (part / whole) * 100) : 0);

function Bar({ label, value, detail }: { label: string; value: number; detail: string }) {
  return (
    <div className="flex items-center gap-2 text-xs">
      <span className="w-20 shrink-0 muted">{label}</span>
      <progress value={value} max={100} aria-label={label} style={{ flex: 1, maxWidth: 260 }} />
      <span className="w-52">{detail}</span>
    </div>
  );
}

/** What the machine and this project's running processes use now, read every couple of seconds while the tab is open. */
export function ResourcePanel({ read, everyMs = 2000 }: { read: () => Promise<ResourceReport>; everyMs?: number }) {
  const [report, setReport] = useState<ResourceReport | null>(null);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    let live = true;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const tick = async () => {
      try {
        const next = await read();
        if (live) {
          setReport(next);
          setError(null);
        }
      } catch (e) {
        if (live) setError(toAppError(e).message);
      }
      if (live) timer = setTimeout(() => void tick(), everyMs);
    };
    void tick();
    return () => {
      live = false;
      clearTimeout(timer);
    };
  }, [read, everyMs]);

  if (!report) return <div className="muted p-3">{error ?? "Reading…"}</div>;
  const m = report.machine;
  return (
    <div className="flex h-full flex-col gap-2 overflow-auto p-3" aria-label="Resources">
      {error && <div role="alert" style={{ color: "var(--danger)" }}>{error}</div>}
      <Bar label="CPU" value={m.cpuPercent} detail={`${m.cpuPercent.toFixed(0)}% of ${m.cpuCount} cores`} />
      <Bar label="Memory" value={percent(m.memoryUsedBytes, m.memoryTotalBytes)} detail={`${formatSize(m.memoryUsedBytes)} of ${formatSize(m.memoryTotalBytes)}`} />
      {m.disk && <Bar label="Disk" value={100 - percent(m.disk.freeBytes, m.disk.totalBytes)} detail={`${formatSize(m.disk.freeBytes)} free of ${formatSize(m.disk.totalBytes)}`} />}
      {m.gpus.map((g) => (
        <div key={g.name}>
          <Bar label="GPU" value={g.utilizationPercent} detail={`${g.name}: ${g.utilizationPercent.toFixed(0)}%`} />
          <Bar label="GPU memory" value={percent(g.memoryUsedBytes, g.memoryTotalBytes)} detail={`${formatSize(g.memoryUsedBytes)} of ${formatSize(g.memoryTotalBytes)}`} />
        </div>
      ))}
      {m.gpus.length === 0 && m.gpuNote && <div className="muted text-xs">{m.gpuNote}</div>}
      <table className="text-xs" aria-label="Processes">
        <thead><tr className="muted"><th align="left">Process</th><th align="right">CPU</th><th align="right">Memory</th><th align="right">Programs</th></tr></thead>
        <tbody>
          {report.processes.length === 0 && <tr><td colSpan={4} className="muted">No process of this project is running.</td></tr>}
          {report.processes.map((p) => (
            <tr key={p.processId}>
              <td>{p.label}</td><td align="right">{p.cpuPercent.toFixed(0)}%</td><td align="right">{formatSize(p.memoryBytes)}</td><td align="right">{p.processes}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
