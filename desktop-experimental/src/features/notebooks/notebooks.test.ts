import { parseAnsi, stripAnsi } from "./ansi";
import { emptyNotebook, newCell, NotebookError, parseNotebook, serializeNotebook, toLines } from "./model";
import { applyEvent, joinStream, parseEvent, richest, type RunningOutputs } from "./outputs";

const fresh: RunningOutputs = { outputs: [], clearOnNext: false };

describe("the notebook file", () => {
  const sample = JSON.stringify({
    cells: [
      { cell_type: "markdown", id: "m1", metadata: {}, source: ["# Title\n", "text"] },
      { cell_type: "code", id: "c1", metadata: { tags: ["x"] }, execution_count: 3, source: "print(1)\nx", outputs: [
        { output_type: "stream", name: "stdout", text: ["1\n"] },
        { output_type: "execute_result", execution_count: 3, data: { "text/plain": ["2"] }, metadata: {} },
      ] },
    ],
    metadata: { kernelspec: { name: "python3" }, custom: { keep: true } },
    nbformat: 4, nbformat_minor: 4, widgets: { keep: "me" },
  });

  it("reads strings and lists of lines, ids, counts and outputs", () => {
    const nb = parseNotebook(sample);
    expect(nb.cells.map((c) => [c.cell_type, c.id])).toEqual([["markdown", "m1"], ["code", "c1"]]);
    expect(nb.cells[0]!.source).toBe("# Title\ntext");
    expect(nb.cells[1]).toMatchObject({ execution_count: 3, source: "print(1)\nx" });
    expect(nb.cells[1]!.outputs).toHaveLength(2);
  });

  it("writes back what it read, including keys it does not know", () => {
    const again = JSON.parse(serializeNotebook(parseNotebook(sample)));
    expect(again.widgets).toEqual({ keep: "me" });
    expect(again.metadata.custom).toEqual({ keep: true });
    expect(again.cells[1].metadata).toEqual({ tags: ["x"] });
    expect(again.cells[0].source).toEqual(["# Title\n", "text"]);
    expect(again.cells[1].outputs[0]).toEqual({ output_type: "stream", name: "stdout", text: ["1\n"] });
    expect(again.nbformat).toBe(4);
  });

  it("gives cells that have no id one (ids need nbformat 4.5, which saving writes)", () => {
    const nb = parseNotebook(JSON.stringify({ cells: [{ cell_type: "code", source: "", metadata: {}, outputs: [] }], metadata: {}, nbformat: 4, nbformat_minor: 2 }));
    const out = JSON.parse(serializeNotebook(nb));
    expect(out.cells[0].id).toMatch(/^[0-9a-f]{16}$/);
    expect(out.nbformat_minor).toBe(5);
  });

  it("makes ids unique when two cells share one", () => {
    const nb = parseNotebook(JSON.stringify({ cells: [{ cell_type: "raw", id: "a", source: "" , metadata: {}}, { cell_type: "raw", id: "a", source: "", metadata: {} }], metadata: {}, nbformat: 4, nbformat_minor: 5 }));
    expect(new Set(nb.cells.map((c) => c.id)).size).toBe(2);
  });

  it("splits text into lines the way Jupyter does", () => {
    expect(toLines("")).toEqual([]);
    expect(toLines("a")).toEqual(["a"]);
    expect(toLines("a\nb\n")).toEqual(["a\n", "b\n"]);
    expect(toLines("a\n\nb")).toEqual(["a\n", "\n", "b"]);
  });

  it("refuses what is not a notebook, with a reason", () => {
    for (const [text, words] of [["{nope", /not valid JSON/], ["[]", /no list of cells/], ['{"cells":[],"nbformat":3}', /old format/], ['{"cells":[],"nbformat":5}', /newer format/]] as const) {
      expect(() => parseNotebook(text)).toThrow(NotebookError);
      expect(() => parseNotebook(text)).toThrow(words);
    }
  });

  it("an unknown cell type is kept as raw rather than lost, and outputs on non-code cells are dropped", () => {
    const nb = parseNotebook(JSON.stringify({ cells: [{ cell_type: "weird", source: "x", metadata: {} }, { cell_type: "markdown", source: "m", outputs: [{ output_type: "stream" }], metadata: {} }], metadata: {}, nbformat: 4, nbformat_minor: 5 }));
    expect(nb.cells.map((c) => c.cell_type)).toEqual(["raw", "markdown"]);
    expect(nb.cells[1]!.outputs).toEqual([]);
  });

  it("a new notebook has one code cell and a Python kernel spec", () => {
    const nb = emptyNotebook();
    expect(nb.cells).toHaveLength(1);
    expect(JSON.parse(serializeNotebook(nb)).metadata.kernelspec.name).toBe("python3");
    expect(newCell("markdown", "x").cell_type).toBe("markdown");
  });

  it("does not write the display ids that only matter while a cell runs", () => {
    const nb = emptyNotebook();
    nb.cells[0]!.outputs = [{ output_type: "display_data", data: {}, metadata: {}, __display_id: "d1" }];
    expect(JSON.stringify(JSON.parse(serializeNotebook(nb)).cells[0].outputs)).not.toContain("__display_id");
  });
});

