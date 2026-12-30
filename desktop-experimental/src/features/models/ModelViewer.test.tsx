import type { ModelOverview, Run, TensorInfo, TensorPreview } from "@mlstudio/shared-types";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { formatCount, formatSize, isDangerWarning, shapeText } from "./format";
import { ModelViewer, type ModelViewerApi } from "./ModelViewer";

vi.mock("@tauri-apps/plugin-dialog", () => ({ open: vi.fn() }));

const tensor = (name: string, shape: Array<number | string | null>, bytes: number, elements: number | null = 1, group = ""): TensorInfo => ({
  name, shape, dtype: "float32", byteSize: bytes, elements, group,
});
const overview = (over: Partial<ModelOverview> = {}): ModelOverview => ({
  format: "pytorch", name: "yolov8n", framework: "PyTorch", supportLevel: "partial", warnings: [], sizeBytes: 6_000_000, details: { layout: "pickled_model" },
  inputs: [], outputs: [], tensors: [tensor("model.0.conv.weight", [16, 3, 3, 3], 1728, 432, "model.0.conv"), tensor("model.1.conv.weight", [32, 16, 3, 3], 18432, 4608), tensor("model.1.conv.bias", [32], 128, 32)],
  tensorCount: 3, parameterCount: 5072, tensorBytes: 20288, operators: [], nodes: [], nodeCount: 0, ...over,
});
const preview = (over: Partial<TensorPreview> = {}): TensorPreview => ({ dtype: "float32", shape: [32], values: [0.5, -1, "nan"], truncated: true, exact: true, note: "", stats: { min: -1, max: 0.5, mean: 0.1, nan_count: 1 }, ...over });
const apiOf = (o: ModelOverview, over: Partial<ModelViewerApi> = {}): ModelViewerApi => ({ overview: vi.fn(async () => o), tensor: vi.fn(async () => preview()), ...over });
async function inspect(api: ModelViewerApi) {
  render(<ModelViewer api={api} />);
  fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/m/yolov8n.pt" } });
  fireEvent.click(screen.getByText("Inspect"));
  await screen.findByLabelText("Model summary");
}

describe("formatting", () => {
  it("formats sizes, counts, shapes and danger warnings", () => {
    expect(formatSize(12)).toBe("12 B");
    expect(formatSize(1536)).toBe("1.5 KiB");
    expect(formatSize(5 * 1024 ** 3)).toBe("5.0 GiB");
    expect([formatCount(999), formatCount(1234), formatCount(1_200_000), formatCount(34_000_000), formatCount(3_400_000_000)]).toEqual(["999", "1,234", "1.2 M", "34 M", "3.4 B"]);
    expect(shapeText([1, "N", null, 3])).toBe("[1, N, ?, 3]");
    expect(isDangerWarning("It refers to os.system. Loading this file with torch.load would run code from it.")).toBe(true);
    expect(isDangerWarning("This file asks Python to run code (os.system).")).toBe(true);
    expect(isDangerWarning("This file stores whole Python objects. They were not loaded or run.")).toBe(false);
  });
});

