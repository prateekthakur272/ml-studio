import type { WorkerStatus } from "@mlstudio/shared-types";
import { useEffect, useState } from "react";

/** Says whether this project's running services are inside the sandbox: nothing before any has started, a lock when
 *  every one is, and a warning when one is not (a system the sandbox does not support, or a setup that failed). */
export function SandboxStatus({ read, everyMs = 4000 }: { read: () => Promise<WorkerStatus[]>; everyMs?: number }) {
  const [services, setServices] = useState<WorkerStatus[]>([]);
  useEffect(() => {
    let live = true;
    const load = () => void read().then((s) => live && setServices(s.filter((w) => w.running))).catch(() => {});
    load();
    const timer = setInterval(load, everyMs);
    return () => {
      live = false;
      clearInterval(timer);
    };
  }, [read, everyMs]);
  if (services.length === 0) return null;
  const open = services.filter((w) => !w.sandbox.startsWith("confined"));
  if (open.length === 0) return <span title="The services of this project run in a sandbox: they cannot read your other files or use the network">🔒 sandboxed</span>;
  return (
    <span role="alert" style={{ color: "var(--danger)" }} title={open.map((w) => `${w.role}: ${w.sandbox}`).join("\n")}>
      ⚠ not sandboxed: {open.map((w) => w.role).join(", ")}
    </span>
  );
}
