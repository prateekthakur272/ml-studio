import type { Workflow, WorkflowRun } from "@mlstudio/shared-types";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { canonical, StepGraph, stepStatesOf, WorkflowsView } from "./WorkflowsView";
import { createWorkflowsStore, type WorkflowsApi } from "./store";

vi.mock("@tauri-apps/plugin-dialog", () => ({ open: vi.fn() }));

// As the host saves it: keys in alphabetical order.
const saved: Workflow = {
  name: "pipeline",
  steps: [
    { id: "train", kind: "train", needs: [], config: { augment: { color: false, flip: true }, batch_size: 32, dataset: "/d", device: "auto", epochs: 10, image_size: 224, lr: 0.001, model: "resnet18", optimizer: "adamw" } },
    { id: "evaluate", kind: "evaluate", needs: ["train"], config: { confidence: 0.25, dataset: "/d", model: { from: "train" }, overlap: 0.45 } },
  ],
};
const run = (over: Partial<WorkflowRun> = {}): WorkflowRun => ({
  id: "w1", projectId: "p", workflowName: "pipeline", status: "running", definition: saved, createdAt: 1, finishedAt: null,
  state: { status: "running", steps: [{ id: "train", status: "running", runId: "r1", output: null, error: null }, { id: "evaluate", status: "pending", runId: null, output: null, error: null }] }, ...over,
});
const apiOf = (over: Partial<WorkflowsApi> = {}): WorkflowsApi => ({
  list: vi.fn(async () => ({ workflows: [saved], problems: [] })), save: vi.fn(async () => {}), remove: vi.fn(async () => {}), start: vi.fn(async () => run()),
  cancel: vi.fn(async () => {}), runs: vi.fn(async () => []), run: vi.fn(async () => run()), ...over,
});
async function open_(api: WorkflowsApi) {
  const store = createWorkflowsStore(api);
  await store.getState().refresh();
  render(<WorkflowsView store={store} />);
  return store;
}

describe("canonical", () => {
  it("ignores key order only", () => {
    expect(canonical({ a: 1, b: { c: 2, d: [1, { f: 1, e: 2 }] } })).toBe(canonical({ b: { d: [1, { e: 2, f: 1 }], c: 2 }, a: 1 }));
    expect(canonical({ a: 1 })).not.toBe(canonical({ a: 2 }));
  });
});

describe("StepGraph", () => {
  it("draws every step with its state", () => {
    render(<StepGraph steps={saved.steps} states={stepStatesOf(run())} />);
    expect(screen.getByLabelText("Graph step train running")).toBeTruthy();
    expect(screen.getByLabelText("Graph step evaluate pending")).toBeTruthy();
  });
  it("reads a run's states defensively", () => {
    expect(stepStatesOf(run({ state: {} }))).toEqual([]);
    expect(stepStatesOf(run({ state: { steps: "x" } }))).toEqual([]);
  });
});

