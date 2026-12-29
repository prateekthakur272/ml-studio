import type { Run } from "@mlstudio/shared-types";
import { describe, expect, it, vi } from "vitest";
import { createRunsStore, type RunsApi } from "./store";

const run = (id: string, createdAt: number, status = "running"): Run => ({
  id, projectId: "p", kind: "train", name: id, status, config: {}, metrics: [], details: {}, logTail: "", runDir: "/r",
  output: null, error: null, progress: 0, resumedFrom: null, createdAt, finishedAt: null,
});
const apiOf = (over: Partial<RunsApi> = {}): RunsApi => ({
  list: vi.fn(async () => [run("a", 1), run("b", 2)]),
  get: vi.fn(async (id: string) => run(id, 5, "completed")),
  start: vi.fn(async () => run("c", 3)),
  resume: vi.fn(async () => run("d", 4)),
  cancel: vi.fn(async () => {}),
  remove: vi.fn(async () => {}),
  ...over,
});
const notFound = { code: "NOT_FOUND", message: "gone", details: null };

describe("runs store", () => {
  it("lists runs newest first", async () => {
    const store = createRunsStore(apiOf());
    await store.getState().refresh();
    expect(store.getState().runs.map((r) => r.id)).toEqual(["b", "a"]);
    expect(store.getState().loaded).toBe(true);
  });

  it("starting a run selects it; a refused start shows its message", async () => {
    const store = createRunsStore(apiOf());
    await store.getState().start({ kind: "train", name: "x", config: {} });
    expect(store.getState().selected).toBe("c");
    const refused = createRunsStore(apiOf({ start: vi.fn(async () => { throw { code: "INVALID_REQUEST", message: "no dataset", details: null }; }) }));
    expect(await refused.getState().start({ kind: "train", name: "x", config: {} })).toBeNull();
    expect(refused.getState().error).toBe("no dataset");
  });

  it("a changed run replaces its row; one deleted meanwhile disappears quietly", async () => {
    const api = apiOf();
    const store = createRunsStore(api);
    await store.getState().refresh();
    store.getState().select("a");
    await store.getState().changed("a");
    expect(store.getState().runs.find((r) => r.id === "a")?.status).toBe("completed");
    api.get = vi.fn(async () => { throw notFound; });
    await store.getState().changed("a");
    expect(store.getState().runs.map((r) => r.id)).toEqual(["b"]);
    expect(store.getState().selected).toBeNull();
    expect(store.getState().error).toBeNull();
  });

  it("compares runs by toggling, and forgets a removed one everywhere", async () => {
    const store = createRunsStore(apiOf());
    await store.getState().refresh();
    store.getState().toggleCompare("a");
    store.getState().toggleCompare("b");
    store.getState().toggleCompare("b");
    expect(store.getState().compared).toEqual(["a"]);
    store.getState().select("a");
    await store.getState().remove("a");
    expect(store.getState().compared).toEqual([]);
    expect(store.getState().selected).toBeNull();
  });

  it("a failed cancel is reported", async () => {
    const store = createRunsStore(apiOf({ cancel: vi.fn(async () => { throw { code: "INVALID_REQUEST", message: "not going", details: null }; }) }));
    await store.getState().cancel("a");
    expect(store.getState().error).toBe("not going");
  });
});
