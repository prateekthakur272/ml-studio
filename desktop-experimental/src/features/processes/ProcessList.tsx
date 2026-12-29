import type { ProcessInfo } from "@mlstudio/shared-types";
import { useEffect, useState } from "react";
import { ipc, on } from "../../ipc";
import { describeEnd, formatBytes, isRunning, sortProcesses } from "./format";

export function ProcessList({ projectId }: { projectId: string }) {
  const [processes, setProcesses] = useState<ProcessInfo[]>([]);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let alive = true;
    const load = () =>
      ipc.listProcesses(projectId).then((list) => alive && setProcesses(list)).catch((e) => alive && setError(e.message));
    void load();
    // Usage numbers are not pushed (they change every second): poll while visible.
    const timer = setInterval(load, 2000);
    const unlisten = on<ProcessInfo>("process://changed", (info) => {
      if (info.ownerProjectId !== projectId) return;
      setProcesses((all) => (all.some((p) => p.id === info.id) ? all.map((p) => (p.id === info.id ? info : p)) : [...all, info]));
    });
    return () => {
      alive = false;
      clearInterval(timer);
      void unlisten.then((stop) => stop());
    };
  }, [projectId]);

  const act = (run: () => Promise<void>) => run().catch((e) => setError(e.message));

  return (
    <div className="h-full overflow-auto p-2">
      {error && <div role="alert" style={{ color: "var(--danger)" }}>{error}</div>}
      {processes.length === 0 ? (
        <div className="p-3 muted">Nothing has run in this project yet.</div>
      ) : (
        <table className="w-full text-left">
          <thead className="muted">
            <tr><th>Process</th><th>State</th><th>PID</th><th>CPU</th><th>Memory</th><th>Result</th><th /></tr>
          </thead>
          <tbody>
            {sortProcesses(processes).map((p) => (
              <tr key={p.id} className="border-t" style={{ borderColor: "var(--line)" }}>
                <td>{p.processType}: {p.command.split(/[\\/]/).pop()}</td>
                <td>{p.state}</td>
                <td>{p.pid ?? "–"}</td>
                <td>{p.usage ? `${p.usage.cpuPercent.toFixed(0)}%` : "–"}</td>
                <td>{p.usage ? formatBytes(p.usage.memoryBytes) : "–"}</td>
                <td className="muted">{describeEnd(p)}{p.droppedBytes > 0 ? ` · ${formatBytes(p.droppedBytes)} of old output dropped` : ""}</td>
                <td className="text-right">
                  {isRunning(p.state) || p.state === "UNKNOWN" ? (
                    <>
                      <button className="btn" onClick={() => act(() => ipc.stopProcess(p.id))}>Stop</button>{" "}
                      <button className="btn" onClick={() => act(() => ipc.killProcess(p.id))}>Kill</button>
                    </>
                  ) : null}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </div>
  );
}
