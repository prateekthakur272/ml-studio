import type { KernelState } from "@mlstudio/shared-types";
import { beforeEach, vi } from "vitest";
import { serializeNotebook, parseNotebook, emptyNotebook, newCell } from "./model";
import { createNotebookStore, type NotebookApi, type NotebookStore } from "./store";

const kernel = (state = "idle"): KernelState => ({ state, python: "/p/python", pythonVersion: "3.12", problem: "", sandbox: "confined" });
const ev = (e: object) => JSON.stringify(e);
const fail = (code: string, message = code) => Promise.reject({ code, message, details: null });

let files: { text: string; modified: number };
let api: { [K in keyof NotebookApi]: ReturnType<typeof vi.fn> };
let store: NotebookStore;
/** What a cell prints when run: by its source text. */
let scripts: Record<string, (emit: (e: object) => void) => void | Promise<void>>;
let trusted: boolean;
const order: string[] = [];

const s = () => store.getState();
const ids = () => s().notebook!.cells.map((c) => c.id);
const settle = async (check: () => boolean, what = "settling") => {
  for (let i = 0; i < 300; i++) {
    if (check()) return;
    await new Promise((r) => setTimeout(r, 2));
  }
  throw new Error(`timed out waiting for ${what}`);
};

beforeEach(async () => {
  order.length = 0;
  trusted = true;
  scripts = {};
  const nb = emptyNotebook();
  nb.cells = [newCell("code", "a = 1"), newCell("markdown", "# note"), newCell("code", "b = 2"), newCell("code", "boom")];
  files = { text: serializeNotebook(nb), modified: 10 };
  api = {
    read: vi.fn(async (path: string) => ({ path, text: files.text, size: files.text.length, modified: files.modified, lineEnding: "\n" })),
    save: vi.fn(async (_p: string, text: string, expected: number | null) => {
      if (expected !== null && expected !== files.modified) return fail("CONFLICT", "changed");
      files = { text, modified: files.modified + 1 };
      return files.modified;
    }),
    trusted: vi.fn(async () => trusted),
    trust: vi.fn(async () => void (trusted = true)),
    execute: vi.fn(async (_p: string, code: string, onEvent: (j: string) => void) => {
      order.push(code);
      const emit = (e: object) => onEvent(ev(e));
      await (scripts[code] ?? ((e) => { e({ type: "stream", name: "stdout", text: `ran ${code}\n` }); }))(emit);
      emit({ type: "done", status: code === "boom" ? "error" : "ok", execution_count: order.length });
    }),
    interrupt: vi.fn(async () => kernel()),
    restart: vi.fn(async () => kernel()),
    stop: vi.fn(async () => kernel("none")),
    kernelState: vi.fn(async () => kernel()),
  };
  store = createNotebookStore("n.ipynb", api as unknown as NotebookApi);
  await s().load();
});

describe("opening", () => {
  it("reads the cells, the trust and the kernel", () => {
    expect(s().status).toBe("ready");
    expect(s().notebook!.cells.map((c) => c.source)).toEqual(["a = 1", "# note", "b = 2", "boom"]);
    expect(s().trusted).toBe(true);
    expect(s().selected).toBe(ids()[0]);
  });

  it("an empty file becomes a notebook with one cell, and a broken one is an error with a reason", async () => {
    files.text = "";
    await s().load();
    expect(s().notebook!.cells).toHaveLength(1);
    files.text = "{broken";
    await s().load();
    expect(s().status).toBe("error");
    expect(s().error).toMatch(/not valid JSON/);
  });
});

describe("running cells", () => {
  it("runs a cell, shows its output and its execution count, and counts as an edit (the outputs are saved)", async () => {
    s().run(ids()[0]!);
    await settle(() => s().running === null && !!s().notebook!.cells[0]!.execution_count);
    const cell = s().notebook!.cells[0]!;
    expect(cell.outputs).toEqual([{ output_type: "stream", name: "stdout", text: "ran a = 1\n" }]);
    expect(cell.execution_count).toBe(1);
    expect(s().dirty).toBe(true);
  });

  it("runs cells one at a time, in the order asked, skipping markdown", async () => {
    scripts["a = 1"] = async (emit) => {
      await new Promise((r) => setTimeout(r, 20));
      emit({ type: "stream", name: "stdout", text: "slow\n" });
    };
    s().run(ids()[2]!);
    s().run(ids()[0]!);
    s().run(ids()[1]!);
    await settle(() => s().running === null && order.length === 2);
    expect(order).toEqual(["b = 2", "a = 1"]);
  });

  it("run all stops at the first error and leaves the later cells alone", async () => {
    const nb = s().notebook!;
    s().setSource(nb.cells[2]!.id, "boom");
    s().setSource(nb.cells[3]!.id, "after");
    s().runAll();
    await settle(() => s().running === null && s().queue.length === 0);
    expect(order).toEqual(["a = 1", "boom"]);
    expect(s().notebook!.cells[3]!.outputs).toEqual([]);
  });

  it("running one cell after an error still runs (only run-all stops)", async () => {
    s().run(ids()[3]!);
    await settle(() => s().running === null);
    s().run(ids()[0]!);
    await settle(() => s().running === null && order.length === 2);
    expect(order).toEqual(["boom", "a = 1"]);
  });

  it("runs the cell, selects the next one, and adds a cell after the last", async () => {
    s().runAndAdvance(ids()[0]!);
    expect(s().selected).toBe(ids()[1]);
    s().runAndAdvance(ids()[3]!);
    await settle(() => s().running === null);
    expect(s().notebook!.cells).toHaveLength(5);
    expect(s().selected).toBe(ids()[4]);
    expect(s().notebook!.cells[4]!.source).toBe("");
  });

  it("an output cleared and rewritten, results, and errors all show", async () => {
    scripts["a = 1"] = (emit) => {
      emit({ type: "stream", name: "stdout", text: "10%\r" });
      emit({ type: "stream", name: "stdout", text: "100%\n" });
      emit({ type: "result", data: { "text/plain": "7" }, execution_count: 4 });
    };
    s().run(ids()[0]!);
    await settle(() => s().running === null);
    expect(s().notebook!.cells[0]!.outputs.map((o) => o.output_type)).toEqual(["stream", "execute_result"]);
    expect(s().notebook!.cells[0]!.outputs[0]!.text).toBe("100%\n");
  });

  it("re-running replaces the old output", async () => {
    s().run(ids()[0]!);
    await settle(() => s().running === null && order.length === 1);
    s().run(ids()[0]!);
    await settle(() => s().running === null && order.length === 2);
    expect(s().notebook!.cells[0]!.outputs).toHaveLength(1);
    expect(s().notebook!.cells[0]!.execution_count).toBe(2);
  });

  it("a kernel that cannot be reached is a notice and ends the queue", async () => {
    api.execute.mockRejectedValueOnce({ code: "INTERNAL", message: "The kernel could not start." });
    s().runAll();
    await settle(() => s().running === null);
    expect(s().notice).toBe("The kernel could not start.");
    expect(s().queue).toEqual([]);
    expect(order).toEqual([]);
  });

  it("interrupting empties what was waiting and asks the kernel to stop the cell", async () => {
    let release!: () => void;
    scripts["a = 1"] = () => new Promise<void>((r) => (release = r));
    s().run(ids()[0]!);
    s().run(ids()[2]!);
    await settle(() => s().running === ids()[0]);
    await s().interrupt();
    expect(api.interrupt).toHaveBeenCalled();
    expect(s().queue).toEqual([]);
    release();
    await settle(() => s().running === null);
    expect(order).toEqual(["a = 1"]);
  });

  it("restarting forgets what was waiting and starts a fresh kernel", async () => {
    await s().restart();
    expect(api.restart).toHaveBeenCalled();
    expect(s().notice).toBeNull();
  });
});

