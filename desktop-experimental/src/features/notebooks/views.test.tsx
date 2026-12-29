import type { KernelState } from "@mlstudio/shared-types";
import { act, render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, vi } from "vitest";
import { CellView } from "./CellView";
import { emptyNotebook, newCell, serializeNotebook } from "./model";
import { NotebookView } from "./NotebookView";
import { OutputView } from "./OutputView";
import { createNotebookStore, type NotebookApi, type NotebookStore } from "./store";

describe("outputs", () => {
  it("shows text with its colours and keeps stderr apart", () => {
    const { container } = render(<><OutputView output={{ output_type: "stream", name: "stdout", text: ["hello\n"] }} /><OutputView output={{ output_type: "stream", name: "stderr", text: "\u001b[31mwarn\u001b[0m" }} /></>);
    expect(screen.getByText("hello")).toBeInTheDocument();
    expect(screen.getByText("warn")).toHaveStyle({ color: "#cd3131" });
    expect(container.querySelector('[data-stream="stderr"]')).not.toBeNull();
  });

  it("shows an error's traceback in colour, without interpreting it as markup", () => {
    render(<OutputView output={{ output_type: "error", ename: "ValueError", evalue: "x", traceback: ["\u001b[0;31mValueError\u001b[0m: <img src=x onerror=alert(1)>"] }} />);
    expect(screen.getByText(/<img src=x onerror=alert\(1\)>/)).toBeInTheDocument();
    expect(document.querySelector("img")).toBeNull();
  });

  it("shows images from their data, and a picture of a chart", () => {
    render(<OutputView output={{ output_type: "display_data", data: { "image/png": "AAAA", "text/plain": "<Figure>" }, metadata: {} }} />);
    expect(screen.getByAltText("Output of the cell")).toHaveAttribute("src", "data:image/png;base64,AAAA");
  });

  it("puts HTML in a locked frame: no scripts, no access to the app", () => {
    render(<OutputView output={{ output_type: "execute_result", data: { "text/html": "<table><tr><td>1</td></tr></table><script>alert(1)</script>" }, metadata: {}, execution_count: 1 }} />);
    const frame = screen.getByTitle("HTML output") as HTMLIFrameElement;
    expect(frame.getAttribute("sandbox")).toBe("");
  });

  it("shows Markdown output sanitised, and plain text otherwise, and says when it cannot show something", () => {
    render(<>
      <OutputView output={{ output_type: "display_data", data: { "text/markdown": "**bold**<script>x</script>" }, metadata: {} }} />
      <OutputView output={{ output_type: "execute_result", data: { "text/plain": "42" }, metadata: {}, execution_count: 1 }} />
      <OutputView output={{ output_type: "display_data", data: { "application/vnd.jupyter.widget-view+json": {} }, metadata: {} }} />
    </>);
    expect(document.querySelector("strong")?.textContent).toBe("bold");
    expect(document.querySelector("script")).toBeNull();
    expect(screen.getByText("42")).toBeInTheDocument();
    expect(screen.getByText(/cannot show/)).toBeInTheDocument();
  });
});

function cellProps(over: Partial<React.ComponentProps<typeof CellView>> = {}): React.ComponentProps<typeof CellView> {
  return {
    cell: newCell("code", "x = 1"), selected: true, editing: false, running: false, queued: false,
    onSelect: vi.fn(), onEdit: vi.fn(), onSource: vi.fn(), onRun: vi.fn(), onRunAdvance: vi.fn(), onRunInsert: vi.fn(),
    onType: vi.fn(), onMove: vi.fn(), onDelete: vi.fn(), onAddBelow: vi.fn(), onClearOutputs: vi.fn(), ...over,
  };
}

