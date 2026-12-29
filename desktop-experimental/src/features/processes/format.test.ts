import type { ProcessInfo } from "@mlstudio/shared-types";
import { describeEnd, formatBytes, isRunning, sortProcesses } from "./format";

const info = (over: Partial<ProcessInfo>): ProcessInfo => ({
  id: "a", parentId: null, pid: 1, pidStartedAt: null, processType: "cli", command: "/bin/x", args: [],
  workingDirectory: null, environmentProfile: null, ownerProjectId: "p", ownerJobId: null, backend: "local",
  state: "RUNNING", exitCode: null, exitReason: null, createdAt: 1, startedAt: 1, exitedAt: null,
  interactive: false, logPath: null, usage: null, droppedBytes: 0, ...over,
});

it("formats sizes", () => {
  expect(formatBytes(512)).toBe("512 B");
  expect(formatBytes(1536)).toBe("1.5 KiB");
  expect(formatBytes(5 * 1024 ** 3)).toBe("5.0 GiB");
});

it("says how a process ended", () => {
  expect(describeEnd(info({ exitReason: { kind: "normal" }, exitCode: 3 }))).toBe("exit code 3");
  expect(describeEnd(info({ exitReason: { kind: "signal", number: 9 } }))).toBe("killed by signal 9");
  expect(describeEnd(info({ exitReason: { kind: "host_restarted" } }))).toMatch(/app closed/);
  expect(describeEnd(info({ exitReason: { kind: "start_failed", message: "no such file" } }))).toContain("no such file");
  expect(describeEnd(info({}))).toBe("");
});

it("lists running processes first, then newest", () => {
  const list = [
    info({ id: "old-done", state: "EXITED", createdAt: 1 }),
    info({ id: "new-done", state: "EXITED", createdAt: 5 }),
    info({ id: "running", state: "RUNNING", createdAt: 2 }),
  ];
  expect(sortProcesses(list).map((p) => p.id)).toEqual(["running", "new-done", "old-done"]);
  expect(isRunning("STOPPING")).toBe(true);
  expect(isRunning("CANCELLED")).toBe(false);
});