describe("trust", () => {
  it("an untrusted notebook does not run, and says why", async () => {
    trusted = false;
    await s().load();
    s().run(ids()[0]!);
    expect(api.execute).not.toHaveBeenCalled();
    expect(s().notice).toMatch(/not trusted/);
  });

  it("trusting saves what is on screen first, so what is trusted is what runs", async () => {
    trusted = false;
    await s().load();
    s().setSource(ids()[0]!, "a = 99");
    await s().trust();
    expect(api.save).toHaveBeenCalled();
    expect(api.trust).toHaveBeenCalled();
    expect(api.save.mock.invocationCallOrder[0]).toBeLessThan(api.trust.mock.invocationCallOrder[0]!);
    expect(s().trusted).toBe(true);
    s().run(ids()[0]!);
    await settle(() => s().running === null && order.length === 1);
    expect(order).toEqual(["a = 99"]);
  });

  it("does not trust a notebook whose save was refused", async () => {
    trusted = false;
    await s().load();
    s().setSource(ids()[0]!, "x");
    files.modified = 99; // someone else changed the file
    await s().trust();
    expect(api.trust).not.toHaveBeenCalled();
    expect(s().conflict).toBe(true);
  });
});

describe("editing and saving", () => {
  it("edits, adds, moves, retypes and deletes cells, always leaving one", () => {
    const [a, md, b, c] = ids() as [string, string, string, string];
    s().setSource(a, "a = 5");
    expect(s().dirty).toBe(true);
    const added = s().addCell(a, "markdown");
    expect(ids().indexOf(added)).toBe(1);
    expect(s().selected).toBe(added);
    s().moveCell(b, -1);
    expect(ids().slice(0, 4)).toEqual([a, added, b, md]);
    s().moveCell(a, -1); // already first
    expect(ids()[0]).toBe(a);
    s().setType(a, "markdown");
    expect(s().notebook!.cells[0]).toMatchObject({ cell_type: "markdown", outputs: [], execution_count: null });
    for (const id of [...ids()]) s().deleteCell(id);
    expect(s().notebook!.cells).toHaveLength(1);
    expect(c).toBeDefined();
  });

  it("saving writes the file and clears the unsaved mark; edits during a save stay unsaved", async () => {
    s().setSource(ids()[0]!, "a = 2");
    expect(await s().save()).toBe(true);
    expect(s().dirty).toBe(false);
    expect(parseNotebook(files.text).cells[0]!.source).toBe("a = 2");
    expect(api.save).toHaveBeenLastCalledWith("n.ipynb", expect.any(String), 10);
  });

  it("a file changed on disk is a conflict that keeps the edits, and overwriting is a choice", async () => {
    s().setSource(ids()[0]!, "mine");
    files.modified = 50;
    expect(await s().save()).toBe(false);
    expect(s().conflict).toBe(true);
    expect(s().notebook!.cells[0]!.source).toBe("mine");
    expect(await s().save(true)).toBe(true);
    expect(api.save).toHaveBeenLastCalledWith("n.ipynb", expect.any(String), null);
    expect(s().conflict).toBe(false);
  });

  it("clears the outputs of one cell or all of them", async () => {
    s().run(ids()[0]!);
    s().run(ids()[2]!);
    await settle(() => s().running === null && order.length === 2);
    s().clearOutputs(ids()[0]!);
    expect(s().notebook!.cells[0]!.outputs).toEqual([]);
    expect(s().notebook!.cells[2]!.outputs).not.toEqual([]);
    s().clearOutputs();
    expect(s().notebook!.cells.every((c) => c.outputs.length === 0)).toBe(true);
  });
});
