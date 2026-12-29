import type { PlaygroundRun } from "@mlstudio/shared-types";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { PlaygroundPanel, type PlaygroundApi } from "./PlaygroundPanel";
import { predictionsOf, signatureOf } from "./result";

vi.mock("@tauri-apps/plugin-dialog", () => ({ open: vi.fn() }));

const signature = { suggested_mode: "image", inputs: [{ name: "input", dtype: "float32", shape: ["batch", 3, 224, 224] }], outputs: [{ name: "logits", dtype: "float32", shape: ["batch", 3] }], image: { height: 224, width: 224 }, warnings: [] };
const classes: PlaygroundRun = {
  imageBase64: "AAAA", imageMime: "image/png",
  result: {
    timings_ms: { preprocess: 1, inference: 2, postprocess: 0.1, total: 3.1 },
    outputs: [{ name: "logits", dtype: "float32", shape: [1, 3], stats: { min: -1, max: 2, mean: 0.5 } }],
    predictions: [{ output: "logits", kind: "classification", softmax_applied: true, top_k: [{ index: 0, label: "cat", score: 0.8 }, { index: 2, score: 0.1 }] }],
  },
};
const boxes: PlaygroundRun = { ...classes, result: { predictions: [{ output: "o", kind: "detection", boxes: [{ index: 1, label: "dog", score: 0.9, box: [0.1, 0.1, 0.5, 0.6] }, { score: 0.3, box: [1, 2] }] }] } };

const api = (over: Partial<PlaygroundApi> = {}): PlaygroundApi => ({ describe: vi.fn(async () => signature), run: vi.fn(async () => classes), runData: vi.fn(async () => ({ result: classes.result })), ...over });

describe("result reading", () => {
  it("reads classes and boxes and skips malformed entries", () => {
    expect(predictionsOf(classes.result)).toEqual([{ kind: "classification", output: "logits", softmax: true, top: [{ index: 0, label: "cat", score: 0.8 }, { index: 2, label: null, score: 0.1 }] }]);
    const d = predictionsOf(boxes.result)[0];
    expect(d?.kind === "detection" && d.boxes).toEqual([{ label: "dog", score: 0.9, box: [0.1, 0.1, 0.5, 0.6] }]);
    expect(predictionsOf({ predictions: "nope" })).toEqual([]);
  });
  it("reads a signature with a dynamic size", () => {
    const s = signatureOf({ suggested_mode: "image", image: { height: null, width: 640 }, inputs: [{ name: "x", dtype: "uint8", shape: [1, null] }] });
    expect(s).toMatchObject({ mode: "image", height: null, width: 640, inputs: ["x uint8 [1, ?]"] });
  });
});

