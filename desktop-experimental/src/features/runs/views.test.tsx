import type { Run } from "@mlstudio/shared-types";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { chartsFor, ExperimentsView } from "./ExperimentsView";
import { LineChart, tick } from "./LineChart";
import { evaluateRequest, trainRequest, type FormValues } from "./RunForms";
import { createRunsStore, type RunsApi } from "./store";

vi.mock("@tauri-apps/plugin-dialog", () => ({ open: vi.fn() }));

const run = (id: string, over: Partial<Run> = {}): Run => ({
  id, projectId: "p", kind: "train", name: id, status: "completed", config: { epochs: 2 },
  metrics: [{ epoch: 1, train_loss: 1, val_loss: 1.2, val_acc: 0.4 }, { epoch: 2, train_loss: 0.5, val_loss: 0.8, val_acc: 0.7 }],
  details: {}, logTail: "epoch 2 done", runDir: "/r", output: "/p/models/x.onnx", error: null, progress: 1, resumedFrom: null, createdAt: 1, finishedAt: 61_000, ...over,
});
const apiOf = (runs: Run[], over: Partial<RunsApi> = {}): RunsApi => ({
  list: async () => runs, get: async (id) => runs.find((r) => r.id === id) ?? run(id), start: vi.fn(async () => run("new", { status: "running", metrics: [] })),
  resume: vi.fn(async () => run("again")), cancel: vi.fn(async () => {}), remove: vi.fn(async () => {}), ...over,
});

const form = (over: Partial<FormValues> = {}): FormValues => ({
  name: "m", dataset: "/d", model: "resnet18", epochs: "3", batchSize: "8", imageSize: "64", lr: "0.01", optimizer: "adamw", device: "cpu",
  weights: "", flip: true, color: false, modelFile: "/m.onnx", split: "val", confidence: "0.3", overlap: "0.5", ...over,
});

describe("forms", () => {
  it("builds the training settings and refuses bad numbers", () => {
    expect(trainRequest(form())).toEqual({
      kind: "train", name: "m",
      config: { dataset: "/d", model: "resnet18", epochs: 3, batch_size: 8, image_size: 64, lr: 0.01, optimizer: "adamw", device: "cpu", augment: { flip: true, color: false } },
    });
    expect(trainRequest(form({ epochs: "2.5" }))).toMatch(/must be numbers/);
    expect(trainRequest(form({ lr: "" }))).toMatch(/must be numbers/);
    expect(trainRequest(form({ dataset: " " }))).toMatch(/dataset/);
    expect(trainRequest(form({ name: "" }))).toMatch(/name/);
    expect((trainRequest(form({ weights: "/w.pth" })) as { config: Record<string, unknown> }).config.weights).toBe("/w.pth");
  });

  it("builds the evaluation settings", () => {
    expect(evaluateRequest(form())).toEqual({ kind: "evaluate", name: "m", config: { model: "/m.onnx", dataset: "/d", confidence: 0.3, overlap: 0.5, split: "val" } });
    expect(evaluateRequest(form({ modelFile: "" }))).toMatch(/model/);
    expect(evaluateRequest(form({ confidence: "x" }))).toMatch(/numbers/);
  });
});

describe("charts", () => {
  it("draws train and validation of one measure in one chart, and one line per run when comparing", () => {
    const one = chartsFor([run("a")]);
    expect(one.map((c) => c.title)).toEqual(["loss", "acc"]);
    expect(one[0]?.lines.map((l) => l.label)).toEqual(["train", "val"]);
    const two = chartsFor([run("a"), run("b")]);
    expect(two[0]?.lines.map((l) => l.label)).toEqual(["a · train", "a · val", "b · train", "b · val"]);
    expect(new Set(two[0]?.lines.map((l) => l.color)).size).toBe(4);
  });

  it("says so when there is nothing to draw, and formats ticks", () => {
    render(<LineChart title="loss" lines={[]} />);
    expect(screen.getByText(/no values yet/)).toBeTruthy();
    expect([tick(0), tick(0.5), tick(12.34), tick(123456), tick(0.00001)]).toEqual(["0", "0.500", "12.3", "1.2e+5", "1.0e-5"]);
  });

  it("draws a single point and a flat line without breaking", () => {
    const { container } = render(<LineChart title="x" lines={[{ label: "a", color: "red", points: [{ x: 1, y: 2 }] }, { label: "b", color: "blue", points: [{ x: 1, y: 2 }, { x: 2, y: 2 }] }]} />);
    expect(container.querySelectorAll("polyline").length).toBe(2);
    expect(container.innerHTML).not.toContain("NaN");
  });
});