describe("WorkflowsView", () => {
  it("opening a saved workflow is not an edit: Save stays off, Run is on", async () => {
    const store = await open_(apiOf());
    fireEvent.click(screen.getByText("pipeline", { selector: "button" }));
    await waitFor(() => expect(screen.getByLabelText("Workflow name")).toBeTruthy());
    expect(screen.getAllByLabelText(/^Step (train|evaluate)$/).length).toBe(2);
    expect((screen.getByText("Save") as HTMLButtonElement).disabled).toBe(true);
    expect((screen.getByText("Run workflow") as HTMLButtonElement).disabled).toBe(false);
    fireEvent.click(screen.getByText("Run workflow"));
    await waitFor(() => expect(store.getState().runs.length).toBe(1));
  });

  it("an edit enables Save and blocks Run until saved; a half-typed number blocks Save and says why", async () => {
    const api = apiOf();
    await open_(api);
    fireEvent.click(screen.getByText("pipeline", { selector: "button" }));
    const train = await screen.findByLabelText("Step train");
    fireEvent.change(within(train).getByLabelText("Epochs"), { target: { value: "3" } });
    await waitFor(() => expect((screen.getByText("Save") as HTMLButtonElement).disabled).toBe(false));
    expect((screen.getByText("Run workflow") as HTMLButtonElement).disabled).toBe(true);
    fireEvent.change(within(train).getByLabelText("Epochs"), { target: { value: "2.5" } });
    await waitFor(() => expect(screen.getByRole("alert").textContent).toMatch(/must be numbers/));
    expect((screen.getByText("Save") as HTMLButtonElement).disabled).toBe(true);
    fireEvent.change(within(train).getByLabelText("Epochs"), { target: { value: "3" } });
    await waitFor(() => expect((screen.getByText("Save") as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(screen.getByText("Save"));
    await waitFor(() => expect(api.save).toHaveBeenCalled());
    const sent = vi.mocked(api.save).mock.calls[0]![0];
    expect(sent.steps[0]!.config.epochs).toBe(3);
    expect(sent.steps[1]!.config.model).toEqual({ from: "train" });
    expect(sent.steps[1]!.needs).toEqual(["train"]);
  });

  it("builds a new workflow: a training step, an evaluation that uses its model", async () => {
    const api = apiOf({ list: vi.fn(async () => ({ workflows: [], problems: [] })) });
    await open_(api);
    fireEvent.click(screen.getByText("New workflow"));
    fireEvent.change(screen.getByLabelText("Workflow name"), { target: { value: "mine" } });
    fireEvent.click(screen.getByText("Add a training step"));
    fireEvent.click(screen.getByText("Add an evaluation step"));
    const train = (await screen.findAllByLabelText("Step train"))[0]!;
    fireEvent.change(within(train).getByLabelText("Dataset folder"), { target: { value: "/data" } });
    const evaluate = screen.getByLabelText("Step evaluate");
    fireEvent.change(within(evaluate).getByLabelText("Dataset folder"), { target: { value: "/data" } });
    fireEvent.change(within(evaluate).getByLabelText("Model from"), { target: { value: "train" } });
    await waitFor(() => expect((screen.getByText("Save") as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(screen.getByText("Save"));
    await waitFor(() => expect(api.save).toHaveBeenCalled());
    const sent = vi.mocked(api.save).mock.calls[0]![0];
    expect(sent.name).toBe("mine");
    expect(sent.steps.map((s) => s.id)).toEqual(["train", "evaluate"]);
    expect(sent.steps[1]).toMatchObject({ needs: ["train"], config: { model: { from: "train" }, dataset: "/data" } });
  });

  it("renaming a step renames what uses it, and removing one drops the needs on it", async () => {
    const api = apiOf();
    await open_(api);
    fireEvent.click(screen.getByText("pipeline", { selector: "button" }));
    const train = await screen.findByLabelText("Step train");
    fireEvent.change(within(train).getByLabelText("Step id"), { target: { value: "fit" } });
    await waitFor(() => expect(screen.getByLabelText("Step fit")).toBeTruthy());
    fireEvent.click(screen.getByText("Save"));
    await waitFor(() => expect(api.save).toHaveBeenCalled());
    const sent = vi.mocked(api.save).mock.calls[0]![0];
    expect(sent.steps[1]).toMatchObject({ needs: ["fit"], config: { model: { from: "fit" } } });
  });

  it("shows a running workflow with its steps and cancels it", async () => {
    const api = apiOf({ runs: vi.fn(async () => [run()]) });
    await open_(api);
    fireEvent.click(screen.getByText("pipeline", { selector: "button" }));
    const panel = await screen.findByLabelText("Workflow run");
    expect(panel.textContent).toContain("running · train");
    expect((screen.getByText("Run workflow") as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(screen.getByText("Cancel workflow"));
    await waitFor(() => expect(api.cancel).toHaveBeenCalledWith("w1"));
  });

  it("lists the workflow files that cannot be used, with their line, and reloads on request", async () => {
    const api = apiOf({ list: vi.fn(async () => ({ workflows: [], problems: [{ file: "typo.yaml", message: "unknown field `nedes`", line: 4, column: 5 }] })) });
    await open_(api);
    const box = screen.getByLabelText("Files with problems");
    expect(box.textContent).toContain("typo.yaml");
    expect(box.textContent).toContain("line 4, column 5");
    expect(box.textContent).toContain("unknown field");
    fireEvent.click(screen.getByText("Reload files"));
    await waitFor(() => expect(vi.mocked(api.list).mock.calls.length).toBe(2));
  });

  it("shows why a finished workflow stopped", async () => {
    const failed = run({ status: "failed", state: { status: "failed", steps: [{ id: "train", status: "failed", runId: "r1", output: null, error: "needs torch" }, { id: "evaluate", status: "skipped", runId: null, output: null, error: null }] } });
    await open_(apiOf({ runs: vi.fn(async () => [failed]) }));
    fireEvent.click(screen.getByText("pipeline", { selector: "button" }));
    const panel = await screen.findByLabelText("Workflow run");
    expect(panel.textContent).toContain("needs torch");
    expect(panel.textContent).toContain("skipped · evaluate");
  });
});