describe("a cell", () => {
  it("runs with Shift+Enter (and goes on), Ctrl+Enter (and stays), Alt+Enter (and adds one)", async () => {
    const p = cellProps();
    render(<CellView {...p} />);
    const box = screen.getByLabelText("code cell source");
    await userEvent.click(box);
    await userEvent.keyboard("{Shift>}{Enter}{/Shift}");
    expect(p.onRunAdvance).toHaveBeenCalled();
    await userEvent.keyboard("{Control>}{Enter}{/Control}");
    expect(p.onRun).toHaveBeenCalled();
    await userEvent.keyboard("{Alt>}{Enter}{/Alt}");
    expect(p.onRunInsert).toHaveBeenCalled();
  });

  it("shows the execution count, a star while it runs, and nothing before it has run", () => {
    const { rerender } = render(<CellView {...cellProps({ cell: { ...newCell("code", "x"), execution_count: 7 } })} />);
    expect(screen.getByLabelText("execution count")).toHaveTextContent("[7]");
    rerender(<CellView {...cellProps({ running: true })} />);
    expect(screen.getByLabelText("execution count")).toHaveTextContent("[*]");
    rerender(<CellView {...cellProps()} />);
    expect(screen.getByLabelText("execution count")).toHaveTextContent("[ ]");
  });

  it("shows a Markdown cell rendered, opens it for editing on a double click, and never lets a link navigate away", async () => {
    const p = cellProps({ cell: newCell("markdown", "# Title\n\n[docs](https://example.com)") });
    const { container } = render(<CellView {...p} />);
    expect(container.querySelector("h1")?.textContent).toBe("Title");
    const link = container.querySelector("a")!;
    const click = new MouseEvent("click", { bubbles: true, cancelable: true });
    link.dispatchEvent(click);
    expect(click.defaultPrevented).toBe(true);
    await userEvent.dblClick(container.querySelector("h1")!);
    expect(p.onEdit).toHaveBeenCalledWith(true);
  });

  it("does not run a Markdown cell, and offers the cell actions only when selected", () => {
    const { rerender } = render(<CellView {...cellProps({ cell: newCell("markdown", "x") })} />);
    expect(screen.queryByLabelText("Run cell")).toBeNull();
    rerender(<CellView {...cellProps({ selected: false })} />);
    expect(screen.queryByLabelText("cell actions")).toBeNull();
  });

  it("indents with Tab instead of leaving the cell", async () => {
    const p = cellProps({ cell: newCell("code", "if x:") });
    render(<CellView {...p} />);
    const box = screen.getByLabelText("code cell source") as HTMLTextAreaElement;
    box.focus();
    box.setSelectionRange(5, 5);
    await userEvent.keyboard("{Tab}");
    expect(p.onSource).toHaveBeenCalledWith("if x:    ");
  });
});

const kernel = (state = "idle"): KernelState => ({ state, python: "/p/python", pythonVersion: "3.12", problem: "", sandbox: "confined" });
function open(over: { trusted?: boolean; save?: ReturnType<typeof vi.fn> } = {}): { store: NotebookStore; api: Record<string, ReturnType<typeof vi.fn>> } {
  const nb = emptyNotebook();
  nb.cells = [newCell("code", "a = 1"), newCell("markdown", "# hi")];
  const api = {
    read: vi.fn(async (path: string) => ({ path, text: serializeNotebook(nb), size: 1, modified: 1, lineEnding: "\n" })),
    save: over.save ?? vi.fn(async () => 2),
    trusted: vi.fn(async () => over.trusted ?? true),
    trust: vi.fn(async () => {}),
    execute: vi.fn(async (_p: string, _c: string, on: (j: string) => void) => on(JSON.stringify({ type: "done", status: "ok", execution_count: 1 }))),
    interrupt: vi.fn(async () => kernel()),
    restart: vi.fn(async () => kernel()),
    stop: vi.fn(async () => kernel("none")),
    kernelState: vi.fn(async () => kernel()),
  };
  return { store: createNotebookStore("n.ipynb", api as unknown as NotebookApi), api };
}

