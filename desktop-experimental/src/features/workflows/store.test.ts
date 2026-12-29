import type { Workflow, WorkflowRun } from "@mlstudio/shared-types";
import { describe, expect, it, vi } from "vitest";
import { createWorkflowsStore, type WorkflowsApi } from "./store";

const wf = (name: string): Workflow => ({ name, steps: [] });
const run = (id: string, createdAt: number, status = "running"): WorkflowRun => ({ id, projectId: "p", workflowName: "w", status, definition: {}, state: {}, createdAt, finishedAt: null });
const apiOf = (over: Partial<WorkflowsApi> = {}): WorkflowsApi => ({
  list: vi.fn(async () => ({ workflows: [wf("a"), wf("b")], problems: [] })), save: vi.fn(async () => {}), remove: vi.fn(async () => {}), start: vi.fn(async () => run("r1", 5)),
  cancel: vi.fn(async () => {}), runs: vi.fn(async () => [run("old", 1), run("newer", 2)]), run: vi.fn(async (id: string) => run(id, 9, "completed")), ...over,
});

describe("workflows store", () => {
  it("loads workflows and their runs, newest run first", async () => {
    const store = createWorkflowsStore(apiOf());
    await store.getState().refresh();
    expect(store.getState().workflows.map((w) => w.name)).toEqual(["a", "b"]);
    expect(store.getState().runs.map((r) => r.id)).toEqual(["newer", "old"]);
  });

  it("keeps the files that cannot be used, with their line, next to the good ones", async () => {
    const problem = { file: "typo.yaml", message: "unknown field `nedes`", line: 4, column: 5 };
    const store = createWorkflowsStore(apiOf({ list: vi.fn(async () => ({ workflows: [wf("a")], problems: [problem] })) }));
    await store.getState().refresh();
    expect(store.getState().problems).toEqual([problem]);
    expect(store.getState().workflows.length).toBe(1);
  });

  it("saving selects it; renaming removes the old file only after the new one is written", async () => {
    const calls: string[] = [];
    const api = apiOf({ save: vi.fn(async (w) => { calls.push(`save ${w.name}`); }), remove: vi.fn(async (n) => { calls.push(`remove ${n}`); }) });
    const store = createWorkflowsStore(api);
    expect(await store.getState().save(wf("b"), "old name")).toBe(true);
    expect(calls).toEqual(["save b", "remove old name"]);
    expect(store.getState().selected).toBe("b");
  });

  it("a refused save keeps the old one and shows why", async () => {
    const api = apiOf({ save: vi.fn(async () => { throw { code: "INVALID_REQUEST", message: "The steps wait for each other in a circle.", details: null }; }) });
    const store = createWorkflowsStore(api);
    expect(await store.getState().save(wf("x"), "x")).toBe(false);
    expect(store.getState().error).toMatch(/circle/);
    expect(api.remove).not.toHaveBeenCalled();
  });

  it("a started run shows at once and a change replaces it", async () => {
    const store = createWorkflowsStore(apiOf());
    await store.getState().refresh();
    await store.getState().start("a");
    expect(store.getState().runs[0]?.id).toBe("r1");
    await store.getState().changed("r1");
    expect(store.getState().runs.find((r) => r.id === "r1")?.status).toBe("completed");
    expect(store.getState().runs.filter((r) => r.id === "r1").length).toBe(1);
  });

  it("removing the selected workflow clears the selection", async () => {
    const store = createWorkflowsStore(apiOf({ list: vi.fn(async () => ({ workflows: [wf("b")], problems: [] })) }));
    store.getState().select("a");
    await store.getState().remove("a");
    expect(store.getState().selected).toBeNull();
  });
});
