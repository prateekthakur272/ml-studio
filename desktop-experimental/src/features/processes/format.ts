import type { ProcessInfo, ProcessState } from "@mlstudio/shared-types";

export const isRunning = (s: ProcessState) => s === "STARTING" || s === "RUNNING" || s === "STOPPING";

export function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${Math.round(bytes)} B`;
  const units = ["KiB", "MiB", "GiB", "TiB"];
  let value = bytes / 1024;
  let unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return `${value.toFixed(value < 10 ? 1 : 0)} ${units[unit]}`;
}

export function describeEnd(p: ProcessInfo): string {
  const reason = p.exitReason;
  if (!reason) return "";
  switch (reason.kind) {
    case "normal": return `exit code ${p.exitCode ?? "?"}`;
    case "requested": return "stopped on request";
    case "timed_out": return "stopped: time limit";
    case "signal": return reason.number ? `killed by signal ${reason.number}` : "killed by a signal";
    case "host_restarted": return "the app closed while it ran";
    case "start_failed": return `could not start: ${reason.message}`;
  }
}

/** Newest first, running before finished. */
export function sortProcesses(list: ProcessInfo[]): ProcessInfo[] {
  return [...list].sort((a, b) => {
    const live = Number(isRunning(b.state)) - Number(isRunning(a.state));
    return live !== 0 ? live : b.createdAt - a.createdAt;
  });
}
