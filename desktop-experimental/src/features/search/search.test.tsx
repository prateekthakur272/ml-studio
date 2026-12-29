import type { TextMatch } from "@mlstudio/shared-types";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, vi } from "vitest";

vi.mock("../../ipc", async () => {
  const actual = await vi.importActual<typeof import("../../ipc")>("../../ipc");
  return { ...actual, ipc: { quickOpen: vi.fn(), searchText: vi.fn(), cancelSearch: vi.fn(async () => {}) } };
});
import { ipc } from "../../ipc";
import { QuickOpen } from "./QuickOpen";
import { groupByFile, SearchPanel } from "./SearchPanel";

beforeEach(() => vi.clearAllMocks());

describe("quick open", () => {
  it("lists matches and opens the chosen one with the keyboard", async () => {
    vi.mocked(ipc.quickOpen).mockResolvedValue(["src/train.py", "tests/test_train.py"]);
    const onOpen = vi.fn(), onClose = vi.fn();
    render(<QuickOpen projectId="p" onOpen={onOpen} onClose={onClose} />);
    await userEvent.type(screen.getByLabelText("File name"), "train");
    expect(await screen.findByText("test_train.py")).toBeInTheDocument();
    await userEvent.keyboard("{ArrowDown}{Enter}");
    expect(onOpen).toHaveBeenCalledWith("tests/test_train.py");
    expect(onClose).toHaveBeenCalled();
  });

  it("says when nothing matches and closes on Escape", async () => {
    vi.mocked(ipc.quickOpen).mockResolvedValue([]);
    const onClose = vi.fn();
    render(<QuickOpen projectId="p" onOpen={vi.fn()} onClose={onClose} />);
    await userEvent.type(screen.getByLabelText("File name"), "zzz");
    expect(await screen.findByText("No file matches.")).toBeInTheDocument();
    await userEvent.keyboard("{Escape}");
    expect(onClose).toHaveBeenCalled();
  });
});

const m = (path: string, line: number): TextMatch => ({ path, line, column: 1, length: 3, text: `  line ${line}` });

describe("text search", () => {
  it("groups results by file", () => {
    expect(groupByFile([m("a", 1), m("b", 2), m("a", 5)]).map(([p, ms]) => [p, ms.length])).toEqual([["a", 2], ["b", 1]]);
  });

  it("searches with the chosen options and opens a result at its line", async () => {
    vi.mocked(ipc.searchText).mockResolvedValue({ matches: [m("a.py", 3), m("b.py", 7)], truncated: false, filesSearched: 2 });
    const onOpen = vi.fn();
    render(<SearchPanel projectId="p" onOpen={onOpen} focusKey={0} />);
    await userEvent.click(screen.getByLabelText("Match case"));
    await userEvent.type(screen.getByLabelText("Search text"), "torch");
    await waitFor(() => expect(ipc.searchText).toHaveBeenCalledWith("p", { pattern: "torch", regex: false, caseSensitive: true, wholeWord: false }, 500));
    expect(await screen.findByText("2 results in 2 files")).toBeInTheDocument();
    await userEvent.click(screen.getByText("line 7"));
    expect(onOpen).toHaveBeenCalledWith("b.py", 7, 1);
  });

  it("says when the results were cut short, and shows a bad pattern's message", async () => {
    vi.mocked(ipc.searchText).mockResolvedValueOnce({ matches: [m("a.py", 1)], truncated: true, filesSearched: 1 });
    render(<SearchPanel projectId="p" onOpen={vi.fn()} focusKey={0} />);
    await userEvent.type(screen.getByLabelText("Search text"), "x");
    expect(await screen.findByText(/1\+ results/)).toBeInTheDocument();
    expect(screen.getByText(/narrow the search/)).toBeInTheDocument();
    vi.mocked(ipc.searchText).mockRejectedValueOnce({ code: "INVALID_REQUEST", message: "That is not a valid pattern: unclosed group" });
    await userEvent.type(screen.getByLabelText("Search text"), "(");
    expect(await screen.findByRole("alert")).toHaveTextContent("not a valid pattern");
  });

  it("does not search for nothing", async () => {
    render(<SearchPanel projectId="p" onOpen={vi.fn()} focusKey={0} />);
    await new Promise((r) => setTimeout(r, 350));
    expect(ipc.searchText).not.toHaveBeenCalled();
  });
});