describe("a notebook", () => {
  beforeEach(() => vi.useRealTimers());

  it("says there is no notebook open, and opens a notebook with its cells and kernel", async () => {
    const { rerender } = render(<NotebookView store={null} />);
    expect(screen.getByText("No notebook open")).toBeInTheDocument();
    const { store } = open();
    await act(() => store.getState().load());
    rerender(<NotebookView store={store} />);
    expect(screen.getByText("n.ipynb")).toBeInTheDocument();
    expect(screen.getAllByRole("region").length).toBe(2);
    await waitFor(() => expect(screen.getByText(/Kernel ready · confined/)).toBeInTheDocument());
  });

  it("an untrusted notebook shows the warning, cannot be run, and can be trusted", async () => {
    const { store, api } = open({ trusted: false });
    await act(() => store.getState().load());
    render(<NotebookView store={store} />);
    expect(screen.getByRole("alert")).toHaveTextContent(/not trusted/);
    expect(screen.getByRole("button", { name: "Run all" })).toBeDisabled();
    await userEvent.click(screen.getByRole("button", { name: "Trust this notebook" }));
    await waitFor(() => expect(api.trust).toHaveBeenCalled());
    await waitFor(() => expect(screen.getByRole("button", { name: "Run all" })).toBeEnabled());
    expect(screen.queryByText(/not trusted/)).toBeNull();
  });

  it("runs a cell from its button and shows what it printed", async () => {
    const { store, api } = open();
    api.execute!.mockImplementation(async (_p, _c, on) => {
      on(JSON.stringify({ type: "stream", name: "stdout", text: "hello kernel\n" }));
      on(JSON.stringify({ type: "done", status: "ok", execution_count: 1 }));
    });
    await act(() => store.getState().load());
    render(<NotebookView store={store} />);
    await userEvent.click(screen.getByLabelText("Run cell"));
    expect(await screen.findByText("hello kernel")).toBeInTheDocument();
    expect(screen.getByLabelText("execution count")).toHaveTextContent("[1]");
  });

  it("saves a moment after the last edit", async () => {
    const save = vi.fn(async () => 2);
    const { store } = open({ save });
    await act(() => store.getState().load());
    render(<NotebookView store={store} />);
    await userEvent.type(screen.getAllByLabelText("code cell source")[0]!, "0");
    expect(screen.getByText("Unsaved")).toBeInTheDocument();
    expect(save).not.toHaveBeenCalled();
    await waitFor(() => expect(save).toHaveBeenCalled(), { timeout: 4000 });
    await waitFor(() => expect(screen.getByText("Saved")).toBeInTheDocument());
  });

  it("when the file changed on disk it offers to load or overwrite, and does not keep trying to save", async () => {
    const save = vi.fn(async () => Promise.reject({ code: "CONFLICT", message: "changed" }));
    const { store } = open({ save });
    await act(() => store.getState().load());
    render(<NotebookView store={store} />);
    await userEvent.type(screen.getAllByLabelText("code cell source")[0]!, "0");
    expect(await screen.findByText(/changed on disk/, {}, { timeout: 4000 })).toBeInTheDocument();
    const within_ = within(screen.getByText(/changed on disk/).closest("[role=alert]") as HTMLElement);
    expect(within_.getByRole("button", { name: "Overwrite the file" })).toBeInTheDocument();
    expect(within_.getByRole("button", { name: "Load from disk" })).toBeInTheDocument();
    const calls = save.mock.calls.length;
    await new Promise((r) => setTimeout(r, 1800));
    expect(save.mock.calls.length).toBe(calls);
  });

  it("shows why a notebook could not be opened", async () => {
    const { store, api } = open();
    api.read!.mockResolvedValue({ path: "n.ipynb", text: "{nope", size: 5, modified: 1, lineEnding: "\n" });
    await act(() => store.getState().load());
    render(<NotebookView store={store} />);
    expect(screen.getByRole("alert")).toHaveTextContent(/not valid JSON/);
  });
});
