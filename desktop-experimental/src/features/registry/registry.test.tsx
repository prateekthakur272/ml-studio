import type { ModelVersion, Run } from "@mlstudio/shared-types";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { metricsText, RegistryView } from "./RegistryView";
import { createRegistryStore, groupByName, suggestName, type RegistryApi } from "./store";

vi.mock("@tauri-apps/plugin-dialog", () => ({ open: vi.fn() }));

const mv = (id: string, name: string, version: number, over: Partial<ModelVersion> = {}): ModelVersion => ({
  id, projectId: "p", name, version, fileName: "m.onnx", sha256: "abcdef0123456789", sizeBytes: 2048, stage: "none", tags: [], notes: "",
  sourceRunId: null, metrics: {}, createdAt: 1_700_000_000_000, ...over,
});
const run = (id: string, over: Partial<Run> = {}): Run => ({
  id, projectId: "p", kind: "train", name: id, status: "completed", config: {}, metrics: [], details: {}, logTail: "", runDir: "/r",
  output: "/m.onnx", error: null, progress: 1, resumedFrom: null, createdAt: 1, finishedAt: 2, ...over,
});
const apiOf = (list: ModelVersion[], over: Partial<RegistryApi> = {}): RegistryApi => ({
  list: vi.fn(async () => list), register: vi.fn(async (r) => mv("new", r.name, 1)), setStage: vi.fn(async (id) => mv(id, "x", 1)),
  update: vi.fn(async (id, tags, notes) => mv(id, "cls", 1, { tags, notes })), remove: vi.fn(async () => {}),
  verify: vi.fn(async () => ({ state: "intact" as const })), filePath: vi.fn(async () => "/p/.mlstudio/registry/cls/v1/m.onnx"), ...over,
});
async function show(api: RegistryApi, runs: Run[] = []) {
  const store = createRegistryStore(api);
  await store.getState().refresh();
  render(<RegistryView store={store} runs={runs} />);
  return store;
}

describe("helpers", () => {
  it("groups by name, newest version first, and finds production", () => {
    const g = groupByName([mv("a", "b-model", 1), mv("b", "A-model", 1), mv("c", "b-model", 2, { stage: "production" })]);
    expect(g.map((x) => x.name)).toEqual(["A-model", "b-model"]);
    expect(g[1]?.versions.map((v) => v.version)).toEqual([2, 1]);
    expect(g[1]?.production?.id).toBe("c");
    expect(g[0]?.production).toBeNull();
  });
  it("makes a model name from a run name", () => {
    expect(suggestName("pipeline - train")).toBe("pipeline - train");
    expect(suggestName("a/b·c")).toBe("a-b-c");
    expect(suggestName("···")).toBe("-");
    expect(suggestName("")).toBe("model");
    expect(suggestName("x".repeat(80)).length).toBe(60);
  });
  it("shows a few numbers of the run and not the epoch", () => {
    expect(metricsText({ epoch: 3, train_loss: 0.5, val_acc: 0.91, note: "x", a: 1, b: 2 })).toBe("train_loss 0.500 · val_acc 0.910 · a 1.00");
    expect(metricsText(null)).toBe("");
  });
});

