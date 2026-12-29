import type { AccessGrant, WorkerStatus } from "@mlstudio/shared-types";
import { act, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

const invoke = vi.hoisted(() => vi.fn());
vi.mock("@tauri-apps/api/core", () => ({ invoke, Channel: class {} }));

import { ipc, setAccessAsker } from "../../ipc";
import { AccessDialog } from "./AccessDialog";
import { PermissionsDialog } from "./PermissionsDialog";
import { pathsOfError, useAccessPrompt } from "./prompt";
import { SandboxStatus } from "./SandboxStatus";

const needs = (...paths: string[]) => ({ code: "NEEDS_ACCESS", message: "This project may not read it yet.", details: JSON.stringify({ paths }) });

/** The host commands asked for, in order: every command goes through `host_call` by name. */
const commandsRun = () => invoke.mock.calls.map((c) => (c[0] === "host_call" ? c[1].command : c[0]));

beforeEach(() => {
  invoke.mockReset();
  setAccessAsker(null);
  useAccessPrompt.setState({ current: null, queue: [] });
});

describe("pathsOfError", () => {
  it("reads the paths a refusal carries and nothing else", () => {
    expect(pathsOfError(JSON.stringify({ paths: ["/a", "/b"] }))).toEqual(["/a", "/b"]);
    expect(pathsOfError(JSON.stringify({ paths: [1, "/a"] }))).toEqual(["/a"]);
    for (const bad of [null, undefined, "", "not json", "{}", JSON.stringify({ paths: [] }), JSON.stringify({ paths: "x" })]) {
      expect(pathsOfError(bad)).toBeNull();
    }
  });
});

describe("a refused action asks, and carries on once allowed", () => {
  it("asks about the paths, grants them, and runs the action again", async () => {
    const asker = vi.fn(async () => true);
    setAccessAsker(asker);
    invoke.mockRejectedValueOnce(needs("/data/faces", "/m/model.onnx")).mockResolvedValue({ format: "onnx" });
    const result = await ipc.modelOverview("p1", "/m/model.onnx");
    expect(result).toEqual({ format: "onnx" });
    expect(asker).toHaveBeenCalledWith("p1", ["/data/faces", "/m/model.onnx"], false);
    expect(commandsRun()).toEqual(["model_overview", "access_grant", "access_grant", "model_overview"]);
    expect(invoke).toHaveBeenCalledWith("host_call", { command: "access_grant", args: { projectId: "p1", path: "/data/faces" } });
  });

  it("finds the project inside a start request", async () => {
    const asker = vi.fn(async () => true);
    setAccessAsker(asker);
    invoke.mockRejectedValueOnce(needs("/d")).mockResolvedValue({ id: "r" });
    await ipc.runStart({ projectId: "p9", kind: "train", name: "x", config: {} });
    expect(asker).toHaveBeenCalledWith("p9", ["/d"], false);
  });

  it("when the person says no, the original refusal is what the caller sees and nothing is granted", async () => {
    setAccessAsker(async () => false);
    invoke.mockRejectedValue(needs("/d"));
    await expect(ipc.modelOverview("p1", "/d/m.onnx")).rejects.toMatchObject({ code: "NEEDS_ACCESS" });
    expect(commandsRun()).toEqual(["model_overview"]);
  });

  it("does not ask for other errors, without a project, or without a screen to ask on", async () => {
    const asker = vi.fn(async () => true);
    setAccessAsker(asker);
    invoke.mockRejectedValueOnce({ code: "NOT_FOUND", message: "gone", details: null });
    await expect(ipc.modelOverview("p1", "/x")).rejects.toMatchObject({ code: "NOT_FOUND" });
    invoke.mockRejectedValueOnce(needs("/d"));
    await expect(ipc.listProjects()).rejects.toMatchObject({ code: "NEEDS_ACCESS" });
    expect(asker).not.toHaveBeenCalled();
    setAccessAsker(null);
    invoke.mockRejectedValueOnce(needs("/d"));
    await expect(ipc.modelOverview("p1", "/d/m")).rejects.toMatchObject({ code: "NEEDS_ACCESS" });
  });

  it("gives up after trying again twice, so a path that never becomes readable cannot loop", async () => {
    const asker = vi.fn(async () => true);
    setAccessAsker(asker);
    invoke.mockImplementation(async (transport: string, request?: { command: string }) => {
      const command = transport === "host_call" ? request!.command : transport;
      if (command === "access_grant") return undefined;
      throw needs("/d");
    });
    await expect(ipc.modelOverview("p1", "/d/m")).rejects.toMatchObject({ code: "NEEDS_ACCESS" });
    expect(asker).toHaveBeenCalledTimes(2);
  });

  it("a grant the host refuses is reported, not retried", async () => {
    setAccessAsker(async () => true);
    invoke.mockImplementation(async (transport: string, request?: { command: string }) => {
      const command = transport === "host_call" ? request!.command : transport;
      if (command === "access_grant") throw { code: "INVALID_REQUEST", message: "That is too broad.", details: null };
      throw needs("/");
    });
    await expect(ipc.modelOverview("p1", "/m")).rejects.toMatchObject({ message: "That is too broad." });
  });
});

describe("AccessDialog", () => {
  it("shows the question and passes the answer back; a second question waits its turn", async () => {
    render(<AccessDialog />);
    expect(screen.queryByRole("dialog")).toBeNull();
    let first!: Promise<boolean>, second!: Promise<boolean>;
    act(() => {
      first = useAccessPrompt.getState().ask("p", ["/a/model.onnx"]);
      second = useAccessPrompt.getState().ask("p", ["/b/data"]);
    });
    expect(screen.getByRole("dialog").textContent).toContain("/a/model.onnx");
    expect(screen.getByRole("dialog").textContent).toContain("sandbox");
    fireEvent.click(screen.getByText("Allow"));
    expect(await first).toBe(true);
    await waitFor(() => expect(screen.getByRole("dialog").textContent).toContain("/b/data"));
    fireEvent.click(screen.getByText("Don't allow"));
    expect(await second).toBe(false);
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
  });
});

describe("datasets are mounted, not allowed", () => {
  const mountNeed = (...paths: string[]) => ({ code: "NEEDS_ACCESS", message: "not mounted", details: JSON.stringify({ paths, mount: true }) });

  it("asks to mount, mounts each path, and runs the action again", async () => {
    const asker = vi.fn(async () => true);
    setAccessAsker(asker);
    invoke.mockRejectedValueOnce(mountNeed("/mnt/faces")).mockResolvedValue({ format: "folders" });
    await ipc.datasetDescribe("p1", "/mnt/faces");
    expect(asker).toHaveBeenCalledWith("p1", ["/mnt/faces"], true);
    expect(commandsRun()).toEqual(["dataset_describe", "dataset_mount", "dataset_describe"]);
    expect(invoke).toHaveBeenCalledWith("host_call", { command: "dataset_mount", args: { projectId: "p1", path: "/mnt/faces" } });
  });

  it("says mount, and what it means, in the dialog", async () => {
    render(<AccessDialog />);
    act(() => void useAccessPrompt.getState().ask("p", ["/mnt/faces"], true));
    const box = screen.getByRole("dialog", { name: "Mount this dataset" });
    expect(box.textContent).toContain("Mount this dataset?");
    expect(box.textContent).toContain("nothing is copied or changed");
    fireEvent.click(within(box).getByText("Mount"));
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
  });
});

describe("PermissionsDialog", () => {
  const grant = (path: string): AccessGrant => ({ path, grantedAt: 1 });

  it("lists what is allowed and takes a permission back", async () => {
    let list = [grant("/data/faces"), grant("/m/model.onnx")];
    const api = { list: vi.fn(async () => list), revoke: vi.fn(async (p: string) => { list = list.filter((g) => g.path !== p); }) };
    render(<PermissionsDialog api={api} onClose={() => {}} />);
    expect((await screen.findByLabelText("Allowed paths")).textContent).toContain("/data/faces");
    fireEvent.click(screen.getAllByText("Take back")[0]!);
    await waitFor(() => expect(screen.getByLabelText("Allowed paths").textContent).not.toContain("/data/faces"));
    expect(api.revoke).toHaveBeenCalledWith("/data/faces");
  });

  it("says when nothing is allowed and shows a failure", async () => {
    const api = { list: vi.fn(async () => []), revoke: vi.fn(async () => {}) };
    const { unmount } = render(<PermissionsDialog api={api} onClose={() => {}} />);
    expect(await screen.findByText(/Nothing outside the project/)).toBeTruthy();
    unmount();
    render(<PermissionsDialog api={{ list: async () => { throw { code: "STORAGE", message: "no database", details: null }; }, revoke: vi.fn() }} onClose={() => {}} />);
    expect((await screen.findByRole("alert")).textContent).toBe("no database");
  });
});

describe("SandboxStatus", () => {
  const worker = (role: string, sandbox: string, running = true): WorkerStatus => ({ role: role as WorkerStatus["role"], projectId: "p", key: null, processId: "x", running, activeCalls: 0, sandbox });

  it("says nothing before a service runs, a lock when all are confined, a warning when one is not", async () => {
    const { container, rerender } = render(<SandboxStatus read={async () => []} everyMs={60_000} />);
    await waitFor(() => expect(container.textContent).toBe(""));
    rerender(<SandboxStatus read={async () => [worker("inspector", "confined (sandbox-exec)"), worker("tables", "confined (sandbox-exec)")]} everyMs={60_000} />);
    await waitFor(() => expect(container.textContent).toContain("sandboxed"));
    expect(container.textContent).not.toContain("not sandboxed");
    rerender(<SandboxStatus read={async () => [worker("inspector", "confined (sandbox-exec)"), worker("notebook", "not confined: this system has no sandbox support in ML Studio yet")]} everyMs={60_000} />);
    await waitFor(() => expect(screen.getByRole("alert").textContent).toContain("not sandboxed: notebook"));
  });

  it("ignores services that have stopped", async () => {
    const { container } = render(<SandboxStatus read={async () => [worker("inspector", "not confined: x", false)]} everyMs={60_000} />);
    await waitFor(() => expect(container.textContent).toBe(""));
  });
});
