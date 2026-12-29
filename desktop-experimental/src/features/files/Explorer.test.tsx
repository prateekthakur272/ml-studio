import type { Entry } from "@mlstudio/shared-types";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, vi } from "vitest";

vi.mock("../../ipc", async () => {
  const actual = await vi.importActual<typeof import("../../ipc")>("../../ipc");
  return { ...actual, ipc: { createEntry: vi.fn(async () => {}), renameEntry: vi.fn(async () => {}), deleteEntry: vi.fn(async () => {}) } };
});
import { ipc } from "../../ipc";
import { Explorer } from "./Explorer";
import { createTree, type Tree } from "./tree";

const e = (path: string, kind: "file" | "dir" = "file"): Entry => ({ name: path.split("/").pop()!, path, kind, size: 1, modified: 1 });
const listing: Record<string, Entry[]> = { "": [e("src", "dir"), e("README.md")], src: [e("src/train.py")] };
let tree: Tree;
const props = () => ({
  projectId: "p", tree, activePath: null, byPath: new Map(), dirty: new Set<string>(),
  onOpen: vi.fn(), onOpenTable: vi.fn(), onOpenNotebook: vi.fn(), onRenamed: vi.fn(), onRemoved: vi.fn(),
});

beforeEach(() => {
  vi.clearAllMocks();
  tree = createTree({ listDir: vi.fn(async (d: string) => listing[d] ?? []) });
});

it("shows the project's files, opens folders on demand and files on click", async () => {
  const p = props();
  render(<Explorer {...p} />);
  expect(await screen.findByText("README.md")).toBeInTheDocument();
  expect(screen.queryByText("train.py")).toBeNull();
  await userEvent.click(screen.getByText("src"));
  await userEvent.click(await screen.findByText("train.py"));
  expect(p.onOpen).toHaveBeenCalledWith("src/train.py");
});

it("marks changed files with Git's letter and colour", async () => {
  const p = { ...props(), byPath: new Map([["README.md", "modified" as const]]), dirty: new Set<string>() };
  render(<Explorer {...p} />);
  const row = (await screen.findByText("README.md")).closest("[role=treeitem]") as HTMLElement;
  expect(within(row).getByText("M")).toBeInTheDocument();
});

it("creates a file from the dialog, refuses a bad name, and opens the new file", async () => {
  const p = props();
  render(<Explorer {...p} />);
  await screen.findByText("README.md");
  await userEvent.click(screen.getByLabelText("New file"));
  const dialog = await screen.findByRole("dialog", { name: "New file" });
  const create = within(dialog).getByRole("button", { name: "Create" });
  expect(create).toBeDisabled();
  await userEvent.type(within(dialog).getByLabelText(/Name/), "a/b.py");
  expect(create).toBeDisabled();
  expect(within(dialog).getByText(/cannot contain/)).toBeInTheDocument();
  await userEvent.clear(within(dialog).getByLabelText(/Name/));
  await userEvent.type(within(dialog).getByLabelText(/Name/), "model.py");
  await userEvent.click(create);
  await waitFor(() => expect(ipc.createEntry).toHaveBeenCalledWith("p", "model.py", false));
  await waitFor(() => expect(p.onOpen).toHaveBeenCalledWith("model.py"));
});

it("renames from the context menu and tells the editor", async () => {
  const p = props();
  render(<Explorer {...p} />);
  const row = await screen.findByText("README.md");
  await userEvent.pointer({ keys: "[MouseRight]", target: row });
  await userEvent.click(await screen.findByRole("menuitem", { name: "Rename…" }));
  const input = await screen.findByLabelText("New name");
  await userEvent.clear(input);
  await userEvent.type(input, "NOTES.md{Enter}");
  await waitFor(() => expect(ipc.renameEntry).toHaveBeenCalledWith("p", "README.md", "NOTES.md"));
  expect(p.onRenamed).toHaveBeenCalledWith("README.md", "NOTES.md");
});

it("asks before deleting and reports the deletion", async () => {
  const p = props();
  render(<Explorer {...p} />);
  const row = await screen.findByText("src");
  await userEvent.pointer({ keys: "[MouseRight]", target: row });
  await userEvent.click(await screen.findByRole("menuitem", { name: "Delete…" }));
  expect(await screen.findByText(/and everything in it/)).toBeInTheDocument();
  expect(ipc.deleteEntry).not.toHaveBeenCalled();
  await userEvent.click(screen.getByRole("button", { name: "Delete" }));
  await waitFor(() => expect(ipc.deleteEntry).toHaveBeenCalledWith("p", "src"));
  expect(p.onRemoved).toHaveBeenCalledWith("src");
});

it("shows the host's message when an action is refused", async () => {
  vi.mocked(ipc.createEntry).mockRejectedValueOnce({ code: "ALREADY_EXISTS", message: "Something with that name already exists." });
  render(<Explorer {...props()} />);
  await screen.findByText("README.md");
  await userEvent.click(screen.getByLabelText("New file"));
  await userEvent.type(await screen.findByLabelText(/Name/), "README.md{Enter}");
  expect(await screen.findByRole("alert")).toHaveTextContent("already exists");
});