describe("RegistryView", () => {
  it("lists models with versions, stage, size, hash and the run they came from", async () => {
    await show(apiOf([mv("a", "cls", 1), mv("b", "cls", 2, { stage: "production", sourceRunId: "r1", metrics: { val_acc: 0.9 } })]), [run("r1")]);
    const section = screen.getByLabelText("Model cls");
    expect(section.textContent).toContain("2 versions · v2 in production");
    const v2 = within(section).getByLabelText("cls version 2");
    expect(v2.textContent).toContain("from run “r1”");
    expect(v2.textContent).toContain("val_acc 0.900");
    expect(v2.textContent).toContain("2.0 KiB · sha256 abcdef01");
    expect((within(v2).getByLabelText("Stage of version 2") as HTMLSelectElement).value).toBe("production");
  });

  it("changing a stage asks the host and reads the list again", async () => {
    const api = apiOf([mv("a", "cls", 1)]);
    await show(api);
    fireEvent.change(screen.getByLabelText("Stage of version 1"), { target: { value: "production" } });
    await waitFor(() => expect(api.setStage).toHaveBeenCalledWith("a", "production"));
    await waitFor(() => expect(vi.mocked(api.list).mock.calls.length).toBe(2));
  });

  it("verifies a file and says what it found", async () => {
    const api = apiOf([mv("a", "cls", 1)]);
    await show(api);
    fireEvent.click(screen.getByText("Verify"));
    await waitFor(() => expect(screen.getByRole("status").textContent).toContain("as registered"));
    vi.mocked(api.verify).mockResolvedValueOnce({ state: "changed", actual: "zz" });
    fireEvent.click(screen.getByText("Verify"));
    await waitFor(() => expect(screen.getByRole("status").textContent).toContain("has changed"));
    vi.mocked(api.verify).mockResolvedValueOnce({ state: "missing" });
    fireEvent.click(screen.getByText("Verify"));
    await waitFor(() => expect(screen.getByRole("status").textContent).toContain("is missing"));
  });

  it("edits tags and notes, and deleting needs a second click", async () => {
    const api = apiOf([mv("a", "cls", 1)]);
    await show(api);
    fireEvent.click(screen.getByText("Edit"));
    fireEvent.change(screen.getByLabelText("Tags"), { target: { value: "edge, v2 ," } });
    fireEvent.change(screen.getByLabelText("Version notes"), { target: { value: "better" } });
    fireEvent.click(screen.getByText("Save"));
    await waitFor(() => expect(api.update).toHaveBeenCalledWith("a", ["edge", "v2"], "better"));
    fireEvent.click(screen.getByText("Delete"));
    expect(api.remove).not.toHaveBeenCalled();
    fireEvent.click(screen.getByText("Really delete"));
    await waitFor(() => expect(api.remove).toHaveBeenCalledWith("a"));
  });

  it("a refused delete shows why and the version stays", async () => {
    const api = apiOf([mv("a", "cls", 1, { stage: "production" })], { remove: vi.fn(async () => { throw { code: "INVALID_REQUEST", message: "This version is in production.", details: null }; }) });
    await show(api);
    fireEvent.click(screen.getByText("Delete"));
    fireEvent.click(screen.getByText("Really delete"));
    await waitFor(() => expect(screen.getByRole("alert").textContent).toContain("in production"));
    expect(screen.getByLabelText("cls version 1")).toBeTruthy();
  });

  it("registers a finished training, with the run's name when none is typed", async () => {
    const api = apiOf([]);
    await show(api, [run("t1", { name: "my run" }), run("t2", { status: "running" }), run("e1", { kind: "evaluate" })]);
    expect(screen.getAllByRole("option").map((o) => o.textContent)).toEqual(["Choose…", "my run"]);
    fireEvent.click(screen.getByText("Register"));
    expect(screen.getByRole("alert").textContent).toMatch(/Choose a finished training|name/);
    fireEvent.change(screen.getByLabelText("Training"), { target: { value: "t1" } });
    fireEvent.click(screen.getByText("Register"));
    await waitFor(() => expect(api.register).toHaveBeenCalledWith({ name: "my run", notes: "", tags: [], runId: "t1" }));
  });

  it("registers a file by path", async () => {
    const api = apiOf([]);
    await show(api);
    fireEvent.change(screen.getByLabelText("Model name"), { target: { value: "imported" } });
    fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/x/m.onnx" } });
    fireEvent.click(screen.getByText("Register"));
    await waitFor(() => expect(api.register).toHaveBeenCalledWith({ name: "imported", notes: "", tags: [], path: "/x/m.onnx" }));
  });
});
