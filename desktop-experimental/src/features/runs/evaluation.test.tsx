import type { EvaluationReport, Run } from "@mlstudio/shared-types";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { ConfusionTable, EvaluationPanel, ReportView } from "./EvaluationPanel";
import { ExperimentsView } from "./ExperimentsView";
import { RunForm } from "./RunForms";
import { createRunsStore } from "./store";

const report = (over: Partial<EvaluationReport> = {}): EvaluationReport => ({
  task: "classification", split: "val", evaluated: 36, skipped: 2, seconds: 0.16, metrics: { accuracy: 0.9444, f1: 0.93, calibration_error: 0.3 },
  notes: ["The model's classes were matched by position."],
  classes: [{ name: "red", support: 12, scores: { precision: 1, recall: 0.9 } }, { name: "blue", support: 24, scores: { precision: 0.8, recall: 1 } }],
  confusion: { labels: ["red", "blue"], matrix: [[11, 1], [0, 24]] },
  curves: [{ name: "red", points: [[0.1, 1], [0.5, 0.9], [1, 0.8]] }],
  confidenceCorrect: [0, 1, 2, 0, 0, 0, 0, 0, 0, 5], confidenceWrong: [1, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  mistakes: [{ id: 3, truth: "blue", predicted: "red", confidence: 0.95, correct: false }, { id: 1, truth: "red", predicted: "blue", confidence: 0.6, correct: false }], mistakeCount: 2, ...over,
});
const run = (over: Partial<Run> = {}): Run => ({
  id: "e1", projectId: "p", kind: "evaluate", name: "check", status: "completed", config: {}, metrics: [], details: {}, logTail: "", runDir: "/r",
  output: "/r/result.json", error: null, progress: 1, resumedFrom: null, createdAt: 1, finishedAt: 2, ...over,
});

describe("ReportView", () => {
  it("shows the scores, the classes, the matrix, the curves and the mistakes", () => {
    render(<ReportView report={report()} />);
    const scores = screen.getByLabelText("Scores").textContent!;
    expect(scores).toContain("Accuracy");
    expect(scores).toContain("94.4%");
    expect(scores).toContain("Calibration error");
    const text = screen.getByLabelText("Evaluation result").textContent!;
    expect(text).toContain("36 samples evaluated, 2 skipped");
    expect(text).toContain("split val");
    expect(text).toContain("matched by position");
    const classes = within(screen.getByLabelText("Scores by class")).getAllByRole("row");
    expect(classes.length).toBe(3);
    expect(classes[1]!.textContent).toContain("red");
    expect(classes[1]!.textContent).toContain("90.0%");
    expect(screen.getByLabelText("Precision against recall")).toBeTruthy();
    expect(screen.getByRole("img", { name: /Confidence of correct and wrong/ })).toBeTruthy();
    const mistakes = within(screen.getByLabelText("Mistakes")).getAllByRole("row");
    expect(mistakes[1]!.textContent).toContain("95.0%");
    expect(text).toContain("2, the most confident first");
  });

  it("says when there were no mistakes and leaves out what the task does not have", () => {
    render(<ReportView report={report({ mistakes: [], mistakeCount: 0, confusion: null, curves: [], classes: [], confidenceCorrect: [], confidenceWrong: [], notes: [] })} />);
    expect(screen.getByLabelText("Evaluation result").textContent).toContain("none");
    for (const absent of ["Confusion matrix", "Scores by class", "Mistakes", "Precision against recall"]) expect(screen.queryByLabelText(absent)).toBeNull();
  });

  it("shades the diagonal and the errors differently and shows every count", () => {
    render(<ConfusionTable confusion={{ labels: ["a", "b"], matrix: [[5, 1], [0, 0]] }} />);
    const cells = screen.getByLabelText("Confusion matrix").querySelectorAll("tbody td");
    expect([...cells].map((c) => c.textContent)).toEqual(["5", "1", "0", "0"]);
    expect((cells[0] as HTMLElement).style.background).toContain("rgb(46, 158, 87)");
    expect((cells[1] as HTMLElement).style.background).toContain("rgb(225, 105, 42)");
    expect((cells[2] as HTMLElement).style.background).toBe("");
  });
});

describe("EvaluationPanel", () => {
  it("reads the result and shows an error when it cannot", async () => {
    const load = vi.fn(async () => report());
    const { unmount } = render(<EvaluationPanel load={load} runId="e1" />);
    expect(screen.getByText("Reading the result…")).toBeTruthy();
    await screen.findByLabelText("Evaluation result");
    expect(load).toHaveBeenCalledWith("e1");
    unmount();
    render(<EvaluationPanel load={async () => { throw { code: "NOT_FOUND", message: "The result file is missing.", details: null }; }} runId="e2" />);
    expect((await screen.findByRole("alert")).textContent).toBe("The result file is missing.");
  });
});

describe("in the Experiments screen", () => {
  it("shows the result of a finished evaluation and of nothing else", async () => {
    const runs = [run(), run({ id: "t1", kind: "train", name: "train" }), run({ id: "e2", name: "going", status: "running", finishedAt: null })];
    const store = createRunsStore({ list: async () => runs, get: async (id) => runs.find((r) => r.id === id)!, start: vi.fn(), resume: vi.fn(), cancel: vi.fn(), remove: vi.fn() });
    await store.getState().refresh();
    const loadReport = vi.fn(async () => report());
    render(<ExperimentsView store={store} loadReport={loadReport} />);
    fireEvent.click(screen.getByText("check", { selector: "button" }));
    await screen.findByLabelText("Evaluation result");
    fireEvent.click(screen.getByText("train", { selector: "button" }));
    expect(screen.queryByLabelText("Evaluation result")).toBeNull();
    fireEvent.click(screen.getByText("going", { selector: "button" }));
    expect(screen.queryByLabelText("Evaluation result")).toBeNull();
    await waitFor(() => expect(loadReport).toHaveBeenCalledTimes(1));
  });
});

describe("the dataset field", () => {
  it("offers the mounted names and sends the name chosen, not a path", () => {
    const onStart = vi.fn();
    const { container } = render(<RunForm busy={false} datasetNames={["faces", "cars"]} onStart={onStart} />);
    expect([...container.querySelectorAll("datalist option")].map((o) => o.getAttribute("value"))).toEqual(["faces", "cars"]);
    fireEvent.change(screen.getByLabelText("Dataset folder"), { target: { value: "faces" } });
    fireEvent.click(screen.getByText("Start training"));
    expect(onStart).toHaveBeenCalledWith(expect.objectContaining({ kind: "train", config: expect.objectContaining({ dataset: "faces" }) }));
  });

  it("says how to get names when nothing is mounted, and still takes a path", () => {
    const onStart = vi.fn();
    render(<RunForm busy={false} onStart={onStart} />);
    expect(screen.getByText(/Mount datasets in the Datasets tab/)).toBeTruthy();
    fireEvent.change(screen.getByLabelText("Dataset folder"), { target: { value: "/mnt/other" } });
    fireEvent.click(screen.getByText("Start training"));
    expect(onStart.mock.calls[0]![0].config.dataset).toBe("/mnt/other");
  });
});