describe("ExperimentsView", () => {
  it("shows the start form when there are no runs and sends what was filled in", async () => {
    const api = apiOf([]);
    const store = createRunsStore(api);
    await store.getState().refresh();
    render(<ExperimentsView store={store} />);
    expect(screen.getByLabelText("New run")).toBeTruthy();
    fireEvent.click(screen.getByText("Start training"));
    expect(screen.getByRole("alert").textContent).toMatch(/dataset/);
    fireEvent.change(screen.getByLabelText("Dataset folder"), { target: { value: "/data" } });
    fireEvent.click(screen.getByText("Start training"));
    await waitFor(() => expect(api.start).toHaveBeenCalled());
    expect(vi.mocked(api.start).mock.calls[0]?.[0]).toMatchObject({ kind: "train", config: { dataset: "/data" } });
    await waitFor(() => expect(screen.getByLabelText("Run details")).toBeTruthy());
  });

  it("shows a run's metrics, log and output, and can resume a cancelled training", async () => {
    const api = apiOf([run("a", { status: "cancelled" })]);
    const store = createRunsStore(api);
    await store.getState().refresh();
    render(<ExperimentsView store={store} />);
    fireEvent.click(screen.getByText("a", { selector: "button *, button" }));
    expect(screen.getByLabelText("Metrics summary").textContent).toContain("val_acc");
    expect(screen.getByLabelText("Log").textContent).toBe("epoch 2 done");
    expect(screen.getByText("/p/models/x.onnx")).toBeTruthy();
    fireEvent.click(screen.getByText("Resume"));
    await waitFor(() => expect(api.resume).toHaveBeenCalledWith("a"));
  });

  it("offers to register the model of a finished training only", async () => {
    const api = apiOf([run("done"), run("run", { status: "running", finishedAt: null }), run("ev", { kind: "evaluate" })]);
    const store = createRunsStore(api);
    await store.getState().refresh();
    const onRegister = vi.fn();
    render(<ExperimentsView store={store} onRegister={onRegister} />);
    fireEvent.click(screen.getByText("done", { selector: "button" }));
    fireEvent.click(screen.getByText("Register this model"));
    expect(onRegister).toHaveBeenCalledWith(expect.objectContaining({ id: "done" }));
    fireEvent.click(screen.getByText("run", { selector: "button" }));
    expect(screen.queryByText("Register this model")).toBeNull();
    fireEvent.click(screen.getByText("ev", { selector: "button" }));
    expect(screen.queryByText("Register this model")).toBeNull();
  });

  it("a running run offers cancel and progress; a failed one shows why", async () => {
    const api = apiOf([run("r", { status: "running", progress: 0.4, finishedAt: null }), run("f", { status: "failed", error: "needs torch", createdAt: 0 })]);
    const store = createRunsStore(api);
    await store.getState().refresh();
    render(<ExperimentsView store={store} />);
    fireEvent.click(screen.getByText("r", { selector: "button" }));
    expect(screen.getByLabelText("Progress")).toBeTruthy();
    fireEvent.click(screen.getByText("Cancel"));
    await waitFor(() => expect(api.cancel).toHaveBeenCalledWith("r"));
    fireEvent.click(screen.getByText("f", { selector: "button" }));
    expect(screen.getByRole("alert").textContent).toBe("needs torch");
    expect(screen.queryByText("Cancel")).toBeNull();
  });
});