describe("outputs while a cell runs", () => {
  it("joins output of the same stream, keeps the streams apart, and rewrites progress lines", () => {
    let s = fresh;
    s = applyEvent(s, { type: "stream", name: "stdout", text: "a" });
    s = applyEvent(s, { type: "stream", name: "stdout", text: "b\n" });
    s = applyEvent(s, { type: "stream", name: "stderr", text: "warn\n" });
    s = applyEvent(s, { type: "stream", name: "stdout", text: "c\n" });
    expect(s.outputs.map((o) => [o.name, o.text])).toEqual([["stdout", "ab\n"], ["stderr", "warn\n"], ["stdout", "c\n"]]);
    expect(joinStream("10%\r", "20%\r30%")).toBe("30%");
    expect(joinStream("line1\r\nline2", "\r\nline3")).toBe("line1\nline2\nline3");
    expect(joinStream("", "")).toBe("");
  });

  it("adds results, displays and errors in order", () => {
    let s = applyEvent(fresh, { type: "display", data: { "text/plain": "d" } });
    s = applyEvent(s, { type: "result", data: { "text/plain": "42" }, execution_count: 5 });
    s = applyEvent(s, { type: "error", ename: "ValueError", evalue: "bad", traceback: ["tb"] });
    expect(s.outputs.map((o) => o.output_type)).toEqual(["display_data", "execute_result", "error"]);
    expect(s.outputs[1]).toMatchObject({ execution_count: 5 });
  });

  it("updates a display in place when asked, and appends when it is unknown", () => {
    let s = applyEvent(fresh, { type: "display", data: { "text/plain": "v1" }, display_id: "d" });
    s = applyEvent(s, { type: "stream", name: "stdout", text: "x" });
    s = applyEvent(s, { type: "display", data: { "text/plain": "v2" }, display_id: "d", update: true });
    expect(s.outputs).toHaveLength(2);
    expect((s.outputs[0]!.data as Record<string, string>)["text/plain"]).toBe("v2");
    s = applyEvent(s, { type: "display", data: { "text/plain": "n" }, display_id: "other", update: true });
    expect(s.outputs).toHaveLength(3);
  });

  it("clears at once, or when the next output arrives", () => {
    let s = applyEvent(fresh, { type: "stream", name: "stdout", text: "x" });
    expect(applyEvent(s, { type: "clear", wait: false }).outputs).toEqual([]);
    s = applyEvent(s, { type: "clear", wait: true });
    expect(s.outputs).toHaveLength(1);
    s = applyEvent(s, { type: "stream", name: "stdout", text: "y" });
    expect(s.outputs.map((o) => o.text)).toEqual(["y"]);
  });

  it("says so when output was dropped, and ignores events that show nothing", () => {
    expect(applyEvent(fresh, { type: "truncated" }).outputs[0]!.text).toMatch(/too much/);
    const same = applyEvent(fresh, { type: "done", status: "ok" });
    expect(same).toBe(fresh);
  });

  it("reads events and refuses garbage", () => {
    expect(parseEvent('{"type":"stream","name":"stdout","text":"x"}')).toMatchObject({ type: "stream" });
    expect(parseEvent("nope")).toBeNull();
    expect(parseEvent('{"no":"type"}')).toBeNull();
  });

  it("picks the richest form a viewer can show", () => {
    expect(richest({ "text/plain": "t", "image/png": "iVBOR\nw0K" })).toEqual({ mime: "image/png", value: "iVBORw0K" });
    expect(richest({ "text/plain": "t", "text/html": ["<b>", "x</b>"] })).toEqual({ mime: "text/html", value: "<b>x</b>" });
    expect(richest({ "application/json": { a: 1 }, "text/plain": "p" })!.mime).toBe("application/json");
    expect(richest({ "application/vnd.jupyter.widget-view+json": {} })).toBeNull();
  });
});

describe("terminal colours", () => {
  it("turns colour codes into segments and never into markup", () => {
    const parts = parseAnsi("\u001b[0;31mError\u001b[0m: <b>plain</b>");
    expect(parts).toEqual([{ text: "Error", color: "#cd3131" }, { text: ": <b>plain</b>" }]);
  });

  it("handles bold, background, 256 colours and true colour, and drops other escapes", () => {
    const [a, b, c] = parseAnsi("\u001b[1;42mA\u001b[38;5;196mB\u001b[38;2;1;2;3mC\u001b[2K\u001b[0m");
    expect(a).toMatchObject({ bold: true, background: "#0dbc79" });
    expect(b!.color).toBe("rgb(255,0,0)");
    expect(c!.color).toBe("rgb(1,2,3)");
    expect(stripAnsi("\u001b[31mred\u001b[0m and \u001b[1Kmore")).toBe("red and more");
  });
});
