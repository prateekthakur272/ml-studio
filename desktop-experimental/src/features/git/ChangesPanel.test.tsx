import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, vi } from "vitest";

vi.mock("../../ipc", async () => {
  const actual = await vi.importActual<typeof import("../../ipc")>("../../ipc");
  return { ...actual, ipc: { gitStage: vi.fn(async () => {}), gitUnstage: vi.fn(async () => {}), gitCommit: vi.fn(async () => "abc123 add model") } };
});
import { ipc } from "../../ipc";
import type { FileChange } from "@mlstudio/shared-types";
import { ChangesPanel } from "./ChangesPanel";
import type { GitModel } from "./useGit";

const model = (files: FileChange[], over: Partial<GitModel> = {}): GitModel => ({
  status: { branch: "main", detached: false, ahead: 0, behind: 0, files }, unavailable: null, byPath: new Map(), dirty: new Set(), refresh: vi.fn(), ...over,
});
beforeEach(() => vi.clearAllMocks());

it("lists staged and unstaged changes apart, and stages and unstages", async () => {
  const git = model([
    { path: "a.py", change: "modified", staged: false, unstaged: true },
    { path: "b.py", change: "added", staged: true, unstaged: false },
  ]);
  render(<ChangesPanel projectId="p" git={git} onOpen={vi.fn()} />);
  expect(screen.getByText("Staged (1)")).toBeInTheDocument();
  expect(screen.getByText("Changes (1)")).toBeInTheDocument();
  await userEvent.click(screen.getByLabelText("Stage a.py"));
  await waitFor(() => expect(ipc.gitStage).toHaveBeenCalledWith("p", "a.py"));
  await userEvent.click(screen.getByLabelText("Unstage b.py"));
  await waitFor(() => expect(ipc.gitUnstage).toHaveBeenCalledWith("p", "b.py"));
  expect(git.refresh).toHaveBeenCalled();
});

it("commits only with a message and something staged, and shows the result", async () => {
  const git = model([{ path: "b.py", change: "added", staged: true, unstaged: false }]);
  render(<ChangesPanel projectId="p" git={git} onOpen={vi.fn()} />);
  const commit = screen.getByRole("button", { name: /Commit/ });
  expect(commit).toBeDisabled();
  await userEvent.type(screen.getByLabelText("Commit message"), "add model");
  await userEvent.click(commit);
  await waitFor(() => expect(ipc.gitCommit).toHaveBeenCalledWith("p", "add model"));
  expect(await screen.findByText(/abc123 add model/)).toBeInTheDocument();
  expect(screen.getByLabelText("Commit message")).toHaveValue("");
});

it("cannot commit with nothing staged", async () => {
  render(<ChangesPanel projectId="p" git={model([{ path: "a.py", change: "modified", staged: false, unstaged: true }])} onOpen={vi.fn()} />);
  await userEvent.type(screen.getByLabelText("Commit message"), "x");
  expect(screen.getByRole("button", { name: /Commit/ })).toBeDisabled();
});

it("shows Git's own message when something fails, such as a missing identity", async () => {
  vi.mocked(ipc.gitCommit).mockRejectedValueOnce({ code: "INTERNAL", message: "Git does not know who you are." });
  render(<ChangesPanel projectId="p" git={model([{ path: "b.py", change: "added", staged: true, unstaged: false }])} onOpen={vi.fn()} />);
  await userEvent.type(screen.getByLabelText("Commit message"), "x");
  await userEvent.click(screen.getByRole("button", { name: /Commit/ }));
  expect(await screen.findByRole("alert")).toHaveTextContent("Git does not know who you are.");
});

it("says so when there is no repository, or nothing changed", () => {
  const { rerender } = render(<ChangesPanel projectId="p" git={model([], { status: null, unavailable: "This folder is not a Git repository." })} onOpen={vi.fn()} />);
  expect(screen.getByText("This folder is not a Git repository.")).toBeInTheDocument();
  rerender(<ChangesPanel projectId="p" git={model([])} onOpen={vi.fn()} />);
  expect(screen.getByText("No changes since the last commit.")).toBeInTheDocument();
});
