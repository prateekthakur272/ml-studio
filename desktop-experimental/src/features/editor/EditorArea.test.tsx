import type { FileContent } from "@mlstudio/shared-types";
import { act, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, vi } from "vitest";

// Monaco needs a real browser; the area around it does not.
vi.mock("./MonacoEditor", () => ({ default: ({ path, text }: { path: string | null; text: string }) => <pre data-testid="editor">{path}:{text}</pre> }));
vi.mock("../../ipc", async () => {
  const actual = await vi.importActual<typeof import("../../ipc")>("../../ipc");
  return {
    ...actual,
    ipc: {
      lintFile: vi.fn(async () => []),
      formatFile: vi.fn(async (_p: string, _f: string, t: string) => t.trim() + "\n"),
      gitHeadText: vi.fn(async () => null),
      // The language server is not started in these tests.
      lspStart: vi.fn(async () => Promise.reject({ code: "TOOL_MISSING", message: "no server in tests" })),
      lspSend: vi.fn(async () => {}),
      lspStop: vi.fn(async () => {}),
    },
    on: vi.fn(async () => () => {}),
  };
});
import { ipc } from "../../ipc";
import { createDocuments, type Documents } from "./documents";
import { EditorArea } from "./EditorArea";

const file = (path: string, text: string, modified = 1): FileContent => ({ path, text, size: text.length, modified, lineEnding: "\n" });
let docs: Documents;
let write: ReturnType<typeof vi.fn>;

beforeEach(() => {
  vi.clearAllMocks();
  write = vi.fn(async () => 2);
  docs = createDocuments({ readFile: async (p) => file(p, `# ${p}\n`), writeFile: write });
});

const area = (over: Partial<React.ComponentProps<typeof EditorArea>> = {}) =>
  render(
    <EditorArea
      projectId="p" docs={docs} dark={false} fontSize={14} reveal={null} changedAt={0} breakpoints={{}} debugLocation={null}
      debugging={false} onToggleBreakpoint={vi.fn()} onDebug={vi.fn()} onOpenFile={vi.fn()} {...over}
    />,
  );
const open = (p: string) => act(() => docs.getState().open(p));

it("says there is no file open, and how to open one", () => {
  area();
  expect(screen.getByText("No file open")).toBeInTheDocument();
  expect(screen.getByText(/Ctrl\/Cmd\+P/)).toBeInTheDocument();
});

it("shows a tab per file with an unsaved marker, and the active file in the editor", async () => {
  area();
  await open("a.py");
  await open("b.py");
  expect(screen.getAllByRole("tab")).toHaveLength(2);
  expect(await screen.findByTestId("editor")).toHaveTextContent("b.py:# b.py");
  act(() => docs.getState().setText("b.py", "changed"));
  expect(screen.getByLabelText("unsaved changes")).toBeInTheDocument();
  await userEvent.click(screen.getByText("a.py"));
  expect(await screen.findByTestId("editor")).toHaveTextContent("a.py:");
});

it("closes a clean tab at once, and asks about an unsaved one", async () => {
  area();
  await open("a.py");
  await userEvent.click(screen.getByLabelText("Close a.py"));
  expect(screen.queryByRole("tab")).toBeNull();

  await open("b.py");
  act(() => docs.getState().setText("b.py", "mine"));
  await userEvent.click(screen.getByLabelText("Close b.py"));
  expect(await screen.findByText(/save the changes to b.py/)).toBeInTheDocument();
  await userEvent.click(screen.getByRole("button", { name: "Cancel" }));
  expect(screen.getAllByRole("tab")).toHaveLength(1);
  await userEvent.click(screen.getByLabelText("Close b.py"));
  await userEvent.click(screen.getByRole("button", { name: "Don't save" }));
  expect(screen.queryByRole("tab")).toBeNull();
  expect(write).not.toHaveBeenCalled();
});

it("saves before closing when asked, and keeps the tab if the save fails", async () => {
  area();
  await open("a.py");
  act(() => docs.getState().setText("a.py", "mine"));
  await userEvent.click(screen.getByLabelText("Close a.py"));
  await userEvent.click(await screen.findByRole("button", { name: "Save" }));
  await waitFor(() => expect(write).toHaveBeenCalledWith("a.py", "mine", 1));
  await waitFor(() => expect(screen.queryByRole("tab")).toBeNull());

  await open("b.py");
  act(() => docs.getState().setText("b.py", "mine"));
  write.mockRejectedValueOnce({ code: "IO", message: "Permission denied." });
  await userEvent.click(screen.getByLabelText("Close b.py"));
  await userEvent.click(await screen.findByRole("button", { name: "Save" }));
  expect(await screen.findByRole("alert")).toHaveTextContent("Permission denied.");
  expect(screen.getAllByRole("tab")).toHaveLength(1);
});

it("offers a choice when the file changed on disk under unsaved edits", async () => {
  area();
  await open("a.py");
  act(() => docs.getState().setText("a.py", "mine"));
  write.mockRejectedValueOnce({ code: "CONFLICT", message: "changed" });
  await act(() => docs.getState().save("a.py"));
  expect(await screen.findByText(/changed on disk while you have unsaved edits/)).toBeInTheDocument();
  await userEvent.click(screen.getByRole("button", { name: "Overwrite the file" }));
  await waitFor(() => expect(write).toHaveBeenLastCalledWith("a.py", "mine", null));
  await waitFor(() => expect(screen.queryByText(/changed on disk/)).toBeNull());
});

it("reports Ruff as unavailable once, with a way to try again, instead of failing on every edit", async () => {
  vi.mocked(ipc.lintFile).mockRejectedValue({ code: "TOOL_MISSING", message: "Ruff is not installed in this project's Python." });
  area();
  await open("a.py");
  expect(await screen.findByText("Ruff is not available for this project", {}, { timeout: 3000 })).toBeInTheDocument();
  const calls = vi.mocked(ipc.lintFile).mock.calls.length;
  act(() => docs.getState().setText("a.py", "x = 1"));
  await new Promise((r) => setTimeout(r, 900));
  expect(vi.mocked(ipc.lintFile).mock.calls.length).toBe(calls);
  vi.mocked(ipc.lintFile).mockResolvedValue([{ code: "F401", message: "unused", line: 1, column: 1, endLine: 1, endColumn: 2, severity: "warning", fixable: false }]);
  await userEvent.click(screen.getByText("Try again"));
  expect(await screen.findByText("0 errors, 1 warnings", {}, { timeout: 3000 })).toBeInTheDocument();
});