describe("PlaygroundPanel", () => {
  it("loads a model, runs an image and shows classes, timings and outputs", async () => {
    const a = api();
    render(<PlaygroundPanel api={a} />);
    fireEvent.change(screen.getByLabelText("Model"), { target: { value: "/m.onnx" } });
    fireEvent.click(screen.getByText("Load"));
    await waitFor(() => expect(screen.getByLabelText("Signature").textContent).toContain("logits float32"));
    fireEvent.change(screen.getByLabelText("Image"), { target: { value: "/i.png" } });
    fireEvent.click(screen.getByText("Run"));
    await waitFor(() => expect(screen.getByLabelText("Classes")).toBeTruthy());
    expect(a.run).toHaveBeenCalledWith("/m.onnx", "/i.png", { normalize: { preset: "imagenet" }, resize: "stretch", top_k: 5 });
    expect(screen.getByText("cat")).toBeTruthy();
    expect(screen.getByText("80.0%")).toBeTruthy();
    expect(screen.getByLabelText("Result").textContent).toContain("total 3.1 ms");
  });

  it("draws detections as boxes on the image", async () => {
    render(<PlaygroundPanel api={api({ run: vi.fn(async () => boxes) })} />);
    fireEvent.change(screen.getByLabelText("Model"), { target: { value: "/m.onnx" } });
    fireEvent.click(screen.getByText("Load"));
    await waitFor(() => screen.getByLabelText("Image"));
    fireEvent.change(screen.getByLabelText("Image"), { target: { value: "/i.png" } });
    fireEvent.click(screen.getByText("Run"));
    await waitFor(() => expect(screen.getByLabelText("Detections")).toBeTruthy());
    expect(screen.getByLabelText("Boxes").querySelectorAll("rect").length).toBe(1);
    expect(screen.getByText("dog 90%")).toBeTruthy();
  });

  it("asks for a size when the model takes any, and says when it is not an image model", async () => {
    const dyn = { ...signature, image: { height: null, width: null } };
    const a = api({ describe: vi.fn(async () => dyn) });
    render(<PlaygroundPanel api={a} />);
    fireEvent.change(screen.getByLabelText("Model"), { target: { value: "/m.onnx" } });
    fireEvent.click(screen.getByText("Load"));
    await waitFor(() => screen.getByLabelText("Size"));
    fireEvent.change(screen.getByLabelText("Size"), { target: { value: "abc" } });
    fireEvent.change(screen.getByLabelText("Image"), { target: { value: "/i.png" } });
    fireEvent.click(screen.getByText("Run"));
    await waitFor(() => expect(screen.getByRole("alert").textContent).toMatch(/size in pixels/));
    expect(a.run).not.toHaveBeenCalled();
  });

  it("says when a model is best run in a way the playground cannot do yet, and shows the service's message on failure", async () => {
    const chat = api({ describe: vi.fn(async () => ({ ...signature, suggested_mode: "chat", capabilities: { chat: true, image: true } })) });
    const { unmount } = render(<PlaygroundPanel api={chat} />);
    fireEvent.change(screen.getByLabelText("Model"), { target: { value: "/m.gguf" } });
    fireEvent.click(screen.getByText("Load"));
    await waitFor(() => expect(screen.getByRole("note").textContent).toMatch(/best run as “chat”.*image or tensors/));
    unmount();
    const broken = api({ describe: vi.fn(async () => { throw { code: "INVALID_REQUEST", message: "corrupt model", details: null }; }) });
    render(<PlaygroundPanel api={broken} />);
    fireEvent.change(screen.getByLabelText("Model"), { target: { value: "/m.onnx" } });
    fireEvent.click(screen.getByText("Load"));
    await waitFor(() => expect(screen.getByRole("alert").textContent).toBe("corrupt model"));
  });

  const textSignature = { suggested_mode: "text", inputs: [{ name: "input_ids", dtype: "int64", shape: ["batch", "seq"] }], outputs: [{ name: "logits", dtype: "float32", shape: ["batch", 2] }],
    text: { tokenizer_path: "/m/tokenizer.json", max_length: 128, labels: ["NEGATIVE", "POSITIVE"] }, warnings: [] };
  const textResult = { result: { timings_ms: { total: 1 }, tokens: { ids: [1, 3], tokens: ["great", "movie"], truncated: false }, predictions: [{ output: "logits", kind: "classification", softmax_applied: true, top_k: [{ index: 1, label: "POSITIVE", score: 0.9 }] }] } };

  it("runs text through the model and shows the tokens and the class", async () => {
    const a = api({ describe: vi.fn(async () => textSignature), runData: vi.fn(async () => textResult) });
    render(<PlaygroundPanel api={a} />);
    fireEvent.change(screen.getByLabelText("Model"), { target: { value: "/m/sentiment.onnx" } });
    fireEvent.click(screen.getByText("Load"));
    await screen.findByLabelText("Text");
    expect(screen.getByText("Classes: NEGATIVE, POSITIVE")).toBeTruthy();
    expect((screen.getByText("Run") as HTMLButtonElement).disabled).toBe(true);
    fireEvent.change(screen.getByLabelText("Text"), { target: { value: "great movie" } });
    fireEvent.click(screen.getByText("Run"));
    await waitFor(() => expect(screen.getByLabelText("Tokens").textContent).toContain("great · movie"));
    expect(a.runData).toHaveBeenCalledWith("/m/sentiment.onnx", "text", { text: "great movie", top_k: 5 });
    expect(screen.getByText("POSITIVE")).toBeTruthy();
    expect(screen.queryByAltText("The image that was run")).toBeNull();
  });

  it("warns when no tokenizer sits beside a text model", async () => {
    render(<PlaygroundPanel api={api({ describe: vi.fn(async () => ({ ...textSignature, text: { tokenizer_path: null, max_length: null, labels: null } })) })} />);
    fireEvent.change(screen.getByLabelText("Model"), { target: { value: "/m.onnx" } });
    fireEvent.click(screen.getByText("Load"));
    expect((await screen.findByRole("note")).textContent).toContain("tokenizer.json");
  });

  it("offers each way a model can be run and switches between them", async () => {
    const both = { ...signature, capabilities: { image: true, text: true, tensors: true }, text: { tokenizer_path: "/t.json" } };
    render(<PlaygroundPanel api={api({ describe: vi.fn(async () => both) })} />);
    fireEvent.change(screen.getByLabelText("Model"), { target: { value: "/m.onnx" } });
    fireEvent.click(screen.getByText("Load"));
    const modes = await screen.findByLabelText("Run on");
    expect(within(modes).getAllByRole("button").map((b) => b.textContent)).toEqual(["Image", "Text", "Tensors"]);
    expect(screen.getByLabelText("Image")).toBeTruthy();
    fireEvent.click(within(modes).getByText("Tensors"));
    expect(screen.getByLabelText("Input input")).toBeTruthy();
    expect(screen.queryByLabelText("Image")).toBeNull();
    fireEvent.click(within(modes).getByText("Text"));
    expect(screen.getByLabelText("Text")).toBeTruthy();
  });

  it("builds the tensor options from what is chosen for each input", async () => {
    const multi = { suggested_mode: "tensors", inputs: [{ name: "x", dtype: "float32", shape: ["batch", 16] }, { name: "mask", dtype: "int64", shape: [1, 4] }, { name: "scale", dtype: "float32", shape: [] }], outputs: [], warnings: [] };
    const a = api({ describe: vi.fn(async () => multi), runData: vi.fn(async () => textResult) });
    render(<PlaygroundPanel api={a} />);
    fireEvent.change(screen.getByLabelText("Model"), { target: { value: "/m.onnx" } });
    fireEvent.click(screen.getByText("Load"));
    await screen.findByLabelText("Tensor inputs");
    fireEvent.change(screen.getByLabelText("Fill of x"), { target: { value: "random_normal" } });
    fireEvent.change(screen.getByLabelText("Shape of x"), { target: { value: "2, 16" } });
    fireEvent.change(screen.getByLabelText("Fill of mask"), { target: { value: "ones" } });
    fireEvent.change(screen.getByLabelText("Fill of scale"), { target: { value: "constant" } });
    fireEvent.change(screen.getByLabelText("Value of scale"), { target: { value: "0.5" } });
    fireEvent.click(screen.getByText("Run"));
    await waitFor(() => expect(a.runData).toHaveBeenCalled());
    expect(vi.mocked(a.runData).mock.calls[0]).toEqual(["/m.onnx", "tensors", { inputs: { x: { fill: "random_normal", shape: [2, 16] }, mask: { fill: "ones" }, scale: { fill: "constant", value: 0.5 } }, top_k: 5 }]);
  });

  it("refuses what cannot be a valid fill before asking the service", async () => {
    const one = { suggested_mode: "tensors", inputs: [{ name: "x", dtype: "float32", shape: [1] }], outputs: [], warnings: [] };
    const a = api({ describe: vi.fn(async () => one) });
    render(<PlaygroundPanel api={a} />);
    fireEvent.change(screen.getByLabelText("Model"), { target: { value: "/m.onnx" } });
    fireEvent.click(screen.getByText("Load"));
    await screen.findByLabelText("Tensor inputs");
    fireEvent.change(screen.getByLabelText("Shape of x"), { target: { value: "2, x" } });
    fireEvent.click(screen.getByText("Run"));
    expect((await screen.findByRole("alert")).textContent).toMatch(/shape of x is whole numbers/);
    fireEvent.change(screen.getByLabelText("Shape of x"), { target: { value: "" } });
    fireEvent.change(screen.getByLabelText("Fill of x"), { target: { value: "constant" } });
    fireEvent.click(screen.getByText("Run"));
    await waitFor(() => expect(screen.getByRole("alert").textContent).toMatch(/number to fill x/));
    fireEvent.change(screen.getByLabelText("Fill of x"), { target: { value: "values" } });
    fireEvent.change(screen.getByLabelText("Value of x"), { target: { value: "not json" } });
    fireEvent.click(screen.getByText("Run"));
    await waitFor(() => expect(screen.getByRole("alert").textContent).toMatch(/values of x are a list/));
    expect(a.runData).not.toHaveBeenCalled();
  });
});