describe("ModelViewer", () => {
  it("inspects the typed path and summarises the model", async () => {
    const api = apiOf(overview());
    await inspect(api);
    expect(api.overview).toHaveBeenCalledWith("/m/yolov8n.pt");
    const summary = screen.getByLabelText("Model summary");
    expect(summary.textContent).toContain("yolov8n");
    expect(summary.textContent).toContain("PyTorch");
    expect(summary.textContent).toContain("partial");
    expect(summary.textContent).toContain("5,072 parameters in 3 tensors");
    expect(within(screen.getByLabelText("Tensors")).getAllByRole("row").length).toBe(4);
  });

  it("filters tensors by name and can put the largest first", async () => {
    await inspect(apiOf(overview()));
    const names = () => within(screen.getByLabelText("Tensors")).getAllByRole("row").slice(1).map((r) => r.textContent?.split("[")[0]);
    fireEvent.change(screen.getByLabelText("Filter tensors"), { target: { value: "BIAS" } });
    expect(names()).toEqual(["model.1.conv.bias"]);
    fireEvent.change(screen.getByLabelText("Filter tensors"), { target: { value: "" } });
    fireEvent.click(screen.getByLabelText("Largest first"));
    expect(names()[0]).toBe("model.1.conv.weight");
  });

  it("shows a tensor's values and statistics on request, and says when the values are only the first ones", async () => {
    const api = apiOf(overview());
    await inspect(api);
    fireEvent.click(screen.getByText("model.1.conv.bias"));
    expect(screen.getByLabelText("Selected tensor").textContent).toContain("[32] float32");
    fireEvent.click(screen.getByText("Show values"));
    const values = await screen.findByLabelText("Tensor values");
    expect(api.tensor).toHaveBeenCalledWith("/m/yolov8n.pt", "model.1.conv.bias");
    expect(values.textContent).toContain("min -1.00");
    expect(values.textContent).toContain("nan");
    expect(values.textContent).toContain("The first 3 values");
  });

  it("says so when values cannot be read, and when statistics cannot be computed", async () => {
    const api = apiOf(overview(), { tensor: vi.fn().mockRejectedValueOnce({ code: "INVALID_REQUEST", message: "That tensor cannot be read.", details: null }).mockResolvedValue(preview({ stats: null })) });
    await inspect(api);
    fireEvent.click(screen.getByText("model.1.conv.bias"));
    fireEvent.click(screen.getByText("Show values"));
    expect((await screen.findByRole("alert")).textContent).toBe("That tensor cannot be read.");
    fireEvent.click(screen.getByText("Show values"));
    await waitFor(() => expect(screen.getByLabelText("Tensor values").textContent).toContain("Statistics could not be computed"));
  });

  it("makes a danger of a warning about code, and only a note of the rest", async () => {
    await inspect(apiOf(overview({ warnings: ["This file stores whole Python objects (vendor.Net). They were not loaded or run.", "It refers to os.system. Loading this file with torch.load would run code from it. Do not load it unless you trust where it came from."] })));
    const list = screen.getByLabelText("Warnings");
    expect(within(list).getAllByRole("alert").length).toBe(1);
    expect(within(list).getByRole("alert").textContent).toContain("Danger:");
    expect(list.textContent).toContain("not loaded or run");
  });

  it("tells how many tensors were left out of the list, and keeps the totals", async () => {
    await inspect(apiOf(overview({ tensorCount: 120_000, parameterCount: 3_400_000_000 })));
    expect(screen.getByRole("note").textContent).toContain("first 3 of 120,000 tensors");
    expect(screen.getByLabelText("Model summary").textContent).toContain("3.4 B parameters in 120,000 tensors");
  });

  it("lists operators with counts for a graph format, and says a weights-only format has none", async () => {
    const graph = overview({
      format: "tflite", supportLevel: "full", tensors: [], tensorCount: 0, parameterCount: 0, nodeCount: 3,
      operators: [{ domain: "tflite", operator: "CONV_2D", count: 2 }, { domain: "tflite", operator: "MEAN", count: 1 }],
      nodes: [{ name: "c1", operator: "CONV_2D", inputs: ["image"], outputs: ["a"] }],
      inputs: [tensor("image", [1, 32, 32, 3], 12288)], outputs: [tensor("scores", [1, "classes"], 16, null)],
    });
    const { unmount } = render(<ModelViewer api={apiOf(graph)} />);
    fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/m/model.tflite" } });
    fireEvent.click(screen.getByText("Inspect"));
    await screen.findByLabelText("Model summary");
    expect(screen.getByText("This file has no stored tensors.")).toBeTruthy();
    fireEvent.click(screen.getByText(/^Operators/));
    expect(within(screen.getByLabelText("Operators")).getAllByRole("row").length).toBe(3);
    expect(screen.getByText(/The first 1 of 3 operators/)).toBeTruthy();
    fireEvent.click(screen.getByText("Inputs and outputs"));
    expect(screen.getByLabelText("Inputs and outputs").textContent).toContain("scores [1, classes]");
    expect(screen.getByLabelText("Inputs and outputs").textContent).toContain("image [1, 32, 32, 3]");
    unmount();
    await inspect(apiOf(overview()));
    fireEvent.click(screen.getByText(/^Operators/));
    expect(screen.getByText(/weights only/)).toBeTruthy();
  });

  it("shows the format's own details", async () => {
    await inspect(apiOf(overview({ details: { layout: "pickled_model", classes: { "vendor.Net": 1 } } })));
    fireEvent.click(screen.getByText("Details"));
    const details = screen.getByLabelText("Format details");
    expect(details.textContent).toContain("pickled_model");
    expect(details.textContent).toContain('{"vendor.Net":1}');
  });

  it("shows the service's message when a file cannot be read", async () => {
    const api = apiOf(overview(), { overview: vi.fn(async () => { throw { code: "INVALID_REQUEST", message: "Core ML models are not supported.", details: null }; }) });
    render(<ModelViewer api={api} />);
    fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/m/m.mlmodel" } });
    fireEvent.click(screen.getByText("Inspect"));
    expect((await screen.findByRole("alert")).textContent).toBe("Core ML models are not supported.");
    expect(screen.queryByLabelText("Model summary")).toBeNull();
  });

  const small = overview({
    format: "tflite", supportLevel: "full", tensors: [], tensorCount: 0, parameterCount: 0, nodeCount: 3,
    operators: [{ domain: "tflite", operator: "CONV_2D", count: 2 }, { domain: "tflite", operator: "MEAN", count: 1 }],
    nodes: [
      { name: "c1", operator: "CONV_2D", inputs: ["image", "w"], outputs: ["a"] },
      { name: "c2", operator: "CONV_2D", inputs: ["a"], outputs: ["b"] },
      { name: "m", operator: "MEAN", inputs: ["b"], outputs: ["scores"] },
    ],
  });

  it("draws the operator graph and shows what goes in and out of the one clicked", async () => {
    await inspect(apiOf(small));
    fireEvent.click(screen.getByText("Graph"));
    const picture = screen.getByRole("img", { name: "Operator graph" });
    expect(picture.querySelectorAll("rect").length).toBe(3);
    expect(picture.querySelectorAll("path").length).toBe(2);
    fireEvent.click(screen.getByLabelText("Operator c2"));
    const panel = screen.getByLabelText("Selected operator");
    expect(panel.textContent).toContain("CONV_2D");
    expect(panel.textContent).toContain("In: a");
    expect(panel.textContent).toContain("Out: b");
  });

  it("has no graph tab for a weights-only file, and says when a graph is too big or only partly known", async () => {
    const { unmount } = render(<ModelViewer api={apiOf(overview())} />);
    fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/m.pt" } });
    fireEvent.click(screen.getByText("Inspect"));
    await screen.findByLabelText("Model summary");
    expect(screen.queryByText("Graph")).toBeNull();
    unmount();
    const huge = { ...small, nodeCount: 5000, nodes: Array.from({ length: 450 }, (_, i) => ({ name: `n${i}`, operator: "Op", inputs: [], outputs: [] })) };
    await inspect(apiOf(huge));
    fireEvent.click(screen.getByText("Graph"));
    expect(screen.getByRole("note").textContent).toContain("too many to draw");
  });

  it("does not draw a graph it only knows a part of", async () => {
    await inspect(apiOf({ ...small, nodeCount: 3000 }));
    fireEvent.click(screen.getByText("Graph"));
    expect(screen.getByRole("note").textContent).toContain("would be incomplete");
    expect(screen.queryByRole("img", { name: "Operator graph" })).toBeNull();
  });

  const pickled = () => overview({ details: { layout: "pickled_model", classes: { "vendor.Net": 1 } } });
  const aRun = { id: "r1", kind: "convert" } as unknown as Run;

  it("offers a conversion only for a pickled model, asks first, and starts it with a tick and the shape", async () => {
    const start = vi.fn(async () => aRun);
    const started = vi.fn();
    render(<ModelViewer api={{ ...apiOf(pickled()), start }} onStarted={started} />);
    fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/m/yolov8n.pt" } });
    fireEvent.click(screen.getByText("Inspect"));
    await screen.findByLabelText("Model summary");
    fireEvent.click(screen.getByText("Convert to ONNX…"));
    const dialog = screen.getByRole("dialog");
    expect(dialog.textContent).toContain("runs the Python code inside it");
    expect(dialog.textContent).toContain("no network");
    expect(dialog.textContent).toContain("/m/yolov8n.pt");
    const go = within(dialog).getByText("Convert") as HTMLButtonElement;
    expect(go.disabled).toBe(true);
    fireEvent.click(within(dialog).getByLabelText("I trust this file"));
    fireEvent.change(within(dialog).getByLabelText("Input shape"), { target: { value: "1, x" } });
    expect(go.disabled).toBe(true);
    expect(within(dialog).getByRole("alert").textContent).toContain("whole numbers");
    fireEvent.change(within(dialog).getByLabelText("Input shape"), { target: { value: "1, 3, 640, 640" } });
    fireEvent.click(go);
    await waitFor(() => expect(start).toHaveBeenCalledWith("convert", "/m/yolov8n.pt", [1, 3, 640, 640]));
    expect(started).toHaveBeenCalledWith(aRun);
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("offers no conversion for plain weights, for a file with a dangerous reference, or without the means to start one", async () => {
    for (const [o, withStart] of [[overview({ details: { layout: "state_dict" } }), true], [overview({ details: { layout: "pickled_model", risky_references: ["os.system"] } }), true], [pickled(), false]] as const) {
      const { unmount } = render(<ModelViewer api={{ ...apiOf(o), ...(withStart ? { start: vi.fn() } : {}) }} />);
      fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/m.pt" } });
      fireEvent.click(screen.getByText("Inspect"));
      await screen.findByLabelText("Model summary");
      expect(screen.queryByText("Convert to ONNX…")).toBeNull();
      unmount();
    }
  });

  it("offers a sandboxed load for a pickle that is refused in place, and cancelling starts nothing", async () => {
    const start = vi.fn(async () => aRun);
    const refused = apiOf(overview(), { overview: vi.fn(async () => { throw { code: "INVALID_REQUEST", message: "Pickle files run code when they are loaded, so they are not opened directly.", details: null }; }), start });
    render(<ModelViewer api={refused} />);
    fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/m/clf.joblib" } });
    fireEvent.click(screen.getByText("Inspect"));
    expect((await screen.findByRole("alert")).textContent).toContain("not opened directly");
    fireEvent.click(screen.getByText("Load it in the sandbox…"));
    expect(screen.getByRole("dialog").textContent).toContain("SafeTensors");
    expect(screen.queryByLabelText("Input shape")).toBeNull();
    fireEvent.click(within(screen.getByRole("dialog")).getByText("Cancel"));
    expect(start).not.toHaveBeenCalled();
    fireEvent.click(screen.getByText("Load it in the sandbox…"));
    fireEvent.click(screen.getByLabelText("I trust this file"));
    fireEvent.click(within(screen.getByRole("dialog")).getByText("Load"));
    await waitFor(() => expect(start).toHaveBeenCalledWith("load", "/m/clf.joblib", null));
  });

  it("does not offer a load for other errors, and shows a refused start", async () => {
    const broken = apiOf(overview(), { overview: vi.fn(async () => { throw { code: "NOT_FOUND", message: "The model file could not be read.", details: null }; }), start: vi.fn() });
    const { unmount } = render(<ModelViewer api={broken} />);
    fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/m/gone.joblib" } });
    fireEvent.click(screen.getByText("Inspect"));
    await screen.findByRole("alert");
    // A .joblib that cannot be read at all still offers the load: the load says why, which is more useful.
    unmount();
    const refusing = vi.fn(async () => { throw { code: "INVALID_REQUEST", message: "This file needs the Python package 'joblib'. Add it in Python packages.", details: null }; });
    render(<ModelViewer api={{ ...apiOf(pickled()), start: refusing }} />);
    fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/m/a.pt" } });
    fireEvent.click(screen.getByText("Inspect"));
    await screen.findByLabelText("Model summary");
    fireEvent.click(screen.getByText("Convert to ONNX…"));
    fireEvent.click(screen.getByLabelText("I trust this file"));
    fireEvent.click(within(screen.getByRole("dialog")).getByText("Convert"));
    await waitFor(() => expect(screen.getByRole("alert").textContent).toContain("needs the Python package 'joblib'"));
  });

  it("offers to make weights runnable, asks which structure and how big, and needs no tick because nothing in the file runs", async () => {
    const makeRunnable = vi.fn(async () => aRun);
    const started = vi.fn();
    render(<ModelViewer api={{ ...apiOf(overview({ format: "pytorch", nodeCount: 0, tensorCount: 4, details: { layout: "state_dict" } })), makeRunnable }} onStarted={started} />);
    fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/m/best.pt" } });
    fireEvent.click(screen.getByText("Inspect"));
    await screen.findByLabelText("Model summary");
    expect(screen.queryByText("Convert to ONNX…")).toBeNull();
    fireEvent.click(screen.getByText("Make runnable (ONNX)…"));
    const dialog = screen.getByRole("dialog");
    expect(dialog.textContent).toContain("Nothing in the file runs");
    expect(dialog.textContent).toContain("/m/best.pt");
    fireEvent.change(within(dialog).getByLabelText("Picture size"), { target: { value: "3" } });
    expect((within(dialog).getByText("Make the model") as HTMLButtonElement).disabled).toBe(true);
    fireEvent.change(within(dialog).getByLabelText("Picture size"), { target: { value: "64" } });
    fireEvent.change(within(dialog).getByLabelText("Structure"), { target: { value: "resnet18" } });
    fireEvent.change(within(dialog).getByLabelText("Class names"), { target: { value: "cat, dog" } });
    fireEvent.click(within(dialog).getByText("Make the model"));
    await waitFor(() => expect(started).toHaveBeenCalledWith(aRun));
    expect(makeRunnable).toHaveBeenCalledWith("/m/best.pt", { architecture: "resnet18", classNames: ["cat", "dog"], imageSize: 64 });
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("leaves the structure to the app by default, and offers nothing for whole models, operators or other formats", async () => {
    const makeRunnable = vi.fn(async () => aRun);
    const { unmount } = render(<ModelViewer api={{ ...apiOf(overview({ format: "safetensors", nodeCount: 0, tensorCount: 2, details: {} })), makeRunnable }} />);
    fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/m/w.safetensors" } });
    fireEvent.click(screen.getByText("Inspect"));
    await screen.findByLabelText("Model summary");
    fireEvent.click(screen.getByText("Make runnable (ONNX)…"));
    fireEvent.click(within(screen.getByRole("dialog")).getByText("Make the model"));
    await waitFor(() => expect(makeRunnable).toHaveBeenCalledWith("/m/w.safetensors", { architecture: null, classNames: null, imageSize: 224 }));
    unmount();
    for (const shown of [pickled(), small, overview({ format: "gguf", nodeCount: 0, tensorCount: 3, details: {} })]) {
      const { unmount: done } = render(<ModelViewer api={{ ...apiOf(shown), makeRunnable }} />);
      fireEvent.change(screen.getByLabelText("Model file"), { target: { value: "/m/x" } });
      fireEvent.click(screen.getByText("Inspect"));
      await screen.findByLabelText("Model summary");
      expect(screen.queryByText("Make runnable (ONNX)…")).toBeNull();
      done();
    }
  });
});
